# shellcheck shell=bash

TEST_URL="http://localhost:5055"
TEST_METRICS_URL="http://localhost:8055"
test_directory=""

compose() {
  docker compose -f tests/compose.test.yml "$@"
}

cleanup() {
  local result=$?

  if [[ "$result" != "0" ]]; then
    compose logs --tail=50 app || true
  fi
  if [[ -n "$test_directory" ]]; then
    rm -rf "$test_directory"
  fi

  compose down -v
}

# Usage: expect_status <status> <description> <curl arguments>
expect_status() {
  local expected="$1"
  local description="$2"
  local status
  shift 2

  status=$(curl --silent --output "$test_directory/response" --write-out '%{http_code}' \
    --cookie "$test_directory/cookies" "$@")

  if [[ "$status" != "$expected" ]]; then
    echo "FAILED: $description. Expected $expected, received $status" >&2
    cat "$test_directory/response" >&2
    return 1
  fi
  echo "ok: $description"
}

expect_in_response() {
  if ! grep -q -- "$1" "$test_directory/response"; then
    echo "FAILED: the response does not contain $1" >&2
    cat "$test_directory/response" >&2
    return 1
  fi
}

run_integration_checks() {
  local plan='"clientId":"test-client","sections":[{"id":"chest","name":"חזה","size":"","collapsed":false,"exercises":[{"id":"bench","name":"בנץ׳","reps":"6–8","sets":"3","rest":"3 דקות","image":"images/bench.jpeg"}]}],"tracking":{"bench":[{"weight":"50","reps":"8"},{"weight":"55","reps":"7"}]}'
  local json="Content-Type: application/json"

  test_directory=$(mktemp -d)
  touch "$test_directory/cookies"

  # Public pages and files
  expect_status 200 "health" "$TEST_URL/health"
  expect_status 200 "database connection" "$TEST_URL/ready"
  expect_status 302 "home page asks for a login" "$TEST_URL/"
  expect_status 200 "login page" "$TEST_URL/login"
  expect_status 200 "exercise image" "$TEST_URL/images/bench.jpeg"
  expect_status 200 "service worker" "$TEST_URL/sw.js"
  expect_status 401 "plan is closed without a login" "$TEST_URL/api/plan"
  expect_status 200 "registration page" "$TEST_URL/register"

  # Registration
  expect_status 400 "different passwords are rejected" \
    --data "username=tester" --data "email=tester@example.com" \
    --data "password=test-password" --data "confirm_password=other-password" "$TEST_URL/register"
  expect_status 400 "a short password is rejected" \
    --data "username=tester" --data "email=tester@example.com" \
    --data "password=short" --data "confirm_password=short" "$TEST_URL/register"
  expect_status 400 "an invalid email is rejected" \
    --data "username=tester" --data "email=tester" \
    --data "password=test-password" --data "confirm_password=test-password" "$TEST_URL/register"
  expect_status 302 "register the first user" \
    --data "username=tester" --data "email=tester@example.com" \
    --data "password=test-password" --data "confirm_password=test-password" "$TEST_URL/register"
  expect_status 409 "a taken username is rejected" \
    --data "username=Tester" --data "email=another@example.com" \
    --data "password=test-password" --data "confirm_password=test-password" "$TEST_URL/register"
  expect_status 409 "a taken email is rejected" \
    --data "username=another" --data "email=Tester@example.com" \
    --data "password=test-password" --data "confirm_password=test-password" "$TEST_URL/register"
  expect_status 302 "register the second user" \
    --data "username=friend" --data "email=friend@example.com" \
    --data "password=friend-password" --data "confirm_password=friend-password" "$TEST_URL/register"

  # Login
  expect_status 401 "wrong password" \
    --data "username=tester" --data "password=wrong-password" "$TEST_URL/login"
  expect_status 302 "correct password" --cookie-jar "$test_directory/cookies" \
    --data "username=tester" --data "password=test-password" "$TEST_URL/login"
  expect_status 200 "home page after a login" "$TEST_URL/"
  expect_in_response "תוכנית אימון"

  # Workout plan
  expect_status 200 "new user has no plan" "$TEST_URL/api/plan"
  expect_in_response '"version":0'
  expect_status 200 "save the plan" \
    --request PUT --header "$json" --data "{\"version\":0,$plan}" "$TEST_URL/api/plan"
  expect_in_response '"version":1'
  expect_status 409 "old version does not overwrite new data" \
    --request PUT --header "$json" --data "{\"version\":0,$plan}" "$TEST_URL/api/plan"
  expect_status 400 "unsafe image address is rejected" \
    --request PUT --header "$json" \
    --data "{\"version\":1,${plan/images\/bench.jpeg/https:\/\/example.com\/x.png}}" "$TEST_URL/api/plan"

  # Exercise photo
  printf '\xff\xd8\xff\xe0test-photo' >"$test_directory/photo.jpg"
  expect_status 204 "save a photo" --request PUT --header "Content-Type: image/jpeg" \
    --data-binary "@$test_directory/photo.jpg" "$TEST_URL/api/photos/bench"
  expect_status 200 "load the photo" "$TEST_URL/api/photos/bench"
  cmp "$test_directory/photo.jpg" "$test_directory/response"
  expect_status 400 "a file that is not a JPEG is rejected" --request PUT \
    --header "Content-Type: image/jpeg" --data "text" "$TEST_URL/api/photos/bench"

  # The second user must not see or change the data of the first user
  cp "$test_directory/cookies" "$test_directory/first-user-cookies"
  expect_status 302 "log in as the second user" --cookie-jar "$test_directory/cookies" \
    --data "username=friend" --data "password=friend-password" "$TEST_URL/login"
  expect_status 200 "the second user has an empty plan" "$TEST_URL/api/plan"
  expect_in_response '"version":0'
  expect_status 404 "the second user does not see the photo" "$TEST_URL/api/photos/bench"
  expect_status 401 "a page of another user cannot save" \
    --request PUT --header "$json" --header "X-User-Id: 999999" \
    --data "{\"version\":0,$plan}" "$TEST_URL/api/plan"
  expect_status 200 "the second user saves a plan" \
    --request PUT --header "$json" \
    --data "{\"version\":0,${plan/\"55\"/\"77\"}}" "$TEST_URL/api/plan"
  cp "$test_directory/first-user-cookies" "$test_directory/cookies"

  # The data must survive a new application container
  compose restart app
  compose up -d --wait
  expect_status 200 "load the plan after a restart" "$TEST_URL/api/plan"
  expect_in_response '"weight":"55"'
  expect_in_response '"version":1'

  # Metrics
  expect_status 200 "metrics" "$TEST_METRICS_URL/metrics"
  expect_in_response "flask_http_request_total"
  expect_status 404 "metrics are not public" "$TEST_URL/metrics"

  # Logout
  expect_status 302 "logout" --cookie-jar "$test_directory/cookies" \
    --request POST "$TEST_URL/logout"
  expect_status 401 "plan is closed after a logout" "$TEST_URL/api/plan"

  echo "All integration tests passed"
}

integration_test() {
  trap cleanup EXIT

  compose up -d --build --wait
  run_integration_checks
}
