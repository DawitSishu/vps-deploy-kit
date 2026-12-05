#!/usr/bin/env bash
# Redeploy the previously deployed tag (or an explicit one).
#
# Usage: scripts/rollback.sh [image-tag]
set -euo pipefail

DEPLOY_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$DEPLOY_DIR"
# shellcheck source=deploy/scripts/lib.sh
source scripts/lib.sh

TAG=${1:-}
if [[ -z $TAG ]]; then
  [[ -f .deploy/previous_tag ]] || die "no previous tag recorded; pass a tag explicitly"
  TAG=$(cat .deploy/previous_tag)
fi

log "rolling back to ${TAG}"
exec scripts/deploy.sh "$TAG"
