#!/usr/bin/env bash
set -euo pipefail

DB_CONTAINER="${DB_CONTAINER:-dawarich_db}"
DOCKER_CMD="${DOCKER_CMD:-sudo docker}"
DEFAULT_LIMIT="${DEFAULT_LIMIT:-100}"
DEFAULT_RADIUS_M="${DEFAULT_RADIUS_M:-150}"
read -r -a DOCKER_CMD_ARGS <<< "$DOCKER_CMD"

usage() {
  cat <<USAGE
Usage:
  $(basename "$0") latest [--limit N] [--include-suggested]
  $(basename "$0") unique [--limit N] [--radius M] [--include-suggested]
  $(basename "$0") points PLACE_ID_OR_NAME [--limit N] [--radius M]
  $(basename "$0") points-linked PLACE_ID_OR_NAME [--limit N]
  $(basename "$0") diagnose PLACE_ID_OR_NAME [--radius M]

Examples:
  $(basename "$0") latest
  $(basename "$0") latest --include-suggested
  $(basename "$0") unique --limit 25
  $(basename "$0") unique --radius 100
  $(basename "$0") unique --include-suggested
  $(basename "$0") points Home
  $(basename "$0") points "Home Copy" --radius 100
  $(basename "$0") points 42 --limit 200 --radius 100
  $(basename "$0") points-linked Home
  $(basename "$0") diagnose Home

Environment:
  DB_CONTAINER=dawarich_db
  DOCKER_CMD="sudo docker"
  DEFAULT_LIMIT=100
  DEFAULT_RADIUS_M=150

Notes:
  "latest" and "unique" hide places named "Suggested place" by default.
  Use --include-suggested to include them.
USAGE
}

psql_do() {
  "${DOCKER_CMD_ARGS[@]}" exec -i "$DB_CONTAINER" \
    sh -lc 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v ON_ERROR_STOP=1 -P pager=off -P null="(null)" "$@"' \
    sh "$@"
}

is_uint() {
  [[ "${1:-}" =~ ^[0-9]+$ ]]
}

is_number() {
  [[ "${1:-}" =~ ^[0-9]+([.][0-9]+)?$ ]]
}

parse_common_args() {
  limit="$DEFAULT_LIMIT"
  radius_m="$DEFAULT_RADIUS_M"
  include_suggested=0
  args=()

  while (($#)); do
    case "$1" in
      -h|--help)
        usage
        exit 0
        ;;
      -n|--limit)
        shift
        [[ $# -gt 0 ]] || { echo "ERROR: --limit requires a number" >&2; exit 2; }
        limit="$1"
        ;;
      --limit=*)
        limit="${1#--limit=}"
        ;;
      --radius)
        shift
        [[ $# -gt 0 ]] || { echo "ERROR: --radius requires meters" >&2; exit 2; }
        radius_m="$1"
        ;;
      --radius=*)
        radius_m="${1#--radius=}"
        ;;
      --include-suggested)
        include_suggested=1
        ;;
      *)
        args+=("$1")
        ;;
    esac
    shift
  done

  if ! is_uint "$limit" || [[ "$limit" -eq 0 ]]; then
    echo "ERROR: limit must be a positive integer" >&2
    exit 2
  fi

  if ! is_number "$radius_m"; then
    echo "ERROR: radius must be a positive number of meters" >&2
    exit 2
  fi
}

sanity_check() {
  local missing
  missing="$(psql_do -qAt <<'SQL'
WITH required(name) AS (
  VALUES
    ('public.visits'),
    ('public.places'),
    ('public.place_visits'),
    ('public.points')
)
SELECT name
FROM required
WHERE to_regclass(name) IS NULL
ORDER BY name;
SQL
)"

  if [[ -n "$missing" ]]; then
    echo "ERROR: expected Dawarich table(s) missing:" >&2
    printf '%s\n' "$missing" >&2
    exit 1
  fi
}

