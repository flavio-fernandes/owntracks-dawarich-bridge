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

seed_output="$(
  "${compose[@]}" exec -T dawarich_app bin/rails runner - <<'RUBY'
    conn = ActiveRecord::Base.connection
    user = User.find_by(email: "bridge-integration@example.test") || User.first
    raise "No Dawarich user available for smoke fixture" unless user

    def table_columns(conn, table)
      conn.columns(table).each_with_object({}) { |column, memo| memo[column.name] = column }
    end

    def default_for_required_column(column, user_id)
      case column.name
      when "user_id" then user_id
      when "name" then "Bridge Smoke Helper"
      when "latitude" then 40.7128
      when "longitude" then -74.006
      when "timestamp" then 1_704_110_400
      when "duration" then 600
      when "started_at", "ended_at", "created_at", "updated_at" then Time.utc(2024, 1, 1, 12, 0, 0)
      else
        case column.type
        when :integer, :bigint then 0
        when :float, :decimal then 0
        when :boolean then false
        when :datetime, :time, :date then Time.utc(2024, 1, 1, 12, 0, 0)
        when :json, :jsonb then {}
        else "bridge-smoke-helper"
        end
      end
    end

    def insert_row(conn, table, values, expressions = {}, user_id:)
      columns = table_columns(conn, table)
      row = values.transform_keys(&:to_s).select { |name, _| columns.key?(name) }
      insert_expressions = expressions.select { |name, _| columns.key?(name) }
      columns.each do |name, column|
        next if name == "id" || row.key?(name) || insert_expressions.key?(name)
        next if column.null || !column.default.nil?

        row[name] = default_for_required_column(column, user_id)
      end

      names = row.keys + insert_expressions.keys
      sql_values = row.values.map { |value| conn.quote(value) } + insert_expressions.values
      conn.select_value(
        "INSERT INTO #{conn.quote_table_name(table)} " \
        "(#{names.map { |name| conn.quote_column_name(name) }.join(", ")}) " \
        "VALUES (#{sql_values.join(", ")}) RETURNING id"
      ).to_i
    end

    def lonlat_expression(conn, table, longitude, latitude)
      column = table_columns(conn, table)["lonlat"]
      cast = column&.sql_type.to_s.include?("geography") ? "::geography" : ""
      "ST_SetSRID(ST_MakePoint(#{longitude}, #{latitude}), 4326)#{cast}"
    end

    existing_place_ids = conn.select_values(
      "SELECT id FROM places " \
      "WHERE name = 'Bridge Smoke Helper Place' " \
      "OR (name = 'Suggested place' AND city = 'Smoke City' AND country = 'Smoke Country')"
    )
    if existing_place_ids.any?
      existing_visit_ids = conn.select_values(
        "SELECT id FROM visits WHERE place_id IN (#{existing_place_ids.join(",")})"
      )
      conn.execute("DELETE FROM place_visits WHERE place_id IN (#{existing_place_ids.join(",")})")
      conn.execute("DELETE FROM points WHERE visit_id IN (#{existing_visit_ids.join(",")})") if existing_visit_ids.any?
      conn.execute("DELETE FROM visits WHERE id IN (#{existing_visit_ids.join(",")})") if existing_visit_ids.any?
      conn.execute("DELETE FROM places WHERE id IN (#{existing_place_ids.join(",")})")
    end
    conn.execute("DELETE FROM points WHERE tracker_id = 'bridge-smoke-helper'") if table_columns(conn, "points").key?("tracker_id")

    base_time = Time.utc(2024, 1, 1, 12, 0, 0)
    place_id = insert_row(
      conn,
      "places",
      {
        name: "Bridge Smoke Helper Place",
        latitude: 40.7128,
        longitude: -74.0060,
        city: "Smoke City",
        country: "Smoke Country",
        user_id: user.id,
        created_at: base_time,
        updated_at: base_time
      },
      { "lonlat" => lonlat_expression(conn, "places", -74.0060, 40.7128) },
      user_id: user.id
    )

    suggested_place_id = insert_row(
      conn,
      "places",
      {
        name: "Suggested place",
        latitude: 40.7130,
        longitude: -74.0062,
        city: "Smoke City",
        country: "Smoke Country",
        user_id: user.id,
        created_at: base_time,
        updated_at: base_time
      },
      { "lonlat" => lonlat_expression(conn, "places", -74.0062, 40.7130) },
      user_id: user.id
    )

    visit_id = insert_row(
      conn,
      "visits",
      {
        place_id: place_id,
        user_id: user.id,
        started_at: base_time,
        ended_at: base_time + 600,
        duration: 600,
        created_at: base_time,
        updated_at: base_time
      },
      {},
      user_id: user.id
    )

    insert_row(
      conn,
      "place_visits",
      {
        place_id: place_id,
        visit_id: visit_id,
        created_at: base_time,
        updated_at: base_time
      },
      {},
      user_id: user.id
    )

    near_point_id = insert_row(
      conn,
      "points",
      {
        user_id: user.id,
        visit_id: visit_id,
        latitude: 40.71281,
        longitude: -74.00601,
        timestamp: base_time.to_i,
        accuracy: 5,
        battery: 88,
        tracker_id: "bridge-smoke-helper",
        city: "Smoke City",
        country: "Smoke Country",
        created_at: base_time,
        updated_at: base_time
      },
      { "lonlat" => lonlat_expression(conn, "points", -74.00601, 40.71281) },
      user_id: user.id
    )

    far_point_id = insert_row(
      conn,
      "points",
      {
        user_id: user.id,
        latitude: 41.0,
        longitude: -75.0,
        timestamp: (base_time + 60).to_i,
        accuracy: 5,
        battery: 77,
        tracker_id: "bridge-smoke-helper",
        city: "Far Smoke City",
        country: "Smoke Country",
        created_at: base_time + 60,
        updated_at: base_time + 60
      },
      { "lonlat" => lonlat_expression(conn, "points", -75.0, 41.0) },
      user_id: user.id
    )

    puts "BRIDGE_SMOKE_PLACE_ID=#{place_id}"
    puts "BRIDGE_SMOKE_SUGGESTED_PLACE_ID=#{suggested_place_id}"
    puts "BRIDGE_SMOKE_NEAR_POINT_ID=#{near_point_id}"
    puts "BRIDGE_SMOKE_FAR_POINT_ID=#{far_point_id}"
