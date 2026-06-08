#!/usr/bin/env bash
set -euo pipefail

url="${1:-${DAWARICH_URL:-}}"

if [ -z "${url}" ]; then
  echo "Usage: integration/scripts/wait-for-dawarich.sh <url>" >&2
  exit 1
fi

for attempt in $(seq 1 60); do
  if curl -fsS "${url}" >/dev/null 2>&1; then
    echo "Dawarich responded at ${url}"
    exit 0
  fi
  sleep 2
done

echo "Timed out waiting for Dawarich at ${url}" >&2
exit 1
