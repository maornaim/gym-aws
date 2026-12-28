import os
from contextlib import contextmanager
from pathlib import Path

import psycopg2
from psycopg2.errors import UniqueViolation
from psycopg2.extras import execute_values

SCHEMA_FILE = Path(__file__).with_name("schema.sql")

# Anyone can register, so one user cannot fill the database with photos.
MAX_PHOTOS_PER_USER = 200


class UserExists(Exception):
    """The username or the email belongs to another user."""


class TooManyPhotos(Exception):
    """The user reached MAX_PHOTOS_PER_USER."""


class VersionConflict(Exception):
    """The plan was changed by another device since it was loaded."""


@contextmanager
def transaction():
    """Yield a cursor. Commit on success, roll back on any error."""
    connection = psycopg2.connect(
        host=os.environ["DB_HOST"],
        port=os.environ["DB_PORT"],
        user=os.environ["DB_USER"],
        password=os.environ["DB_PASSWORD"],
        dbname=os.environ["DB_NAME"],
        connect_timeout=5,
    )

    try:
        with connection, connection.cursor() as cursor:
            yield cursor
    finally:
        connection.close()


def ping():
    with transaction() as cursor:
        cursor.execute("SELECT 1")


def create_schema():
    with transaction() as cursor:
        cursor.execute(SCHEMA_FILE.read_text(encoding="utf-8"))


def create_user(username, email, password_hash):
    """Raise UserExists when the username or the email is taken."""
    try:
        with transaction() as cursor:
            cursor.execute(
                "INSERT INTO users (username, email, password_hash) VALUES (%s, %s, %s)",
                (username, email, password_hash),
            )
    except UniqueViolation as error:
        raise UserExists from error


def set_password(username, password_hash):
    with transaction() as cursor:
        cursor.execute(
            "UPDATE users SET password_hash = %s WHERE LOWER(username) = LOWER(%s)",
            (password_hash, username),
        )
        if cursor.rowcount == 0:
            cursor.execute(
                "INSERT INTO users (username, password_hash) VALUES (%s, %s)",
                (username, password_hash),
            )


def find_user_by_username(username):
    with transaction() as cursor:
        cursor.execute(
            """
            SELECT id, username, password_hash
            FROM users
            WHERE LOWER(username) = LOWER(%s)
            """,
            (username,),
        )
        return cursor.fetchone()


def load_plan(user_id):
    """Return the plan in the shape the browser uses. sections is None if never saved."""
    with transaction() as cursor:
        # The shared lock keeps the version and the rows below consistent.
        cursor.execute(
            "SELECT plan_version, plan_saved_by FROM users WHERE id = %s FOR SHARE",
            (user_id,),
        )
        user = cursor.fetchone()
        if user is None:
            return None

        version, saved_by = user
        if version == 0:
            return {"version": 0, "savedBy": None, "sections": None, "tracking": {}}

        cursor.execute(
            """
            SELECT id, name, size, collapsed
            FROM muscles
            WHERE user_id = %s
            ORDER BY position
            """,
            (user_id,),
        )
        sections = {
            row[0]: {
                "id": row[0],
                "name": row[1],
                "size": row[2],
                "collapsed": row[3],
                "exercises": [],
            }
            for row in cursor.fetchall()
        }

        cursor.execute(
            """
            SELECT id, muscle_id, name, target_reps, target_sets, rest, image, image_mode
            FROM exercises
            WHERE user_id = %s
            ORDER BY position
            """,
            (user_id,),
        )
        for row in cursor.fetchall():
            exercise = {
                "id": row[0],
                "name": row[2],
                "reps": row[3],
                "sets": row[4],
                "rest": row[5],
                "image": row[6],
            }
            if row[7]:
                exercise["imageMode"] = row[7]
            sections[row[1]]["exercises"].append(exercise)

        cursor.execute(
            """
            SELECT exercise_id, weight, reps
            FROM performed_sets
            WHERE user_id = %s
            ORDER BY exercise_id, position
            """,
            (user_id,),
        )
        tracking = {}
        for exercise_id, weight, reps in cursor.fetchall():
            tracking.setdefault(exercise_id, []).append(
                {"weight": weight, "reps": reps}
            )

        return {
            "version": version,
            "savedBy": saved_by,
            "sections": list(sections.values()),
            "tracking": tracking,
        }


def save_plan(user_id, expected_version, client_id, plan):
    """Replace the whole plan in one transaction and return its new version."""
    muscles = []
    exercises = []
    performed_sets = []

    for muscle_position, section in enumerate(plan["sections"]):
        muscles.append(
            (
                user_id,
                section["id"],
                muscle_position,
                section["name"],
                section["size"],
                section["collapsed"],
            )
        )
        for exercise_position, exercise in enumerate(section["exercises"]):
            exercises.append(
                (
                    user_id,
                    exercise["id"],
                    section["id"],
                    exercise_position,
                    exercise["name"],
                    exercise["reps"],
                    exercise["sets"],
                    exercise["rest"],
                    exercise["image"],
                    exercise["imageMode"],
                )
            )

    for exercise_id, rows in plan["tracking"].items():
        for position, row in enumerate(rows):
            performed_sets.append(
                (user_id, exercise_id, position, row["weight"], row["reps"])
            )

    with transaction() as cursor:
        cursor.execute(
            """
            UPDATE users
            SET plan_version = plan_version + 1, plan_saved_by = %s
            WHERE id = %s AND plan_version = %s
            RETURNING plan_version
            """,
            (client_id, user_id, expected_version),
        )
        updated = cursor.fetchone()
        if updated is None:
            raise VersionConflict

        # Exercises and performed sets are removed by ON DELETE CASCADE.
        cursor.execute("DELETE FROM muscles WHERE user_id = %s", (user_id,))

        if muscles:
            execute_values(
                cursor,
                """
                INSERT INTO muscles (user_id, id, position, name, size, collapsed)
                VALUES %s
                """,
                muscles,
            )
        if exercises:
            execute_values(
                cursor,
                """
                INSERT INTO exercises (
                    user_id, id, muscle_id, position, name,
                    target_reps, target_sets, rest, image, image_mode
                )
                VALUES %s
                """,
                exercises,
            )
        if performed_sets:
            execute_values(
                cursor,
                """
                INSERT INTO performed_sets (user_id, exercise_id, position, weight, reps)
                VALUES %s
                """,
                performed_sets,
            )

        return updated[0]


def load_photo(user_id, exercise_id):
    with transaction() as cursor:
        cursor.execute(
            "SELECT image FROM photos WHERE user_id = %s AND exercise_id = %s",
            (user_id, exercise_id),
        )
        row = cursor.fetchone()
        return bytes(row[0]) if row else None


def save_photo(user_id, exercise_id, image):
    with transaction() as cursor:
        cursor.execute(
            "SELECT COUNT(*) FROM photos WHERE user_id = %s AND exercise_id <> %s",
            (user_id, exercise_id),
        )
        if cursor.fetchone()[0] >= MAX_PHOTOS_PER_USER:
            raise TooManyPhotos

        cursor.execute(
            """
            INSERT INTO photos (user_id, exercise_id, image)
            VALUES (%s, %s, %s)
            ON CONFLICT (user_id, exercise_id)
            DO UPDATE SET image = EXCLUDED.image, updated_at = CURRENT_TIMESTAMP
            """,
            (user_id, exercise_id, psycopg2.Binary(image)),
        )


def delete_photo(user_id, exercise_id):
    with transaction() as cursor:
        cursor.execute(
            "DELETE FROM photos WHERE user_id = %s AND exercise_id = %s",
            (user_id, exercise_id),
        )