resolve_place() {
  local raw_place="$1"
  local matches count

  matches="$(psql_do -qAt -F '|' -v place="$raw_place" <<'SQL'
WITH input AS (
  SELECT
    :'place' AS raw,
    lower(regexp_replace(btrim(:'place'), '[[:space:]]+', ' ', 'g')) AS norm,
    (:'place' ~ '^[0-9]+$') AS is_id
), candidates AS (
  SELECT
    p.id,
    p.name,
    coalesce(p.city, '') AS city,
    coalesce(p.country, '') AS country,
    p.latitude,
    p.longitude,
    CASE
      WHEN i.is_id AND p.id::text = i.raw THEN 0
      WHEN lower(regexp_replace(btrim(p.name), '[[:space:]]+', ' ', 'g')) = i.norm THEN 1
      WHEN lower(regexp_replace(btrim(p.name), '[[:space:]]+', ' ', 'g')) LIKE '%' || i.norm || '%' THEN 2
      ELSE 99
    END AS match_rank
  FROM places p
  CROSS JOIN input i
  WHERE
       (i.is_id AND p.id::text = i.raw)
    OR lower(regexp_replace(btrim(p.name), '[[:space:]]+', ' ', 'g')) = i.norm
    OR lower(regexp_replace(btrim(p.name), '[[:space:]]+', ' ', 'g')) LIKE '%' || i.norm || '%'
), best_rank AS (
  SELECT min(match_rank) AS match_rank
  FROM candidates
)
SELECT id, name, city, country, latitude, longitude, match_rank
FROM candidates
WHERE match_rank = (SELECT match_rank FROM best_rank)
ORDER BY name, id
LIMIT 25;
SQL
)"

  if [[ -z "$matches" ]]; then
    echo "ERROR: no place matched: $raw_place" >&2
    echo "Try: $(basename "$0") unique" >&2
    exit 1
  fi

  count="$(printf '%s\n' "$matches" | sed '/^$/d' | wc -l | tr -d ' ')"

  if [[ "$count" -ne 1 ]]; then
    echo "ERROR: ambiguous place: $raw_place" >&2
    echo "Use the numeric place_id from this list:" >&2
    echo "place_id|name|city|country|latitude|longitude|match_rank" >&2
    printf '%s\n' "$matches" >&2
    exit 2
  fi

  IFS='|' read -r \
    RESOLVED_PLACE_ID \
    RESOLVED_PLACE_NAME \
    RESOLVED_PLACE_CITY \
    RESOLVED_PLACE_COUNTRY \
    RESOLVED_PLACE_LATITUDE \
    RESOLVED_PLACE_LONGITUDE \
    RESOLVED_MATCH_RANK <<< "$matches"
}

show_resolved_place() {
  echo "== place =="
  printf 'place_id=%s name=%s city=%s country=%s lat=%s lon=%s\n' \
    "$RESOLVED_PLACE_ID" \
    "$RESOLVED_PLACE_NAME" \
    "${RESOLVED_PLACE_CITY:-}" \
    "${RESOLVED_PLACE_COUNTRY:-}" \
    "${RESOLVED_PLACE_LATITUDE:-}" \
    "${RESOLVED_PLACE_LONGITUDE:-}"
  echo
}

latest_visits() {
  psql_do -v limit="$limit" -v include_suggested="$include_suggested" <<'SQL'
SELECT
  v.id AS visit_id,
  p.id AS place_id,
  p.name AS place_name,
  p.city,
  p.country,
  v.started_at,
  v.ended_at,
  round(v.duration / 60.0, 1) AS minutes,
  count(pt.id) AS point_count
FROM visits v
LEFT JOIN LATERAL (
  SELECT pv.place_id
  FROM place_visits pv
  WHERE pv.visit_id = v.id
  ORDER BY pv.created_at DESC, pv.place_id DESC
  LIMIT 1
) pv ON true
JOIN places p ON p.id = COALESCE(v.place_id, pv.place_id)
LEFT JOIN points pt ON pt.visit_id = v.id
WHERE
     (:include_suggested)::int = 1
  OR lower(regexp_replace(btrim(coalesce(p.name, '')), '[[:space:]]+', ' ', 'g')) <> 'suggested place'
GROUP BY
  v.id, p.id, p.name, p.city, p.country,
  v.started_at, v.ended_at, v.duration
ORDER BY v.ended_at DESC NULLS LAST, v.started_at DESC NULLS LAST, v.id DESC
LIMIT :limit;
SQL
}

