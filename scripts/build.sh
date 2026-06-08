#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

if ! command -v go >/dev/null 2>&1; then
  echo "Go is required to build this project." >&2
  exit 1
fi

if [ ! -f cmd/owntracks-dawarich-bridge/main.go ]; then
  echo "cmd/owntracks-dawarich-bridge/main.go is not implemented yet." >&2
  exit 1
fi

mkdir -p dist
go build -trimpath -ldflags "-s -w" -o dist/owntracks-dawarich-bridge ./cmd/owntracks-dawarich-bridge
echo "Built dist/owntracks-dawarich-bridge"
