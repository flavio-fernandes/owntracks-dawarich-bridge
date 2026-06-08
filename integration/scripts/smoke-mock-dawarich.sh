#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

if ! command -v docker >/dev/null 2>&1; then
  echo "Docker is required for the mock integration." >&2
  exit 1
fi

if ! docker compose version >/dev/null 2>&1; then
  echo "Docker Compose v2 is required for the mock integration." >&2
  exit 1
fi

if ! command -v curl >/dev/null 2>&1; then
  echo "curl is required for the mock integration." >&2
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "jq is required for the mock integration." >&2
  exit 1
fi

if [ ! -f cmd/owntracks-dawarich-bridge/main.go ]; then
  echo "Bridge implementation is not complete yet." >&2
  exit 1
fi

compose=(docker compose -f integration/docker-compose.mock.yml)

cleanup() {
  "${compose[@]}" down --remove-orphans >/dev/null 2>&1 || true
}
trap cleanup EXIT

"${compose[@]}" up --build -d

for _ in $(seq 1 60); do
  if curl -fsS http://127.0.0.1:33010/healthz >/dev/null 2>&1; then
    break
  fi
  sleep 1
done

curl -fsS http://127.0.0.1:33010/healthz >/dev/null

curl -fsS \
  -X POST "http://127.0.0.1:33010/owntracks" \
  -u "owntracks:replace-me-with-random-token" \
  -H "Content-Type: application/json" \
  --data-binary @examples/sample-owntracks-location.json |
  jq -e '.ok == true and .forwarded == true and .place_created == true' >/dev/null

curl -fsS \
  -X POST "http://127.0.0.1:33010/owntracks" \
  -u "owntracks:replace-me-with-random-token" \
  -H "Content-Type: application/json" \
  --data-binary @examples/sample-owntracks-location.json |
  jq -e '.ok == true and .forwarded == true and .duplicate == true' >/dev/null

curl -fsS "http://127.0.0.1:33080/debug/state" |
  jq -e '.points == 2 and (.places | length) == 1' >/dev/null

echo "Mock Dawarich smoke test passed."
