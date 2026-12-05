#!/usr/bin/env bash
# Validate deploy/compose.yaml against the example env files (needs Docker with the compose plugin).
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../../deploy"
trap 'rm -f .env app.env' EXIT

cp .env.example .env
cp app.env.example app.env

docker compose config --quiet
echo "compose file is valid"

# The stack must contain exactly the services the scripts rely on.
services=$(docker compose config --services | sort | tr '\n' ' ')
if [[ $services != "app certbot nginx " ]]; then
  echo "unexpected services: $services" >&2
  exit 1
fi
echo "services: $services"
