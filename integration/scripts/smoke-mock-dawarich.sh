#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

if ! command -v docker >/dev/null 2>&1; then
  echo "Docker is required for the mock integration." >&2
  exit 1
fi

if [ ! -f cmd/owntracks-dawarich-bridge/main.go ]; then
  echo "Bridge implementation is not complete yet." >&2
  exit 1
fi

echo "TODO: start integration/docker-compose.mock.yml, send fake POI, verify dedupe."
exit 1
