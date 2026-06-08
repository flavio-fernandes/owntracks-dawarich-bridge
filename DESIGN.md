# Design Specification

This document is the living design spec for `owntracks-dawarich-bridge`.
Update it whenever implementation decisions change.

## Status

V1 bridge implementation is present with focused unit coverage and a mock
Dawarich integration. Real Dawarich compose remains intentionally pending until
current upstream Dawarich deployment docs are inspected.

## Goals

- Receive OwnTracks HTTP JSON payloads.
- Forward normal OwnTracks `_type: "location"` payloads to Dawarich.
- Create a Dawarich Place when an OwnTracks location payload contains a
  non-empty `poi` string.
- Keep defaults secure for live location data.
- Keep operational behavior boring, explicit, and easy to audit.

## Non-Goals for v1

- No GUI.
- No database.
- No persistent queue.
- No Cloudflare-specific code.
- No TLS handling inside the Go app.
- No committed secrets or private location history.

## HTTP Interface

Default listener:

```text
127.0.0.1:3010
```

Default OwnTracks path:

```text
POST /owntracks
```

Health path:

```text
GET /healthz
```

`/healthz` is unauthenticated. `/owntracks` requires auth unless
`AUTH_DISABLED=true`.

## Configuration

Use environment variables only for v1.

| Variable | Default | Required | Notes |
| --- | --- | --- | --- |
| `LISTEN_ADDR` | `127.0.0.1:3010` | no | HTTP listen address |
| `OWNTRACKS_PATH` | `/owntracks` | no | OwnTracks POST path |
| `DAWARICH_URL` | none | yes | Base URL, no committed real value |
| `DAWARICH_API_KEY` | none | yes | Required Dawarich API key |
| `BRIDGE_TOKEN` | none | yes unless `AUTH_DISABLED=true` | Single bridge auth secret |
| `BASIC_AUTH_USERNAME` | `owntracks` | no | Must match Basic Auth username |
| `ALLOW_QUERY_TOKEN` | `false` | no | Compatibility only |
| `AUTH_DISABLED` | `false` | no | Local tests only |
| `DEDUPE_RADIUS_METERS` | `150` | no | Place dedupe radius |
| `MAX_BODY_BYTES` | `65536` | no | Request body limit |
| `HTTP_TIMEOUT_SECONDS` | `20` | no | Outbound Dawarich timeout |
| `LOG_LEVEL` | `info` | no | `debug` enables more diagnostics |
| `LOG_EXACT_LOCATION` | `false` | no | Exact lat/lon logging opt-in |

