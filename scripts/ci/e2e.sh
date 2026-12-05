#!/usr/bin/env bash
# End-to-end check of the production stack on a single machine (needs Docker, ports 80 and 443).
#
# Builds the sample app image, starts Nginx + app with a self-signed certificate for
# example.com, and verifies the proxy, the HTTP->HTTPS redirect, the ACME webroot and the
# security headers. Nothing leaves the machine and no real domain is involved.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
DOMAIN=example.com
IMAGE=vps-kit-app
TAG=ci

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

echo "==> building the app image"
docker build -t "$IMAGE:$TAG" --build-arg APP_VERSION="$TAG" "$ROOT/app"

cd "$ROOT/deploy"
cleanup() {
  docker compose logs --tail 30 || true
  docker compose down -v --remove-orphans || true
  rm -rf .env app.env data
}
trap cleanup EXIT

cat >.env <<ENV
DOMAIN=$DOMAIN
LETSENCRYPT_EMAIL=ops@$DOMAIN
IMAGE=$IMAGE
IMAGE_TAG=$TAG
ENV
cp app.env.example app.env

mkdir -p "data/certbot/conf/live/$DOMAIN" data/certbot/www/.well-known/acme-challenge
openssl req -x509 -nodes -newkey rsa:2048 -days 1 -subj "/CN=$DOMAIN" \
  -keyout "data/certbot/conf/live/$DOMAIN/privkey.pem" \
  -out "data/certbot/conf/live/$DOMAIN/fullchain.pem" 2>/dev/null
chmod -R a+rX data

echo "==> starting the stack"
docker compose up -d --wait --pull never app nginx

https() { curl -fsS --max-time 10 -k --resolve "$DOMAIN:443:127.0.0.1" "$@"; }

echo "==> proxied app health endpoint"
body=$(https "https://$DOMAIN/api/health")
echo "$body"
[[ $body == *'"status":"ok"'* ]] || fail "unexpected health payload"
[[ $body == *"\"version\":\"$TAG\""* ]] || fail "version was not baked into the image"

echo "==> app page renders through Nginx"
https "https://$DOMAIN/" | grep -q "vps-deploy-kit sample app" || fail "home page did not render"

echo "==> nginx's own health check"
[[ $(https "https://$DOMAIN/healthz") == "ok" ]] || fail "/healthz did not answer ok"

echo "==> HTTP redirects to HTTPS"
headers=$(curl -sS --max-time 10 -I --resolve "$DOMAIN:80:127.0.0.1" "http://$DOMAIN/some/path")
echo "$headers"
grep -q "301" <<<"$headers" || fail "expected a 301 redirect"
grep -qi "^location: https://$DOMAIN/some/path" <<<"$headers" || fail "wrong redirect target"

echo "==> ACME webroot is served over HTTP without redirect"
echo "probe-ok" >data/certbot/www/.well-known/acme-challenge/probe
chmod a+r data/certbot/www/.well-known/acme-challenge/probe
[[ $(curl -fsS --max-time 10 --resolve "$DOMAIN:80:127.0.0.1" "http://$DOMAIN/.well-known/acme-challenge/probe") == "probe-ok" ]] \
  || fail "ACME challenge path is not served"

echo "==> security headers"
sec=$(https -I "https://$DOMAIN/" | tr -d '\r')
grep -qi "^strict-transport-security:" <<<"$sec" || fail "missing HSTS header"
grep -qi "^x-content-type-options: nosniff" <<<"$sec" || fail "missing nosniff header"
grep -qi "^server: nginx$" <<<"$sec" || fail "server header should not expose the nginx version"

echo "==> app container runs as an unprivileged user"
uid=$(docker compose exec -T app id -u)
[[ $uid == 1001 ]] || fail "app runs as uid $uid"

echo "end-to-end checks passed"
