#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

if [ -z "${DAWARICH_URL:-}" ] || [ -z "${DAWARICH_API_KEY:-}" ]; then
  echo "Set DAWARICH_URL and DAWARICH_API_KEY for the non-production Dawarich test." >&2
  echo "If Dawarich API-key bootstrapping changes upstream, create a throwaway key manually." >&2
  exit 1
fi

echo "TODO: wait for Dawarich, send fake OwnTracks POI, verify Place via API."
exit 1
