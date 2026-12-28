# shellcheck shell=bash

load_balancer_belongs_to_project() {
  local tags="${1//$'\r'/}"
  local cluster_tag="kubernetes.io/cluster/$CLUSTER_NAME"
  local service_tag="$APP_NAMESPACE/$SERVICE_NAME"

  grep -Fxq "$cluster_tag"$'\towned' <<<"$tags" &&
    grep -Fxq 'kubernetes.io/service-name'$'\t'"$service_tag" <<<"$tags"
}

delete_classic_load_balancers() {
  local load_balancer_names
  local load_balancer_name
  local remaining_name
  local tags
  local -a deleted_load_balancers=()

  load_balancer_names=$(aws elb describe-load-balancers \
    --region "$AWS_REGION" \
    --query 'LoadBalancerDescriptions[].LoadBalancerName' \
    --output text)

  for load_balancer_name in $load_balancer_names; do
    tags=$(aws elb describe-tags \
      --region "$AWS_REGION" \
      --load-balancer-names "$load_balancer_name" \
      --query 'TagDescriptions[0].Tags[].[Key,Value]' \
      --output text)

    if load_balancer_belongs_to_project "$tags"; then
      echo "Deleting project Classic Load Balancer: $load_balancer_name"
      aws elb delete-load-balancer \
        --region "$AWS_REGION" \
        --load-balancer-name "$load_balancer_name"
      deleted_load_balancers+=("$load_balancer_name")
    fi
  done

  for load_balancer_name in "${deleted_load_balancers[@]}"; do
    for _ in {1..60}; do
      remaining_name=$(aws elb describe-load-balancers \
        --region "$AWS_REGION" \
        --query "LoadBalancerDescriptions[?LoadBalancerName=='$load_balancer_name'].LoadBalancerName" \
        --output text) || return 1
      if [[ -z "$remaining_name" ]]; then
        echo "Classic Load Balancer deleted: $load_balancer_name"
        break
      fi
      sleep 5
    done

    if [[ -n "$remaining_name" ]]; then
      echo "Classic Load Balancer still exists after timeout: $load_balancer_name" >&2
      return 1
    fi
  done
}

delete_v2_load_balancers() {
  local load_balancer_arns
  local load_balancer_arn
  local tags
  local -a deleted_load_balancers=()

  load_balancer_arns=$(aws elbv2 describe-load-balancers \
    --region "$AWS_REGION" \
    --query 'LoadBalancers[].LoadBalancerArn' \
    --output text)

  for load_balancer_arn in $load_balancer_arns; do
    tags=$(aws elbv2 describe-tags \
      --region "$AWS_REGION" \
      --resource-arns "$load_balancer_arn" \
      --query 'TagDescriptions[0].Tags[].[Key,Value]' \
      --output text)

    if load_balancer_belongs_to_project "$tags"; then
      echo "Deleting project ELBv2 Load Balancer: $load_balancer_arn"
      aws elbv2 delete-load-balancer \
        --region "$AWS_REGION" \
        --load-balancer-arn "$load_balancer_arn"
      deleted_load_balancers+=("$load_balancer_arn")
    fi
  done

  for load_balancer_arn in "${deleted_load_balancers[@]}"; do
    aws elbv2 wait load-balancers-deleted \
      --region "$AWS_REGION" \
      --load-balancer-arns "$load_balancer_arn" || return 1
    echo "ELBv2 Load Balancer deleted: $load_balancer_arn"
  done
}

