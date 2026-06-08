#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

if ! command -v go >/dev/null 2>&1; then
  echo "Go is required to lint this project." >&2
  exit 1
fi

if find . -name '*.go' -print -quit | grep -q .; then
  test -z "$(gofmt -l .)"
  go vet ./...
else
  echo "No Go files yet; scaffold-only repository."
fi
