"""Database administration commands.

python manage_db.py init                      Create missing tables and columns
python manage_db.py set-password <username>   Change the password of a user, or create the user.
                                              The password is read from stdin.
"""
import sys

from werkzeug.security import generate_password_hash

import database
from accounts import MIN_PASSWORD_LENGTH


def main(arguments):
    if arguments == ["init"]:
        database.create_schema()
        print("Database schema is ready")
        return 0

    if len(arguments) == 2 and arguments[0] == "set-password":
        username = arguments[1].strip()
        password = sys.stdin.readline().rstrip("\r\n")

        if not username or len(username) > 50:
            print("The username must have 1 to 50 characters", file=sys.stderr)
            return 1
        if len(password) < MIN_PASSWORD_LENGTH:
            print(
                f"The password must have at least {MIN_PASSWORD_LENGTH} characters",
                file=sys.stderr,
            )
            return 1

        database.set_password(username, generate_password_hash(password))
        print(f"Password saved for {username}")
        return 0

    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
