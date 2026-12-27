import os
from datetime import timedelta
from functools import wraps

from flask import Flask, Response, redirect, render_template, request, session, url_for
from prometheus_client import Counter
from prometheus_flask_exporter import PrometheusMetrics
from werkzeug.security import check_password_hash

import database
from plan import InvalidPlan, clean_plan, valid_id

app = Flask(__name__, static_url_path="")
app.secret_key = os.environ["SECRET_KEY"]
app.config.update(
    MAX_CONTENT_LENGTH=4 * 1024 * 1024,
    PERMANENT_SESSION_LIFETIME=timedelta(days=30),
    SESSION_COOKIE_HTTPONLY=True,
    SESSION_COOKIE_SAMESITE="Lax",
    SESSION_COOKIE_SECURE=os.getenv("SESSION_COOKIE_SECURE", "true") == "true",
)

# Metrics are served on a separate port that the load balancer does not expose.
metrics = PrometheusMetrics(app, path=None, group_by="url_rule")
metrics.start_http_server(8000)

plan_saves = Counter("gym_plan_saves_total", "Workout plan save attempts", ["result"])
failed_logins = Counter("gym_failed_logins_total", "Rejected login attempts")


def api_login_required(view):
    @wraps(view)
    def wrapped(*args, **kwargs):
        if "user_id" not in session:
            return {"error": "Login is required"}, 401
        return view(*args, **kwargs)

    return wrapped


@app.after_request
def security_headers(response):
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["X-Frame-Options"] = "DENY"
    response.headers["Referrer-Policy"] = "same-origin"
    if request.path.startswith("/api/"):
        response.headers["Cache-Control"] = "no-store"
    return response


@app.route("/")
@app.route("/index.html")
def home():
    if "user_id" not in session:
        return redirect(url_for("login"))
    return render_template("index.html")


@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "GET":
        return render_template("login.html")

    username = request.form.get("username", "").strip()
    password = request.form.get("password", "")

    if not username or not password or "\x00" in username:
        return render_template("login.html", error="יש למלא שם משתמש וסיסמה."), 400

    try:
        user = database.find_user_by_username(username)
    except Exception:
        app.logger.exception("Login failed")
        return render_template("login.html", error="לא ניתן להתחבר כרגע."), 503

    if not user or not check_password_hash(user[2], password):
        failed_logins.inc()
        return (
            render_template("login.html", error="שם המשתמש או הסיסמה אינם נכונים."),
            401,
        )

    session.clear()
    session.permanent = True
    session["user_id"] = user[0]
    return redirect(url_for("home"))


@app.route("/logout", methods=["POST"])
def logout():
    session.clear()
    return redirect(url_for("login"))


@app.route("/api/plan")
@api_login_required
def get_plan():
    try:
        plan = database.load_plan(session["user_id"])
    except Exception:
        app.logger.exception("Failed to load the plan")
        return {"error": "The plan could not be loaded"}, 503

    if plan is None:
        session.clear()
        return {"error": "Login is required"}, 401
    return plan


@app.route("/api/plan", methods=["PUT"])
@api_login_required
def put_plan():
    data = request.get_json(silent=True)
    data = data if isinstance(data, dict) else {}
    version = data.get("version")
    client_id = data.get("clientId")

    if isinstance(version, bool) or not isinstance(version, int) or not 0 <= version < 2**31:
        return {"error": "version is required"}, 400
    if not valid_id(client_id):
        return {"error": "clientId is required"}, 400

    try:
        plan = clean_plan(data)
    except InvalidPlan as error:
        plan_saves.labels("invalid").inc()
        return {"error": str(error)}, 400

    try:
        new_version = database.save_plan(session["user_id"], version, client_id, plan)
    except database.VersionConflict:
        plan_saves.labels("conflict").inc()
        return {"error": "The plan was changed on another device"}, 409
    except Exception:
        plan_saves.labels("error").inc()
        app.logger.exception("Failed to save the plan")
        return {"error": "The plan could not be saved"}, 503

    plan_saves.labels("saved").inc()
    return {"version": new_version}


@app.route("/api/photos/<exercise_id>", methods=["GET", "PUT", "DELETE"])
@api_login_required
def photo(exercise_id):
    if not valid_id(exercise_id):
        return {"error": "The exercise id is invalid"}, 400

    user_id = session["user_id"]

    try:
        if request.method == "GET":
            image = database.load_photo(user_id, exercise_id)
            if image is None:
                return {"error": "No photo"}, 404
            return Response(image, mimetype="image/jpeg")

        if request.method == "DELETE":
            database.delete_photo(user_id, exercise_id)
            return "", 204

        image = request.get_data()
        if not image.startswith(b"\xff\xd8\xff"):
            return {"error": "The photo must be a JPEG"}, 400
        database.save_photo(user_id, exercise_id, image)
        return "", 204

    except database.psycopg2.Error:
        app.logger.exception("Photo request failed")
        return {"error": "The photo is not available"}, 503


@app.route("/health")
def health():
    return {"status": "healthy"}


@app.route("/ready")
def ready():
    try:
        database.ping()
        return {"status": "ready"}
    except Exception:
        return {"status": "not ready"}, 503
