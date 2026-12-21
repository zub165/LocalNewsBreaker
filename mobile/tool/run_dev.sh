#!/usr/bin/env bash
# Run Flutter app with credentials from repo-root .env
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source "$(cd "$(dirname "$0")/../.." && pwd)/tool/load_env.sh"

API_URL="${API_BASE_URL:-https://citizen-api.mywaitime.com}"
NEWS_KEY="${NEWS_API_KEY:-}"
ARGS=(--dart-define=API_BASE_URL="$API_URL")
if [ -n "$NEWS_KEY" ]; then
  ARGS+=(--dart-define=NEWS_API_KEY="$NEWS_KEY")
fi

echo "API_BASE_URL=$API_URL"
flutter run "${ARGS[@]}" "$@"
