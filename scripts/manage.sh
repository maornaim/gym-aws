#!/usr/bin/env bash

set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

cd "$SCRIPT_DIR/.."

source "$SCRIPT_DIR/config.sh"
source "$SCRIPT_DIR/environment/common.sh"
source "$SCRIPT_DIR/database/database.sh"
source "$SCRIPT_DIR/environment/start.sh"
source "$SCRIPT_DIR/environment/stop.sh"
source "$SCRIPT_DIR/../tests/smoke.sh"
source "$SCRIPT_DIR/../tests/test.sh"

usage() {
  cat >&2 <<USAGE
Usage: $0 -a {test|bootstrap|start|smoke|backup|stop}

  test       Run the integration tests on this computer. Does not use AWS.
  bootstrap  Create the state bucket, the backup bucket and the GitHub role. Run once.
  start      Create the environment and restore the latest database backup.
  smoke      Test the running environment through CloudFront.
  backup     Save a database backup to S3.
  stop       Save a backup and destroy the environment.
USAGE
  exit 1
}

action=""

while getopts "a:" option; do
  case "$option" in
    a) action="$OPTARG" ;;
    *) usage ;;
  esac
done

case "$action" in
  test) integration_test ;;
  bootstrap) bootstrap_account ;;
  start) start_environment ;;
  smoke) smoke_test ;;
  backup)
    check_aws_identity
    connect_to_cluster
    backup_database
    ;;
  stop) stop_environment ;;
  *) usage ;;
esac
