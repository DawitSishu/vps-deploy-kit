#!/usr/bin/env bash
# Deploy an image tag and roll back automatically if the new container does not become healthy.
#
# Usage: [IMAGE=<registry/name>] scripts/deploy.sh <image-tag>
#
# IMAGE is optional; when set it is written to .env so CI can control which image is run.
#
# What it does:
#   1. records the currently deployed tag (IMAGE_TAG in .env)
#   2. points .env at the new tag, pulls the image and recreates only the app container
#   3. waits for the container's Docker health check to report "healthy"
#   4. on success: records the tag, makes sure nginx/certbot are up (once a certificate exists),
#      prunes old images
#   5. on failure: prints the app logs and redeploys the previous tag
#
# Note: with a single app container there is a short window while it is being replaced during
# which Nginx answers 502. See the README ("Limitations") for the blue/green alternative.
set -euo pipefail

DEPLOY_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$DEPLOY_DIR"
# shellcheck source=deploy/scripts/lib.sh
source scripts/lib.sh

TAG=${1:-}
[[ -n $TAG ]] || die "usage: scripts/deploy.sh <image-tag>"
[[ $TAG =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$ ]] || die "invalid image tag: $TAG"
[[ -f .env ]] || die ".env not found in $DEPLOY_DIR (copy .env.example)"
[[ -f app.env ]] || die "app.env not found in $DEPLOY_DIR (copy app.env.example)"

if [[ -n ${IMAGE:-} ]]; then
  [[ $IMAGE =~ ^[a-z0-9][a-z0-9._/:-]*$ ]] || die "invalid image name: $IMAGE"
  set_env_var .env IMAGE "$IMAGE"
fi

HEALTH_TIMEOUT=${HEALTH_TIMEOUT:-90}
HEALTH_INTERVAL=${HEALTH_INTERVAL:-3}
STATE_DIR=.deploy
mkdir -p "$STATE_DIR"

previous=$(get_env_var .env IMAGE_TAG)

wait_healthy() {
  local deadline=$((SECONDS + HEALTH_TIMEOUT)) cid status
  while ((SECONDS < deadline)); do
    cid=$(docker compose ps -q app)
    if [[ -n $cid ]]; then
      status=$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$cid")
      case $status in
        healthy) return 0 ;;
        unhealthy) return 1 ;;
      esac
    fi
    sleep "$HEALTH_INTERVAL"
  done
  return 1
}

apply_tag() {
  set_env_var .env IMAGE_TAG "$1"
  docker compose pull app
  docker compose up -d --no-deps app
}

log "deploying ${TAG} (currently: ${previous:-none})"

if apply_tag "$TAG" && wait_healthy; then
  echo "$TAG" >"$STATE_DIR/current_tag"
  if [[ -n $previous && $previous != "$TAG" ]]; then
    echo "$previous" >"$STATE_DIR/previous_tag"
  fi
  domain=$(get_env_var .env DOMAIN)
  if [[ -n $domain && -f data/certbot/conf/live/$domain/fullchain.pem ]]; then
    docker compose up -d nginx certbot
    docker compose exec -T nginx nginx -s reload
  else
    log "no TLS certificate for '${domain}' yet, so nginx is not started: run scripts/init-letsencrypt.sh once"
  fi
  docker image prune -f >/dev/null
  log "deploy of ${TAG} succeeded"
  exit 0
fi

log "deploy of ${TAG} failed; last app log lines:"
docker compose logs --tail 50 app || true

if [[ -n $previous && $previous != "$TAG" ]]; then
  log "rolling back to ${previous}"
  if apply_tag "$previous" && wait_healthy; then
    log "rolled back to ${previous}"
  else
    die "rollback to ${previous} also failed; manual intervention needed"
  fi
else
  log "no previous tag to roll back to"
fi
exit 1
