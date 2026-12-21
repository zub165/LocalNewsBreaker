#!/usr/bin/env bash
# Load repo-root .env for scripts and local builds.
# Usage: source "$(dirname "$0")/load_env.sh"
set -a
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -f "$ROOT/.env" ]; then
  # shellcheck disable=SC1091
  source "$ROOT/.env"
fi
set +a
