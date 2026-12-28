# shellcheck shell=bash disable=SC2034

APP_NAME="gym-aws"
APP_NAMESPACE="gym"
APP_DEPLOYMENT="gym-app"
SERVICE_NAME="gym-app-service"
APP_USERNAME="${GYM_USERNAME:-maor}"

# The AWS CLI profile of the gym account. It is set here, so the scripts never use the default profile.
export AWS_PROFILE="maor-cloud"
AWS_REGION="il-central-1"
AWS_ACCOUNT_ID="570392547683"
# The IAM identity that runs start and stop. Keep it equal to terraform/environment/variables.tf
CLUSTER_ADMIN_ARN="arn:aws:iam::$AWS_ACCOUNT_ID:user/maor-gym"
CLUSTER_NAME="maor-gym-cluster"
DB_INSTANCE_NAME="maor-gym-postgres"
STATE_BUCKET="maor-gym-tfstate-$AWS_ACCOUNT_ID"
BACKUP_BUCKET="maor-gym-backups-$AWS_ACCOUNT_ID"

TERRAFORM_DIR="terraform/environment"
BOOTSTRAP_TERRAFORM_DIR="terraform/bootstrap"
CLOUDFRONT_TERRAFORM_DIR="terraform/cloudfront"

DB_NAME="gym"
DB_APP_USER="gym_app"
DB_CONFIG_MAP="gym-db-config"
DB_SECRET="gym-db-credentials"
APP_SESSION_SECRET="gym-session"
DB_ROLE_FILE="scripts/database/create-app-role.sql"
DB_TOOLS_FILE="scripts/database/tools-pod.yaml"
DB_TOOLS_POD="gym-db-tools"

KUSTOMIZATION_FILE="kubernetes/app/kustomization.yaml"

MONITORING_VALUES_FILE="kubernetes/monitoring/values.yaml"
MONITORING_VERSION="92.7.0"

METRICS_SERVER_VERSION="3.14.0"

ARGO_NAMESPACE="argocd"
ARGO_APPLICATION_FILE="kubernetes/argocd/application.yaml"
ARGOCD_VERSION="10.11.1"

# A separate kubeconfig file. kubectl and helm in these scripts can never reach
# the aws-project cluster, and the default kubectl context does not change.
export KUBECONFIG="$HOME/.kube/gym-aws"
export AWS_PAGER=""
