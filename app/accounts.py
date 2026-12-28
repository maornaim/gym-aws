"""Validation of the registration form."""
import re

MIN_PASSWORD_LENGTH = 6
MAX_PASSWORD_LENGTH = 200

USERNAME_PATTERN = re.compile(r"[\w.-]{3,50}")
EMAIL_PATTERN = re.compile(r"[^@\s\x00]+@[^@\s\x00]+\.[^@\s\x00]+")


def registration_error(username, email, password, confirm_password):
    """Return the message to show the user, or None when the form is valid."""
    if not username or not email or not password or not confirm_password:
        return "יש למלא את כל השדות."
    if not USERNAME_PATTERN.fullmatch(username):
        return "שם המשתמש צריך להכיל 3 עד 50 תווים: אותיות, מספרים, נקודה, מקף או קו תחתון."
    if len(email) > 254 or not EMAIL_PATTERN.fullmatch(email):
        return "כתובת המייל אינה תקינה."
    if password != confirm_password:
        return "הסיסמאות אינן זהות."
    if len(password) < MIN_PASSWORD_LENGTH:
        return f"הסיסמה צריכה להכיל לפחות {MIN_PASSWORD_LENGTH} תווים."
    if len(password) > MAX_PASSWORD_LENGTH:
        return "הסיסמה ארוכה מדי."
    return None