unique_places() {
  psql_do -v limit="$limit" -v radius_m="$radius_m" -v include_suggested="$include_suggested" <<'SQL'
WITH place_activity AS (
  SELECT
    p.id AS place_id,
    p.name AS place_name,
    p.city,
    p.country,

    latest_pt.point_id AS latest_point_id,
    latest_pt.point_time_utc AS latest_point_time_utc,
    latest_pt.point_created_at AS latest_point_created_at,
    latest_pt.meters_from_place AS latest_point_meters_from_place,

    latest_visit.visit_id AS latest_visit_id,
    latest_visit.started_at AS latest_visit_started_at,
    latest_visit.ended_at AS latest_visit_ended_at,
    latest_visit.minutes AS latest_visit_minutes,
    latest_visit.point_count AS latest_visit_point_count
  FROM places p

  LEFT JOIN LATERAL (
    SELECT
      pt.id AS point_id,
      to_timestamp(pt.timestamp) AT TIME ZONE 'UTC' AS point_time_utc,
      pt.created_at AS point_created_at,
      round(ST_Distance(pt.lonlat, p.lonlat)::numeric, 1) AS meters_from_place
    FROM points pt
    WHERE pt.lonlat IS NOT NULL
      AND p.lonlat IS NOT NULL
      AND ST_DWithin(pt.lonlat, p.lonlat, (:radius_m)::double precision)
    ORDER BY pt.timestamp DESC NULLS LAST, pt.created_at DESC NULLS LAST, pt.id DESC
    LIMIT 1
  ) latest_pt ON true

  LEFT JOIN LATERAL (
    SELECT
      v.id AS visit_id,
      v.started_at,
      v.ended_at,
      round(v.duration / 60.0, 1) AS minutes,
      count(pt.id) AS point_count
    FROM visits v
    LEFT JOIN points pt ON pt.visit_id = v.id
    WHERE
         v.place_id = p.id
      OR EXISTS (
           SELECT 1
           FROM place_visits pv
           WHERE pv.visit_id = v.id
             AND pv.place_id = p.id
         )
    GROUP BY v.id, v.started_at, v.ended_at, v.duration
    ORDER BY v.ended_at DESC NULLS LAST, v.started_at DESC NULLS LAST, v.id DESC
    LIMIT 1
  ) latest_visit ON true

  WHERE
       (:include_suggested)::int = 1
    OR lower(regexp_replace(btrim(coalesce(p.name, '')), '[[:space:]]+', ' ', 'g')) <> 'suggested place'
)
SELECT
  place_id,
  place_name,
  city,
  country,
  latest_point_time_utc,
  latest_point_id,
  latest_point_meters_from_place,
  latest_visit_id,
  latest_visit_started_at,
  latest_visit_ended_at,
  latest_visit_minutes,
  latest_visit_point_count
FROM place_activity
WHERE latest_point_id IS NOT NULL
   OR latest_visit_id IS NOT NULL
ORDER BY
  COALESCE(latest_point_time_utc, latest_visit_ended_at, latest_visit_started_at) DESC NULLS LAST,
  place_id DESC
LIMIT :limit;
SQL
}

points_for_place_radius() {
  local raw_place="$1"
  resolve_place "$raw_place"
  show_resolved_place

  echo "== points within ${radius_m} meters, reverse chronological =="
  psql_do -v place_id="$RESOLVED_PLACE_ID" -v limit="$limit" -v radius_m="$radius_m" <<'SQL'
SELECT
  pt.id AS point_id,
  to_timestamp(pt.timestamp) AT TIME ZONE 'UTC' AS point_time_utc,
  pt.created_at,
  round(ST_Distance(pt.lonlat, p.lonlat)::numeric, 1) AS meters_from_place,
  pt.accuracy,
  pt.battery,
  pt.tracker_id,
  pt.visit_id
FROM places p
JOIN points pt
  ON pt.lonlat IS NOT NULL
 AND p.lonlat IS NOT NULL
 AND ST_DWithin(pt.lonlat, p.lonlat, (:radius_m)::double precision)
WHERE p.id = :place_id
ORDER BY pt.timestamp DESC NULLS LAST, pt.created_at DESC NULLS LAST, pt.id DESC
LIMIT :limit;
SQL
}

