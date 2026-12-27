# shellcheck shell=bash

# The load balancer accepts only CloudFront, so the test goes through the public URL.
smoke_test() {
  local url
  local api_status

  terraform -chdir="$CLOUDFRONT_TERRAFORM_DIR" init -input=false >/dev/null
  url=$(terraform -chdir="$CLOUDFRONT_TERRAFORM_DIR" output -raw cloudfront_url)

  echo "Testing $url/health"
  curl --fail --silent --show-error --retry 5 --retry-all-errors "$url/health"

  echo "Testing $url/ready"
  curl --fail --silent --show-error "$url/ready"

  echo "Testing $url/login"
  curl --fail --silent --show-error "$url/login" | grep '<form method="post" action="login">'

  echo "Testing that the data is closed without a login"
  api_status=$(curl --silent --output /dev/null --write-out '%{http_code}' "$url/api/plan")
  if [[ "$api_status" != "401" ]]; then
    echo "Expected 401 from /api/plan, received $api_status" >&2
    return 1
  fi

  echo "All smoke tests passed"
}