# Stops the app first, so no change can arrive after the backup was taken.
backup_before_stop() {
  local cluster_exists="$1"
  local database_exists

  database_exists=$(aws rds describe-db-instances --region "$AWS_REGION" \
    --query "contains(DBInstances[].DBInstanceIdentifier, '$DB_INSTANCE_NAME')" --output json)

  if [[ "$database_exists" != "true" ]]; then
    echo "The database does not exist. There is nothing to back up."
    return 0
  fi

  if [[ "$ALLOW_STOP_WITHOUT_BACKUP" == "true" ]]; then
    echo "WARNING: stopping without a new backup, because ALLOW_STOP_WITHOUT_BACKUP is true." >&2
    return 0
  fi

  if [[ "$cluster_exists" == "true" ]] &&
    stop_application_pods &&
    backup_database; then
    return 0
  fi

  echo "Nothing was destroyed, because the database could not be backed up." >&2
  echo "To bring the app back, run: bash scripts/manage.sh -a start" >&2
  echo "To destroy the data anyway, run: ALLOW_STOP_WITHOUT_BACKUP=true bash scripts/manage.sh -a stop" >&2
  return 1
}

# Call only after backup_before_stop succeeded. The next start turns the protection on again.
# Does nothing when the database does not exist, or when an earlier stop already did this.
allow_database_deletion() {
  local deletion_protection

  deletion_protection=$(aws rds describe-db-instances --region "$AWS_REGION" \
    --query "DBInstances[?DBInstanceIdentifier=='$DB_INSTANCE_NAME'].DeletionProtection | [0]" --output json)

  if [[ "$deletion_protection" != "true" ]]; then
    return 0
  fi

  echo "Turning off the deletion protection of the database"
  aws rds modify-db-instance \
    --db-instance-identifier "$DB_INSTANCE_NAME" \
    --region "$AWS_REGION" \
    --no-deletion-protection \
    --apply-immediately >/dev/null
  aws rds wait db-instance-available \
    --db-instance-identifier "$DB_INSTANCE_NAME" \
    --region "$AWS_REGION"
}

stop_application_pods() {
  local deployment
  local pods

  deployment=$(kubectl get deployment "$APP_DEPLOYMENT" -n "$APP_NAMESPACE" \
    --ignore-not-found -o name) || return 1
  if [[ -n "$deployment" ]]; then
    kubectl scale "$deployment" --replicas=0 -n "$APP_NAMESPACE" || return 1
  fi

  pods=$(kubectl get pods -l app="$APP_DEPLOYMENT" -n "$APP_NAMESPACE" -o name) || return 1
  if [[ -n "$pods" ]]; then
    kubectl wait --for=delete pod -l app="$APP_DEPLOYMENT" \
      -n "$APP_NAMESPACE" --timeout=120s
  fi
}

stop_environment() {
  local cluster_exists
  local argo_application_type

  check_aws_identity

  cluster_exists=$(aws eks list-clusters --region "$AWS_REGION" \
    --query "contains(clusters, '$CLUSTER_NAME')" --output json)

  if [[ "$cluster_exists" == "true" ]]; then
    connect_to_cluster
    # Without the Argo CD application, nothing recreates what is deleted below.
    argo_application_type=$(kubectl get crd applications.argoproj.io --ignore-not-found -o name)
    if [[ -n "$argo_application_type" ]]; then
      kubectl delete application "$APP_NAME" \
        -n "$ARGO_NAMESPACE" --ignore-not-found --timeout=300s
    fi
  fi

  backup_before_stop "$cluster_exists"

  if [[ "$cluster_exists" == "true" ]]; then
    kubectl delete service "$SERVICE_NAME" \
      -n "$APP_NAMESPACE" --ignore-not-found --wait=false
  fi

  delete_classic_load_balancers
  delete_v2_load_balancers

  if [[ "$cluster_exists" == "true" ]]; then
    kubectl delete service "$SERVICE_NAME" \
      -n "$APP_NAMESPACE" --ignore-not-found --timeout=300s
  fi

  terraform -chdir="$CLOUDFRONT_TERRAFORM_DIR" init
  terraform -chdir="$CLOUDFRONT_TERRAFORM_DIR" destroy \
    -var="cloudfront_origin_domain=example.com"

  terraform -chdir="$TERRAFORM_DIR" init
  allow_database_deletion
  terraform -chdir="$TERRAFORM_DIR" destroy

  echo "The environment was destroyed. The state, the backups and the GitHub role were kept."
  echo "If the GitHub variable DEPLOY_ENABLED is true, set it to false. Otherwise the next push to main creates the environment again."
}
