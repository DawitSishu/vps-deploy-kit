#!/usr/bin/env bash
# Tests for deploy/scripts/{deploy,rollback}.sh using a fake `docker` binary.
# Usage: tests/deploy.test.sh
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
failures=0
checks=0

assert_eq() { # description expected actual
  checks=$((checks + 1))
  if [[ $2 == "$3" ]]; then
    printf '  ok   %s\n' "$1"
  else
    printf '  FAIL %s\n       expected: %s\n       actual:   %s\n' "$1" "$2" "$3"
    failures=$((failures + 1))
  fi
}

assert_contains() { # description haystack needle
  checks=$((checks + 1))
  if [[ $2 == *"$3"* ]]; then
    printf '  ok   %s\n' "$1"
  else
    printf '  FAIL %s\n       missing: %s\n' "$1" "$3"
    failures=$((failures + 1))
  fi
}

new_sandbox() { # prints the sandbox path; initial tag is $1
  local dir
  dir=$(mktemp -d)
  cp -R "$ROOT/deploy" "$dir/deploy"
  printf 'DOMAIN=example.com\nIMAGE=ghcr.io/example/app\nIMAGE_TAG=%s\n' "$1" >"$dir/deploy/.env"
  : >"$dir/deploy/app.env"
  mkdir -p "$dir/deploy/data/certbot/conf/live/example.com"
  : >"$dir/deploy/data/certbot/conf/live/example.com/fullchain.pem"
  : >"$dir/docker.log"
  echo "$dir"
}

run_script() { # sandbox script [args...]
  local sandbox=$1 script=$2
  shift 2
  PATH="$ROOT/tests/stubs:$PATH" STUB_LOG="$sandbox/docker.log" \
    HEALTH_TIMEOUT=2 HEALTH_INTERVAL=0 "$sandbox/deploy/scripts/$script" "$@" >"$sandbox/out.log" 2>&1
}

echo "deploy.sh: successful deploy"
sb=$(new_sandbox v1)
run_script "$sb" deploy.sh v2
assert_eq "exit code is 0" 0 $?
assert_eq ".env points at the new tag" "IMAGE_TAG=v2" "$(grep '^IMAGE_TAG=' "$sb/deploy/.env")"
assert_eq "current tag recorded" v2 "$(cat "$sb/deploy/.deploy/current_tag")"
assert_eq "previous tag recorded" v1 "$(cat "$sb/deploy/.deploy/previous_tag")"
assert_contains "app image was pulled" "$(cat "$sb/docker.log")" "docker compose pull app"
assert_contains "only the app container was recreated" "$(cat "$sb/docker.log")" "docker compose up -d --no-deps app"
assert_contains "nginx was reloaded" "$(cat "$sb/docker.log")" "nginx -s reload"
assert_eq ".env keeps its other settings" "DOMAIN=example.com" "$(grep '^DOMAIN=' "$sb/deploy/.env")"

echo "deploy.sh: no certificate yet means nginx is left alone"
sb=$(new_sandbox v1)
rm "$sb/deploy/data/certbot/conf/live/example.com/fullchain.pem"
run_script "$sb" deploy.sh v2
assert_eq "exit code is 0" 0 $?
assert_eq "nginx was not started" "" "$(grep -c 'nginx' "$sb/docker.log" | grep -v '^0$' || true)"
assert_contains "tells the operator what to do" "$(cat "$sb/out.log")" "init-letsencrypt.sh"

echo "rollback.sh: returns to the previous tag"
run_script "$sb" rollback.sh
assert_eq "exit code is 0" 0 $?
assert_eq ".env points back at v1" "IMAGE_TAG=v1" "$(grep '^IMAGE_TAG=' "$sb/deploy/.env")"
assert_eq "current tag is v1 again" v1 "$(cat "$sb/deploy/.deploy/current_tag")"

echo "deploy.sh: IMAGE override"
sb=$(new_sandbox v1)
IMAGE=ghcr.io/acme/web-app run_script "$sb" deploy.sh v2
assert_eq "exit code is 0" 0 $?
assert_eq "IMAGE is written to .env" "IMAGE=ghcr.io/acme/web-app" "$(grep '^IMAGE=' "$sb/deploy/.env")"
IMAGE='bad image;x' run_script "$sb" deploy.sh v3
assert_eq "invalid IMAGE is rejected" 1 $?
assert_eq "tag stays v2 after the rejected deploy" "IMAGE_TAG=v2" "$(grep '^IMAGE_TAG=' "$sb/deploy/.env")"

echo "deploy.sh: unhealthy release is rolled back automatically"
sb=$(new_sandbox v1)
run_script "$sb" deploy.sh v2
run_script "$sb" deploy.sh v3-bad
assert_eq "exit code is 1" 1 $?
assert_eq ".env is restored to the last good tag" "IMAGE_TAG=v2" "$(grep '^IMAGE_TAG=' "$sb/deploy/.env")"
assert_eq "current tag still points at the last good release" v2 "$(cat "$sb/deploy/.deploy/current_tag")"
assert_contains "rollback is announced" "$(cat "$sb/out.log")" "rolled back to v2"
assert_contains "app logs were shown" "$(cat "$sb/docker.log")" "docker compose logs --tail 50 app"

echo "deploy.sh: unhealthy first release has nothing to roll back to"
sb=$(new_sandbox "")
run_script "$sb" deploy.sh v1-bad
assert_eq "exit code is 1" 1 $?
assert_contains "says there is no previous tag" "$(cat "$sb/out.log")" "no previous tag"

echo "deploy.sh: input validation"
sb=$(new_sandbox v1)
run_script "$sb" deploy.sh 'bad tag;rm -rf /'
assert_eq "invalid tag is rejected" 1 $?
assert_eq "no docker call was made" "" "$(cat "$sb/docker.log")"
run_script "$sb" deploy.sh
assert_eq "missing tag is rejected" 1 $?
rm "$sb/deploy/app.env"
run_script "$sb" deploy.sh v2
assert_eq "missing app.env is rejected" 1 $?

echo "rollback.sh: no previous tag"
sb=$(new_sandbox v1)
run_script "$sb" rollback.sh
assert_eq "fails when nothing was recorded" 1 $?

echo "lib.sh: env file helpers"
# shellcheck source=deploy/scripts/lib.sh
source "$ROOT/deploy/scripts/lib.sh"
tmp=$(mktemp)
printf 'A=1\nB=two=2\n' >"$tmp"
assert_eq "get_env_var reads a value containing '='" "two=2" "$(get_env_var "$tmp" B)"
set_env_var "$tmp" A 9
set_env_var "$tmp" C new
assert_eq "set_env_var replaces and appends" "B=two=2 A=9 C=new" "$(tr '\n' ' ' <"$tmp" | sed 's/ $//')"
assert_eq "get_env_var returns empty for a missing key" "" "$(get_env_var "$tmp" MISSING)"

echo
echo "$((checks - failures))/$checks checks passed"
exit $((failures > 0 ? 1 : 0))
