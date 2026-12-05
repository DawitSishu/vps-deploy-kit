#!/usr/bin/env bash
# Obtain the first Let's Encrypt certificate for $DOMAIN (run once per server).
#
# Nginx will not start without a certificate, and certbot needs Nginx to answer the HTTP-01
# challenge. The usual way out of that loop, which this script follows:
#   1. create a short-lived self-signed certificate
#   2. start the app and Nginx
#   3. delete the self-signed certificate and request a real one over the webroot
#   4. reload Nginx
#
# Usage: scripts/init-letsencrypt.sh        (FORCE=1 to re-issue an existing certificate)
# Prerequisites: DNS for $DOMAIN points at this server, ports 80 and 443 are open, and
# deploy/.env and deploy/app.env exist.
set -euo pipefail

DEPLOY_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$DEPLOY_DIR"
# shellcheck source=deploy/scripts/lib.sh
source scripts/lib.sh

[[ -f .env ]] || die ".env not found in $DEPLOY_DIR (copy .env.example)"
set -a
# shellcheck disable=SC1091
source .env
set +a
: "${DOMAIN:?DOMAIN must be set in .env}"
: "${LETSENCRYPT_EMAIL:?LETSENCRYPT_EMAIL must be set in .env}"

conf=data/certbot/conf
www=data/certbot/www
live="$conf/live/$DOMAIN"

if [[ -f "$live/fullchain.pem" && ! -f "$live/.dummy" && ${FORCE:-0} != 1 ]]; then
  log "a certificate for ${DOMAIN} already exists; set FORCE=1 to re-issue it"
  exit 0
fi

mkdir -p "$live" "$www"

log "creating a temporary self-signed certificate for ${DOMAIN}"
openssl req -x509 -nodes -newkey rsa:2048 -days 1 \
  -keyout "$live/privkey.pem" -out "$live/fullchain.pem" \
  -subj "/CN=${DOMAIN}" 2>/dev/null
touch "$live/.dummy"

log "starting app and nginx"
docker compose up -d app nginx

log "removing the temporary certificate"
rm -rf "${conf:?}/live/${DOMAIN}" "${conf:?}/archive/${DOMAIN}" "${conf:?}/renewal/${DOMAIN}.conf"

staging=()
if [[ ${LETSENCRYPT_STAGING:-0} == 1 ]]; then
  staging=(--staging)
  log "using the Let's Encrypt staging CA (certificates will not be trusted)"
fi

log "requesting a certificate for ${DOMAIN}"
docker compose run --rm --no-deps --entrypoint certbot certbot certonly \
  --webroot -w /var/www/certbot \
  --email "$LETSENCRYPT_EMAIL" -d "$DOMAIN" \
  --rsa-key-size 4096 --agree-tos --no-eff-email --non-interactive \
  ${staging[@]+"${staging[@]}"}

log "reloading nginx"
docker compose exec -T nginx nginx -s reload
log "done: https://${DOMAIN}"
