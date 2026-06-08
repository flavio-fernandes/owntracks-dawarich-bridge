#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

if ! command -v go >/dev/null 2>&1; then
  echo "Go is required to run locally." >&2
  exit 1
fi

if [ ! -f cmd/owntracks-dawarich-bridge/main.go ]; then
  echo "cmd/owntracks-dawarich-bridge/main.go is not implemented yet." >&2
  exit 1
fi

go run ./cmd/owntracks-dawarich-bridge