points_for_place_linked() {
  local raw_place="$1"
  resolve_place "$raw_place"
  show_resolved_place

  echo "== points linked through visits, reverse chronological =="
  psql_do -v place_id="$RESOLVED_PLACE_ID" -v limit="$limit" <<'SQL'
SELECT
  pt.id AS point_id,
  to_timestamp(pt.timestamp) AT TIME ZONE 'UTC' AS point_time_utc,
  pt.created_at,
  pt.latitude,
  pt.longitude,
  pt.accuracy,
  pt.battery,
  pt.tracker_id,
  pt.city,
  pt.country,
  pt.visit_id,
  v.started_at AS visit_started_at,
  v.ended_at AS visit_ended_at
FROM points pt
JOIN visits v ON v.id = pt.visit_id
WHERE
     v.place_id = :place_id
  OR EXISTS (
       SELECT 1
       FROM place_visits pv
       WHERE pv.visit_id = v.id
         AND pv.place_id = :place_id
     )
ORDER BY pt.timestamp DESC NULLS LAST, pt.created_at DESC NULLS LAST, pt.id DESC
LIMIT :limit;
SQL
}

diagnose_place() {
  local raw_place="$1"
  resolve_place "$raw_place"
  show_resolved_place

  echo "== counts =="
  psql_do -v place_id="$RESOLVED_PLACE_ID" -v radius_m="$radius_m" <<'SQL'
WITH p AS (
  SELECT *
  FROM places
  WHERE id = :place_id
)
SELECT
  (SELECT count(*)
   FROM points pt, p
   WHERE pt.lonlat IS NOT NULL
     AND p.lonlat IS NOT NULL
     AND ST_DWithin(pt.lonlat, p.lonlat, (:radius_m)::double precision)
  ) AS points_within_radius,

  (SELECT count(*)
   FROM visits v
   WHERE v.place_id = :place_id
  ) AS visits_directly_linked,

  (SELECT count(*)
   FROM place_visits pv
   WHERE pv.place_id = :place_id
  ) AS place_visits_linked,

  (SELECT count(*)
   FROM points pt
   JOIN visits v ON v.id = pt.visit_id
   WHERE v.place_id = :place_id
      OR EXISTS (
           SELECT 1
           FROM place_visits pv
           WHERE pv.visit_id = v.id
             AND pv.place_id = :place_id
         )
  ) AS points_linked_via_visits;
SQL

  echo
  echo "== nearest 10 points to this place =="
  psql_do -v place_id="$RESOLVED_PLACE_ID" <<'SQL'
SELECT
  pt.id AS point_id,
  to_timestamp(pt.timestamp) AT TIME ZONE 'UTC' AS point_time_utc,
  pt.created_at,
  pt.latitude,
  pt.longitude,
  round(ST_Distance(pt.lonlat, p.lonlat)::numeric, 1) AS meters_from_place,
  pt.visit_id
FROM places p
JOIN points pt
  ON pt.lonlat IS NOT NULL
 AND p.lonlat IS NOT NULL
WHERE p.id = :place_id
ORDER BY ST_Distance(pt.lonlat, p.lonlat), pt.timestamp DESC NULLS LAST
LIMIT 10;
SQL
}

cmd="${1:-latest}"
if [[ $# -gt 0 ]]; then
  shift
fi

parse_common_args "$@"

case "$cmd" in
  -h|--help|help)
    usage
    ;;
  latest|visits)
    sanity_check
    latest_visits
    ;;
  unique|latest-unique|places)
    sanity_check
    unique_places
    ;;
  points)
    sanity_check
    if [[ "${#args[@]}" -eq 0 ]]; then
      echo "ERROR: points requires a place id or name" >&2
      usage >&2
      exit 2
    fi
    points_for_place_radius "${args[*]}"
    ;;
  points-linked)
    sanity_check
    if [[ "${#args[@]}" -eq 0 ]]; then
      echo "ERROR: points-linked requires a place id or name" >&2
      usage >&2
      exit 2
    fi
    points_for_place_linked "${args[*]}"
    ;;
  diagnose)
    sanity_check
    if [[ "${#args[@]}" -eq 0 ]]; then
      echo "ERROR: diagnose requires a place id or name" >&2
      usage >&2
      exit 2
    fi
    diagnose_place "${args[*]}"
    ;;
  *)
    echo "ERROR: unknown command: $cmd" >&2
    usage >&2
    exit 2
    ;;
esac
