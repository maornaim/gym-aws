"""Validation of the workout plan that the browser sends."""
import re

ID_PATTERN = re.compile(r"[A-Za-z0-9-]{1,64}")
IMAGE_PATTERN = re.compile(r"images/[a-z0-9-]+\.(jpeg|png)")
NUMBER_PATTERN = re.compile(r"[0-9.]{0,7}")
SETS_PATTERN = re.compile(r"[0-9]{1,2}")

MAX_MUSCLES = 50
MAX_EXERCISES = 50
MAX_ROWS = 50


class InvalidPlan(ValueError):
    pass


def valid_id(value):
    return isinstance(value, str) and ID_PATTERN.fullmatch(value) is not None


def _require(condition, message):
    if not condition:
        raise InvalidPlan(message)


def _text(value, max_length, field, required=True):
    _require(isinstance(value, str), f"{field} must be text")
    _require("\x00" not in value, f"{field} contains an invalid character")
    _require(len(value) <= max_length, f"{field} is too long")
    _require(value.strip() or not required, f"{field} is required")
    return value


def _match(pattern, value, field):
    _require(
        isinstance(value, str) and pattern.fullmatch(value) is not None,
        f"{field} is invalid",
    )
    return value


def _items(value, max_items, field):
    _require(isinstance(value, list), f"{field} must be a list")
    _require(len(value) <= max_items, f"{field} has too many items")
    _require(all(isinstance(item, dict) for item in value), f"{field} is invalid")
    return value


def _clean_exercise(raw):
    image = raw.get("image")
    image_mode = raw.get("imageMode")

    if image is not None:
        _match(IMAGE_PATTERN, image, "image")
    _require(image_mode in (None, "none", "custom"), "imageMode is invalid")

    return {
        "id": _match(ID_PATTERN, raw.get("id"), "exercise id"),
        "name": _text(raw.get("name"), 80, "exercise name"),
        "reps": _text(raw.get("reps"), 30, "reps"),
        "sets": _match(SETS_PATTERN, raw.get("sets"), "sets"),
        "rest": _text(raw.get("rest"), 30, "rest"),
        "image": image,
        "imageMode": image_mode,
    }


def clean_plan(raw):
    """Return a plan that holds only known fields, or raise InvalidPlan."""
    _require(isinstance(raw, dict), "The plan must be an object")

    sections = []
    muscle_ids = set()
    exercise_ids = set()

    for section in _items(raw.get("sections"), MAX_MUSCLES, "sections"):
        muscle_id = _match(ID_PATTERN, section.get("id"), "muscle id")
        _require(muscle_id not in muscle_ids, "muscle id is duplicated")
        muscle_ids.add(muscle_id)

        exercises = []
        for item in _items(section.get("exercises"), MAX_EXERCISES, "exercises"):
            exercise = _clean_exercise(item)
            _require(exercise["id"] not in exercise_ids, "exercise id is duplicated")
            exercise_ids.add(exercise["id"])
            exercises.append(exercise)

        sections.append(
            {
                "id": muscle_id,
                "name": _text(section.get("name"), 60, "muscle name"),
                "size": _text(section.get("size") or "", 30, "size", required=False),
                "collapsed": bool(section.get("collapsed")),
                "exercises": exercises,
            }
        )

    raw_tracking = raw.get("tracking")
    _require(isinstance(raw_tracking, dict), "tracking must be an object")

    tracking = {}
    for exercise_id, rows in raw_tracking.items():
        # Rows of an exercise that is no longer in the plan are dropped.
        if exercise_id not in exercise_ids:
            continue
        tracking[exercise_id] = [
            {
                "weight": _match(NUMBER_PATTERN, row.get("weight"), "weight"),
                "reps": _match(NUMBER_PATTERN, row.get("reps"), "performed reps"),
            }
            for row in _items(rows, MAX_ROWS, "tracking")
        ]

    return {"sections": sections, "tracking": tracking}
