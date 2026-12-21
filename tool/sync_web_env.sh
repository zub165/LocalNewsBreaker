#!/usr/bin/env bash
# Copy VITE_* and shared vars from repo-root .env → web/.env for Vite dev/build.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/load_env.sh"

WEB_ENV="$ROOT/web/.env"
{
  echo "# Auto-synced from $ROOT/.env — run: bash tool/sync_web_env.sh"
  echo "VITE_API_BASE_URL=${VITE_API_BASE_URL:-https://citizen-api.mywaitime.com}"
} > "$WEB_ENV"
echo "Wrote $WEB_ENV"
