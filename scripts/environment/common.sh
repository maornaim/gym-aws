# shellcheck shell=bash

check_aws_identity() {
  local identity
  identity=$(aws sts get-caller-identity --query Arn --output text)

  if [[ "$identity" != "$CLUSTER_ADMIN_ARN" ]]; then
    echo "Active AWS identity: $identity" >&2
    echo "Expected:            $CLUSTER_ADMIN_ARN" >&2
    echo "Switch AWS_PROFILE, or change CLUSTER_ADMIN_ARN in scripts/config.sh and cluster_admin_arn in terraform/environment/variables.tf." >&2
    return 1
  fi
}

connect_to_cluster() {
  mkdir -p "$(dirname "$KUBECONFIG")"
  aws eks update-kubeconfig \
    --name "$CLUSTER_NAME" \
    --region "$AWS_REGION"
}

bootstrap_account() {
  check_aws_identity
  terraform -chdir="$BOOTSTRAP_TERRAFORM_DIR" init
  terraform -chdir="$BOOTSTRAP_TERRAFORM_DIR" apply
}
