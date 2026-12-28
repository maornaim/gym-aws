CREATE TABLE IF NOT EXISTS users (
    id SERIAL PRIMARY KEY,
    username VARCHAR(50) UNIQUE NOT NULL,
    password_hash VARCHAR(255) NOT NULL,
    plan_version INTEGER NOT NULL DEFAULT 0,
    plan_saved_by VARCHAR(64),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Added after the first version. The first user has no email.
ALTER TABLE users ADD COLUMN IF NOT EXISTS email VARCHAR(254);

-- "Maor" and "maor" are the same user, and so are their email addresses.
CREATE UNIQUE INDEX IF NOT EXISTS users_username_lower ON users (LOWER(username));
CREATE UNIQUE INDEX IF NOT EXISTS users_email_lower ON users (LOWER(email));

CREATE TABLE IF NOT EXISTS muscles (
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    id VARCHAR(64) NOT NULL,
    position INTEGER NOT NULL,
    name VARCHAR(60) NOT NULL,
    size VARCHAR(30) NOT NULL DEFAULT '',
    collapsed BOOLEAN NOT NULL DEFAULT FALSE,
    PRIMARY KEY (user_id, id)
);

CREATE TABLE IF NOT EXISTS exercises (
    user_id INTEGER NOT NULL,
    id VARCHAR(64) NOT NULL,
    muscle_id VARCHAR(64) NOT NULL,
    position INTEGER NOT NULL,
    name VARCHAR(80) NOT NULL,
    target_reps VARCHAR(30) NOT NULL,
    target_sets VARCHAR(2) NOT NULL,
    rest VARCHAR(30) NOT NULL,
    image VARCHAR(100),
    image_mode VARCHAR(10),
    PRIMARY KEY (user_id, id),
    FOREIGN KEY (user_id, muscle_id)
        REFERENCES muscles(user_id, id)
        ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS performed_sets (
    user_id INTEGER NOT NULL,
    exercise_id VARCHAR(64) NOT NULL,
    position INTEGER NOT NULL,
    weight VARCHAR(7) NOT NULL DEFAULT '',
    reps VARCHAR(7) NOT NULL DEFAULT '',
    PRIMARY KEY (user_id, exercise_id, position),
    FOREIGN KEY (user_id, exercise_id)
        REFERENCES exercises(user_id, id)
        ON DELETE CASCADE
);

-- No foreign key to exercises: the browser uploads the photo of a new exercise
-- before the plan that contains the exercise is saved.
CREATE TABLE IF NOT EXISTS photos (
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    exercise_id VARCHAR(64) NOT NULL,
    image BYTEA NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id, exercise_id)
);