Production operators should generate `BRIDGE_TOKEN` with a cryptographically
secure random source and copy `DAWARICH_API_KEY` from Dawarich. See
[README.md](README.md#production-secrets) for operator-facing commands. Keep
generated secrets out of design examples and tests.

## Authentication Policy

Accepted auth methods:

1. `Authorization: Bearer <BRIDGE_TOKEN>`
2. `Authorization: Basic base64("<BASIC_AUTH_USERNAME>:<BRIDGE_TOKEN>")`
3. Optional query parameter `token=<BRIDGE_TOKEN>` only when
   `ALLOW_QUERY_TOKEN=true`

`BRIDGE_TOKEN` remains the single required secret for all auth modes.

Basic Auth password equals `BRIDGE_TOKEN`. Do not add
`BASIC_AUTH_PASSWORD` in v1.

The Basic Auth username must match `BASIC_AUTH_USERNAME`; do not ignore it.

Auth comparisons should compare SHA-256 digests with `crypto/subtle`, including
Bearer token, Basic Auth username, Basic Auth password, and query token. This
avoids an obvious timing path from length differences.

Auth failures:

```json
{
  "ok": false,
  "error": "unauthorized"
}
```

Use HTTP `401`. Include a generic Basic challenge where appropriate:

```text
WWW-Authenticate: Basic realm="owntracks-dawarich-bridge"
```

Do not reveal whether username, password, Bearer token, or query token was
wrong.

## Logging Policy

Never log:

- Raw request bodies.
- `Authorization` headers.
- Bridge tokens.
- Dawarich API keys.
- Query strings containing `token=`.

Do not log exact latitude/longitude by default. When
`LOG_EXACT_LOCATION=true`, exact coordinate logging should still be limited to
debug-level diagnostics.

## OwnTracks Payload

Parse at least:

```text
_type string
lat *float64
lon *float64
tst *int64
tid string
acc *float64
poi string
inregions []string
inrids []string
```

Forward the original JSON body for `_type: "location"` as much as possible.

Unknown `_type` payloads should be accepted and ignored with a sanitized JSON
response.

Empty body and malformed JSON should return HTTP `400`.

Oversized body should return HTTP `413`.

## Dawarich Points

For `_type: "location"`:

```text
POST ${DAWARICH_URL}/api/v1/owntracks/points?api_key=${DAWARICH_API_KEY}
```

Use strict outbound timeouts and request contexts.

If Dawarich returns an error, return a useful sanitized JSON error without
including secrets or raw payloads.

## Dawarich Places

If a location payload contains a non-empty `poi` string, dedupe before creating
a Place:

```text
GET ${DAWARICH_URL}/api/v1/places?api_key=${DAWARICH_API_KEY}
```

Normalize names by:

- Trimming whitespace.
- Collapsing internal whitespace.
- Case-folding.

If an existing place has the same normalized name and is within
`DEDUPE_RADIUS_METERS`, do not create a duplicate.

Default radius:

```text
150 meters
```

Create payload:

```json
{
  "place": {
    "name": "Example POI",
    "latitude": 42.000001,
    "longitude": -71.000001,
    "source": "manual",
    "note": "Created from OwnTracks POI; owntracks_tst=1710000000; tid=ff"
  }
}
```

Use source `manual`. Do not use custom source values such as
`owntracks_poi`.

If `poi` is present but `lat` or `lon` is missing, skip Place creation and
return a clear sanitized response. The implementation should decide whether the
point can still be forwarded based on Dawarich behavior and tests.

## Dawarich Place Fields Observed

The client should tolerate these fields:

```text
id
name
latitude
longitude
source
note
icon
color
visits_count
created_at
tags
```

The Places API response shape should be parsed defensively because Dawarich may
return either a plain array or a wrapped/paginated response in some versions.

## Responses

Return JSON responses for all normal and error cases. Successful responses
should be operationally useful while staying sanitized, for example:

```json
{
  "ok": true,
  "forwarded": true,
  "place_created": false,
  "duplicate": true
}
```

Do not include exact coordinates unless an explicit debug mode later requires
it, and even then avoid returning them to callers by default.

## Timeouts and Limits

Defaults:

```text
Server ReadHeaderTimeout: 5 seconds
Server ReadTimeout: 10 seconds
Server WriteTimeout: 20 seconds
Outbound HTTP timeout: 20 seconds
Max request body: 65536 bytes
```

## Expected Package Layout

```text
cmd/owntracks-dawarich-bridge/main.go
internal/bridge/
internal/dawarich/
internal/geo/
integration/
packaging/systemd/
scripts/
```

## Testing Requirements

Unit tests should cover:

- Health endpoint returns `200`.
- POST without auth returns `401`.
- Bad Bearer token returns `401`.
- Good Bearer token works.
- Basic Auth username and password are required and constant-time compared.
- Query token works only when `ALLOW_QUERY_TOKEN=true`.
- Oversized body returns `413`.
- Invalid JSON returns `400`.
- Empty body returns `400`.
- Non-location payload is accepted but not forwarded.
- Location without POI forwards to Dawarich points and does not create Place.
- Location with POI forwards to points and creates Place.
- Location with POI but missing lat/lon does not create Place.
- Duplicate same normalized name nearby does not create Place.
- Same name far away creates Place.
- Same name with different case/spaces dedupes.
- Dawarich `500` from points returns useful error.
- Dawarich `500` from places returns useful error.
- Haversine calculations use known distances.
- Place note contains OwnTracks metadata but not raw payload.
- Logs do not include exact lat/lon unless `LOG_EXACT_LOCATION=true`.

## Integration Requirements

Mock integration should provide a small Go mock Dawarich service with:

- `POST /api/v1/owntracks/points`
- `GET /api/v1/places`
- `POST /api/v1/places`

It should validate `api_key`, store places in memory, and support deterministic
smoke tests.

The mock Dawarich Docker build should use the repository root as its build
context and `integration/mock-dawarich/Dockerfile` as its Dockerfile. The mock
package depends on the root `go.mod`; using only `integration/mock-dawarich` as
the context will fail during `go build`.

Real Dawarich integration should use Dawarich's current self-hosting shape:
Dawarich web, Sidekiq, PostgreSQL/PostGIS, and Redis. It must remain
non-production and throwaway, with Docker volumes removed by the smoke script.
The test should bootstrap a disposable Dawarich user inside the Rails container
and use that user's generated API key instead of committing a static key.

## Open Decisions for Implementation Host

- Continue watching Dawarich `/api/v1/places` response shape and pagination
  behavior in the real integration.
- Confirm whether a missing-lat/lon OwnTracks location should still be
  forwarded to Dawarich points.
