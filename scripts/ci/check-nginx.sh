#!/usr/bin/env bash
# Render the Nginx template exactly as the container does and run `nginx -t` on the result.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# A throw-away certificate so that the ssl_certificate paths exist.
mkdir -p "$tmp/letsencrypt/live/example.com"
openssl req -x509 -nodes -newkey rsa:2048 -days 1 -subj "/CN=example.com" \
  -keyout "$tmp/letsencrypt/live/example.com/privkey.pem" \
  -out "$tmp/letsencrypt/live/example.com/fullchain.pem" 2>/dev/null

docker run --rm \
  --add-host app:127.0.0.1 \
  -e DOMAIN=example.com -e UPSTREAM_HOST=app -e UPSTREAM_PORT=3000 \
  -v "$ROOT/deploy/nginx/templates:/etc/nginx/templates:ro" \
  -v "$tmp/letsencrypt:/etc/letsencrypt:ro" \
  nginx:1.27-alpine nginx -t
