# shellcheck shell=bash

check_start_requirements() {
  check_aws_identity

  if ! aws s3api head-bucket --bucket "$STATE_BUCKET" --region "$AWS_REGION" >/dev/null 2>&1; then
    echo "The state bucket does not exist. Run first: bash scripts/manage.sh -a bootstrap" >&2
    return 1
  fi

  if ! grep -q 'newTag: sha-' "$KUSTOMIZATION_FILE"; then
    echo "No image was published yet. Push to main, wait for GitHub Actions, and run git pull." >&2
    return 1
  fi
}

random_hex() {
  python3 -c 'import secrets; print(secrets.token_hex(32))'
}

# Usage: create_secret_once <name> <KEY=value lines>
# An existing secret is kept, so running start again does not break running pods.
create_secret_once() {
  if ! kubectl get secret "$1" -n "$APP_NAMESPACE" >/dev/null 2>&1; then
    kubectl create secret generic "$1" -n "$APP_NAMESPACE" \
      --from-env-file=<(printf '%s\n' "$2")
  fi
}

install_cluster_tools() {
  helm upgrade --install monitoring \
    oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack \
    --namespace monitoring \
    --create-namespace \
    --version "$MONITORING_VERSION" \
    --values "$MONITORING_VALUES_FILE" \
    --wait \
    --timeout 5m

  helm upgrade --install metrics-server metrics-server \
    --repo https://kubernetes-sigs.github.io/metrics-server/ \
    --namespace kube-system \
    --version "$METRICS_SERVER_VERSION" \
    --wait \
    --timeout 5m

  helm upgrade --install argocd \
    oci://ghcr.io/argoproj/argo-helm/argo-cd \
    --namespace "$ARGO_NAMESPACE" \
    --create-namespace \
    --version "$ARGOCD_VERSION" \
    --wait \
    --timeout 5m
}

# Asks for a password only when the database has no user, which is the first start.
create_user_if_missing() {
  local password="${GYM_PASSWORD:-}"
  local result=0

  kubectl exec deployment/"$APP_DEPLOYMENT" -n "$APP_NAMESPACE" -- \
    python manage_db.py has-user || result=$?

  if [[ "$result" == "0" ]]; then
    return 0
  elif [[ "$result" != "3" ]]; then
    echo "Could not check the application user." >&2
    return 1
  fi

  if [[ -z "$password" ]]; then
    read -rsp "Choose a password for $APP_USERNAME (at least 12 characters): " password
    echo
  fi

  printf '%s\n' "$password" |
    kubectl exec -i deployment/"$APP_DEPLOYMENT" -n "$APP_NAMESPACE" -- \
      python manage_db.py set-password "$APP_USERNAME"
}

start_environment() {
  local load_balancer_security_group_id
  local load_balancer_hostname
  local db_host

  check_start_requirements

  terraform -chdir="$TERRAFORM_DIR" init
  terraform -chdir="$TERRAFORM_DIR" apply

  load_balancer_security_group_id=$(terraform -chdir="$TERRAFORM_DIR" output -raw cloudfront_load_balancer_security_group_id)

  if [[ ! "$load_balancer_security_group_id" =~ ^sg-[0-9a-f]+$ ]]; then
    echo "Invalid load balancer security group ID: $load_balancer_security_group_id" >&2
    return 1
  fi

  db_host=$(terraform -chdir="$TERRAFORM_DIR" output -raw rds_host)

  connect_to_cluster

  kubectl create namespace "$APP_NAMESPACE" --dry-run=client -o yaml |
    kubectl apply -f -

  kubectl create configmap "$DB_CONFIG_MAP" -n "$APP_NAMESPACE" \
    --from-literal=DB_HOST="$db_host" \
    --from-literal=DB_PORT=5432 \
    --from-literal=DB_NAME="$DB_NAME" \
    --dry-run=client -o yaml | kubectl apply -f -

  create_secret_once "$DB_SECRET" "DB_USER=$DB_APP_USER
DB_PASSWORD=$(random_hex)"
  create_secret_once "$APP_SESSION_SECRET" "SECRET_KEY=$(random_hex)"

  start_db_tools
  create_app_role
  restore_latest_backup
  stop_db_tools

  install_cluster_tools

  sed "s/__LOAD_BALANCER_SECURITY_GROUP_ID__/$load_balancer_security_group_id/" "$ARGO_APPLICATION_FILE" |
    kubectl apply -f -
  kubectl wait --for=jsonpath='{.status.sync.status}'=Synced application/"$APP_NAME" -n "$ARGO_NAMESPACE" --timeout=300s
  kubectl wait --for=jsonpath='{.status.health.status}'=Healthy application/"$APP_NAME" -n "$ARGO_NAMESPACE" --timeout=300s

  create_user_if_missing

  kubectl wait \
    --for=jsonpath='{.status.loadBalancer.ingress}' \
    service/"$SERVICE_NAME" \
    -n "$APP_NAMESPACE" \
    --timeout=5m

  load_balancer_hostname=$(kubectl get service "$SERVICE_NAME" -n "$APP_NAMESPACE" \
    -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')

  terraform -chdir="$CLOUDFRONT_TERRAFORM_DIR" init

  terraform -chdir="$CLOUDFRONT_TERRAFORM_DIR" apply \
    -var="cloudfront_origin_domain=$load_balancer_hostname"

  echo "Application URL:"
  terraform -chdir="$CLOUDFRONT_TERRAFORM_DIR" output -raw cloudfront_url
  echo
}
