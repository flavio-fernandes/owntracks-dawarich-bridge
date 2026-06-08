#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

if ! command -v go >/dev/null 2>&1; then
  echo "Go is required to run tests." >&2
  exit 1
fi

if find . -name '*.go' -print -quit | grep -q .; then
  test -z "$(gofmt -l .)"
  go vet ./...
  go test ./...
else
  echo "No Go files yet; scaffold-only repository."
fi