RUBY
)"

extract_seed_value() {
  printf '%s\n' "${seed_output}" |
    sed -n "s/^$1=//p" |
    tail -n 1
}

assert_contains() {
  haystack="$1"
  needle="$2"
  description="$3"

  case "${haystack}" in
    *"${needle}"*) ;;
    *)
      echo "Expected ${description} to contain: ${needle}" >&2
      printf '%s\n' "${haystack}" >&2
      exit 1
      ;;
  esac
}

assert_not_contains() {
  haystack="$1"
  needle="$2"
  description="$3"

  case "${haystack}" in
    *"${needle}"*)
      echo "Expected ${description} not to contain: ${needle}" >&2
      printf '%s\n' "${haystack}" >&2
      exit 1
      ;;
    *) ;;
  esac
}

assert_table_cell_contains() {
  haystack="$1"
  needle="$2"
  description="$3"

  if ! printf '%s\n' "${haystack}" | grep -Eq "(^|\\|)[[:space:]]*${needle}[[:space:]]*(\\||$)"; then
    echo "Expected ${description} to contain table cell: ${needle}" >&2
    printf '%s\n' "${haystack}" >&2
    exit 1
  fi
}

assert_table_cell_not_contains() {
  haystack="$1"
  needle="$2"
  description="$3"

  if printf '%s\n' "${haystack}" | grep -Eq "(^|\\|)[[:space:]]*${needle}[[:space:]]*(\\||$)"; then
    echo "Expected ${description} not to contain table cell: ${needle}" >&2
    printf '%s\n' "${haystack}" >&2
    exit 1
  fi
}

smoke_place_id="$(extract_seed_value BRIDGE_SMOKE_PLACE_ID)"
smoke_near_point_id="$(extract_seed_value BRIDGE_SMOKE_NEAR_POINT_ID)"
smoke_far_point_id="$(extract_seed_value BRIDGE_SMOKE_FAR_POINT_ID)"
db_container="$("${compose[@]}" ps -q dawarich_db)"

if [ -z "${smoke_place_id}" ] || [ -z "${smoke_near_point_id}" ] || [ -z "${smoke_far_point_id}" ] || [ -z "${db_container}" ]; then
  echo "Failed to prepare Dawarich helper smoke fixture." >&2
  printf '%s\n' "${seed_output}" >&2
  exit 1
fi

helper_env=(env DOCKER_CMD=docker DB_CONTAINER="${db_container}")

latest_output="$("${helper_env[@]}" scripts/dawarich-places.sh latest --limit 20)"
assert_contains "${latest_output}" "Bridge Smoke Helper Place" "dawarich-places latest output"
assert_table_cell_contains "${latest_output}" "${smoke_place_id}" "dawarich-places latest output"

unique_output="$("${helper_env[@]}" scripts/dawarich-places.sh unique --limit 20 --radius 150)"
assert_contains "${unique_output}" "Bridge Smoke Helper Place" "dawarich-places unique output"
assert_table_cell_contains "${unique_output}" "${smoke_near_point_id}" "dawarich-places unique output"
assert_table_cell_not_contains "${unique_output}" "${smoke_far_point_id}" "dawarich-places unique output"
assert_not_contains "${unique_output}" "Suggested place" "dawarich-places unique output"

points_output="$("${helper_env[@]}" scripts/dawarich-places.sh points "${smoke_place_id}" --limit 20 --radius 150)"
assert_table_cell_contains "${points_output}" "${smoke_near_point_id}" "dawarich-places points output"
assert_table_cell_not_contains "${points_output}" "${smoke_far_point_id}" "dawarich-places points output"

diagnose_output="$("${helper_env[@]}" scripts/dawarich-places.sh diagnose "${smoke_place_id}" --radius 150)"
assert_contains "${diagnose_output}" "points_within_radius" "dawarich-places diagnose output"
assert_contains "${diagnose_output}" "points_linked_via_visits" "dawarich-places diagnose output"
assert_table_cell_contains "${diagnose_output}" "${smoke_near_point_id}" "dawarich-places diagnose output"
assert_table_cell_contains "${diagnose_output}" "${smoke_far_point_id}" "dawarich-places diagnose output"

echo "Real Dawarich smoke test passed."
