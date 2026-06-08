#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

if ! command -v docker >/dev/null 2>&1; then
  echo "Docker is required for the real Dawarich integration." >&2
  exit 1
fi

if ! docker compose version >/dev/null 2>&1; then
  echo "Docker Compose v2 is required for the real Dawarich integration." >&2
  exit 1
fi

if ! command -v curl >/dev/null 2>&1; then
  echo "curl is required for the real Dawarich integration." >&2
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "jq is required for the real Dawarich integration." >&2
  exit 1
fi

case "$(uname -m)" in
  aarch64|arm64)
    export DAWARICH_POSTGIS_IMAGE="${DAWARICH_POSTGIS_IMAGE:-imresamu/postgis:17-3.5-alpine}"
    ;;
esac

compose=(docker compose -f integration/docker-compose.dawarich.yml)
export DAWARICH_URL="http://127.0.0.1:33030"

cleanup() {
  "${compose[@]}" down --remove-orphans --volumes >/dev/null 2>&1 || true
}
trap cleanup EXIT

"${compose[@]}" up -d dawarich_redis dawarich_db dawarich_app dawarich_sidekiq

integration/scripts/wait-for-dawarich.sh "${DAWARICH_URL}"

api_key="$(
  "${compose[@]}" exec -T dawarich_app bin/rails runner '
    require "securerandom"

    user = User.find_or_initialize_by(email: "bridge-integration@example.test")
    user.password = "safepassword"
    user.password_confirmation = "safepassword"
    user.admin = true if user.respond_to?(:admin=)
    user.confirmed_at = Time.current if user.respond_to?(:confirmed_at=)
    user.api_key = SecureRandom.hex(16) if user.respond_to?(:api_key=) && user.api_key.blank?
    user.save!

    puts user.api_key
  ' | tail -n 1
)"

if [ -z "${api_key}" ]; then
  echo "Failed to bootstrap a Dawarich API key." >&2
  exit 1
fi

export DAWARICH_API_KEY="${api_key}"
"${compose[@]}" up --build -d owntracks-dawarich-bridge

for _ in $(seq 1 60); do
  if curl -fsS http://127.0.0.1:33020/healthz >/dev/null 2>&1; then
    break
  fi
  sleep 1
done

curl -fsS http://127.0.0.1:33020/healthz >/dev/null

curl -fsS \
  -X POST "http://127.0.0.1:33020/owntracks" \
  -u "owntracks:replace-me-with-random-token" \
  -H "Content-Type: application/json" \
  --data-binary @examples/sample-owntracks-location.json |
  jq -e '.ok == true and .forwarded == true and .place_created == true' >/dev/null

curl -fsS \
  -X POST "http://127.0.0.1:33020/owntracks" \
  -u "owntracks:replace-me-with-random-token" \
  -H "Content-Type: application/json" \
  --data-binary @examples/sample-owntracks-location.json |
  jq -e '.ok == true and .forwarded == true and .duplicate == true' >/dev/null

places_json="$(
  curl -fsS \
    "${DAWARICH_URL}/api/v1/places?api_key=${DAWARICH_API_KEY}" |
    jq '.'
)"

printf '%s\n' "${places_json}" |
  jq -e '
      if type == "array" then .
      else (.places // .data // .results // [])
      end
      | map(select(.name == "Example Test Place"))
      | length == 1
    ' >/dev/null

echo "Real Dawarich smoke test passed."
