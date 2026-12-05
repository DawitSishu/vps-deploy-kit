# shellcheck shell=bash
# Small helpers shared by the deploy scripts. Source this file; do not execute it.

log() {
  printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$*"
}

die() {
  log "ERROR: $*" >&2
  exit 1
}

# get_env_var FILE KEY -> prints the last value of KEY in a KEY=VALUE file (empty if absent).
get_env_var() {
  local file=$1 key=$2
  grep -E "^${key}=" "$file" | tail -n 1 | cut -d= -f2- || true
}

# set_env_var FILE KEY VALUE -> replaces KEY in a KEY=VALUE file, or appends it.
set_env_var() {
  local file=$1 key=$2 value=$3 tmp
  tmp=$(mktemp)
  grep -v "^${key}=" "$file" >"$tmp" || true
  printf '%s=%s\n' "$key" "$value" >>"$tmp"
  # Write back with cat so the original file keeps its permissions.
  cat "$tmp" >"$file"
  rm -f "$tmp"
}
