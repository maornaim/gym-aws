# shellcheck shell=bash

start_db_tools() {
  stop_db_tools
  kubectl apply -f "$DB_TOOLS_FILE"
  kubectl wait --for=condition=Ready pod/"$DB_TOOLS_POD" \
    -n "$APP_NAMESPACE" --timeout=180s
}

stop_db_tools() {
  kubectl delete pod "$DB_TOOLS_POD" -n "$APP_NAMESPACE" --ignore-not-found
}

db_tools_exec() {
  kubectl exec -i "$DB_TOOLS_POD" -n "$APP_NAMESPACE" -- "$@"
}

# Creates the limited database user of the application. The master password goes through
# stdin and is not stored in the cluster. RDS can rotate it without breaking the app.
create_app_role() {
  local secret_arn
  local master_password

  secret_arn=$(terraform -chdir="$TERRAFORM_DIR" output -raw rds_secret_arn)
  master_password=$(aws secretsmanager get-secret-value \
    --secret-id "$secret_arn" \
    --region "$AWS_REGION" \
    --query SecretString \
    --output text |
    python3 -c 'import json,sys; print(json.load(sys.stdin)["password"])')

  # The single quotes are intended: the variables belong to the shell in the pod.
  # shellcheck disable=SC2016
  { printf '%s\n' "$master_password"; cat "$DB_ROLE_FILE"; } |
    db_tools_exec sh -c \
      'IFS= read -r PGPASSWORD; export PGPASSWORD; exec psql -U postgres -v ON_ERROR_STOP=1 -f -'
}

backup_database() {
  local backup_file
  local backup_name
  backup_name="gym-$(date -u +%Y%m%dT%H%M%SZ).dump"
  backup_file=$(mktemp)

  echo "Saving database backup $backup_name"

  # The archive is read back before the upload, so a cut-off dump is never accepted.
  if start_db_tools &&
    db_tools_exec pg_dump --format=custom --no-owner --no-privileges >"$backup_file" &&
    db_tools_exec pg_restore --list <"$backup_file" | grep "TABLE DATA public users" &&
    aws s3 cp "$backup_file" "s3://$BACKUP_BUCKET/$backup_name" --region "$AWS_REGION"; then
    rm -f "$backup_file"
    stop_db_tools
    echo "Backup saved: s3://$BACKUP_BUCKET/$backup_name"
    return 0
  fi

  rm -f "$backup_file"
  stop_db_tools || true
  echo "The database backup failed." >&2
  return 1
}

# Needs a running tools pod. Does nothing when the database already has tables.
restore_latest_backup() {
  local table_count
  local backup_name
  local backup_file

  table_count=$(db_tools_exec psql -tAc \
    "SELECT COUNT(*) FROM pg_tables WHERE schemaname = 'public'")
  if [[ "$table_count" != "0" ]]; then
    echo "The database already has tables. Nothing to restore."
    return 0
  fi

  backup_name=$(aws s3api list-objects-v2 \
    --bucket "$BACKUP_BUCKET" \
    --prefix "gym-" \
    --region "$AWS_REGION" \
    --query "sort_by(Contents || \`[]\`, &Key)[-1].Key" \
    --output text)
  if [[ -z "$backup_name" || "$backup_name" == "None" ]]; then
    echo "No database backup was found. Starting with an empty database."
    return 0
  fi

  echo "Restoring database backup $backup_name"
  backup_file=$(mktemp)
  aws s3 cp "s3://$BACKUP_BUCKET/$backup_name" "$backup_file" --region "$AWS_REGION"
  # shellcheck disable=SC2016
  db_tools_exec sh -c \
    'exec pg_restore --no-owner --no-privileges --single-transaction --exit-on-error -d "$PGDATABASE"' \
    <"$backup_file"
  rm -f "$backup_file"
}
