-- Runs as the RDS master user. The application itself never gets the master password.
\getenv app_password APP_DB_PASSWORD

SELECT 'CREATE ROLE gym_app LOGIN'
WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'gym_app')
\gexec

ALTER ROLE gym_app PASSWORD :'app_password';
GRANT USAGE, CREATE ON SCHEMA public TO gym_app;
