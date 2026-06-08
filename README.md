# owntracks-dawarich-bridge

A small, secure, boring Go HTTP bridge for sending OwnTracks HTTP location
payloads to Dawarich.

The first implementation target is:

```text
OwnTracks phone -> Cloudflare/reverse proxy -> local Go bridge -> Dawarich
```

The bridge will receive OwnTracks HTTP payloads, forward normal `_type:
"location"` points to Dawarich, and create a Dawarich Place when an OwnTracks
location payload includes a non-empty `poi` field.

This repository now contains the v1 bridge implementation, focused unit tests,
and a mock Dawarich integration path. See [DESIGN.md](DESIGN.md) for the
current behavior contract and remaining open Dawarich-specific decisions.

## Security Posture

This project handles live location data. Treat every request body, token,
Dawarich API key, and coordinate as sensitive.

Default security goals:

- Listen on `127.0.0.1:3010` by default.
- Expect TLS to be handled by Cloudflare or a local reverse proxy, not by the
  Go binary.
- Require authentication on `/owntracks` unless `AUTH_DISABLED=true`.
- Keep `/healthz` unauthenticated.
- Do not log raw request bodies.
- Do not log exact latitude/longitude unless `LOG_EXACT_LOCATION=true`.
- Do not log `Authorization` headers, tokens, or query strings containing
  `token=`.
- Keep query-token authentication disabled by default.
- Keep secrets out of git.

## Endpoints

- `GET /healthz`: health check, unauthenticated.
- `POST /owntracks`: OwnTracks HTTP ingest endpoint, authenticated by default.

Defaults:

```text
LISTEN_ADDR=127.0.0.1:3010
OWNTRACKS_PATH=/owntracks
MAX_BODY_BYTES=65536
HTTP_TIMEOUT_SECONDS=20
DEDUPE_RADIUS_METERS=150
```

## Authentication

The v1 bridge accepts these auth methods:

1. `Authorization: Bearer <BRIDGE_TOKEN>`
2. `Authorization: Basic base64("<BASIC_AUTH_USERNAME>:<BRIDGE_TOKEN>")`
3. `?token=<BRIDGE_TOKEN>` only when `ALLOW_QUERY_TOKEN=true`

`BRIDGE_TOKEN` is the single required bridge secret. Basic Auth password is the
same value as `BRIDGE_TOKEN`. The Basic Auth username defaults to `owntracks`
and must match `BASIC_AUTH_USERNAME`.

Recommended OwnTracks iOS setup uses Basic Auth because OwnTracks HTTP mode
commonly supports username/password cleanly.

Example public endpoint placeholder:

```text
https://timeline.example.com/owntracks-poi
```

OwnTracks identification:

```text
Username: owntracks
Password: value of BRIDGE_TOKEN
```

Bearer curl example:

```bash
curl -fsS \
  -X POST "http://127.0.0.1:3010/owntracks" \
  -H "Authorization: Bearer ${BRIDGE_TOKEN}" \
  -H "Content-Type: application/json" \
  --data-binary @examples/sample-owntracks-location.json
```

Basic Auth curl example:

```bash
curl -fsS \
  -X POST "http://127.0.0.1:3010/owntracks" \
  -u "owntracks:${BRIDGE_TOKEN}" \
  -H "Content-Type: application/json" \
  --data-binary @examples/sample-owntracks-location.json
```

Query-token compatibility example, disabled by default:

```bash
curl -fsS \
  -X POST "http://127.0.0.1:3010/owntracks?token=${BRIDGE_TOKEN}" \
  -H "Content-Type: application/json" \
  --data-binary @examples/sample-owntracks-location.json
```

Prefer Bearer or Basic Auth. Query tokens may appear in proxy logs, browser
history, shell history, and monitoring tools.

## Dawarich Behavior

Normal OwnTracks location payloads are forwarded unchanged as much as possible:

```text
POST ${DAWARICH_URL}/api/v1/owntracks/points?api_key=${DAWARICH_API_KEY}
```

When the payload contains a non-empty `poi` string, the bridge dedupes and then
creates a Dawarich Place:

```text
GET  ${DAWARICH_URL}/api/v1/places?api_key=${DAWARICH_API_KEY}
POST ${DAWARICH_URL}/api/v1/places?api_key=${DAWARICH_API_KEY}
```

Dawarich Place source must be `manual`. OwnTracks origin metadata belongs in
the Place note, for example:

```text
Created from OwnTracks POI; owntracks_tst=1710000000; tid=ff
```

## Quick Start on the Development Host

Install Go and Docker on the host that will do implementation work. Then:

```bash
git clone git@github.com:flavio-fernandes/owntracks-dawarich-bridge.git
cd owntracks-dawarich-bridge
cp .env.example .env
scripts/test.sh
```

Run the mock integration:

```bash
integration/scripts/smoke-mock-dawarich.sh
```

Run the real Dawarich integration with throwaway Docker volumes:

```bash
integration/scripts/smoke-real-dawarich.sh
```

The real integration starts Dawarich with PostgreSQL/PostGIS, Redis, Sidekiq,
and the bridge. It creates a throwaway Dawarich user inside the Rails container,
uses that user's generated API key, sends the sample POI through the bridge
twice, and verifies Place creation plus dedupe. The final assertion lists
Dawarich Places with the same command shape you can use while debugging:

```bash
curl -fsS \
  "${DAWARICH_URL}/api/v1/places?api_key=${DAWARICH_API_KEY}" |
  jq '.'
```

On ARM64 hosts, the script automatically uses the alternate PostGIS image
recommended by Dawarich. You can also set it explicitly:

```bash
DAWARICH_POSTGIS_IMAGE=imresamu/postgis:17-3.5-alpine \
  integration/scripts/smoke-real-dawarich.sh
```

## Build

```bash
scripts/build.sh
```

Expected binary:

```text
dist/owntracks-dawarich-bridge
```

Codex/sandbox note: if Go cannot create its default build cache under
`/home/ff/.cache/go-build`, rerun checks with `GOCACHE=/tmp/go-build`.

## Run Locally

```bash
export DAWARICH_URL="https://timeline.example.com"
export DAWARICH_API_KEY="replace-me"
export BRIDGE_TOKEN="replace-me-with-strong-random-token"
export BASIC_AUTH_USERNAME="owntracks"

scripts/run-local.sh
```

## Reverse Proxy Notes

The reverse proxy must pass the `Authorization` header through to the local
bridge unless the proxy itself handles auth.

Avoid logging Authorization headers or full query strings. If query-token auth
is enabled for compatibility, query strings may contain secrets.

Generic Caddy example:

```caddyfile
timeline.example.com {
  handle /owntracks-poi {
    uri replace /owntracks-poi /owntracks
    reverse_proxy 127.0.0.1:3010
  }
}
```

Generic nginx example:

```nginx
location = /owntracks-poi {
    proxy_pass http://127.0.0.1:3010/owntracks;
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header Authorization $http_authorization;
}
```

## Systemd

Binary path:

```text
/usr/local/bin/owntracks-dawarich-bridge
```

Env file:

```text
/etc/owntracks-dawarich-bridge/owntracks-dawarich-bridge.env
```

Install flow after implementation:

```bash
sudo scripts/install-linux-systemd.sh
sudo install -m 0600 packaging/systemd/owntracks-dawarich-bridge.env.example \
  /etc/owntracks-dawarich-bridge/owntracks-dawarich-bridge.env
sudoedit /etc/owntracks-dawarich-bridge/owntracks-dawarich-bridge.env
sudo systemctl enable --now owntracks-dawarich-bridge.service
```

The install script should not start the service if required env vars are
missing.

## Operational Verification

Health:

```bash
curl -fsS http://127.0.0.1:3010/healthz
```

Send a fake POI:

```bash
curl -fsS \
  -X POST "http://127.0.0.1:3010/owntracks" \
  -u "owntracks:${BRIDGE_TOKEN}" \
  -H "Content-Type: application/json" \
  --data-binary @examples/sample-owntracks-location.json
```

Check Dawarich Places API:

```bash
curl -fsS "${DAWARICH_URL}/api/v1/places?api_key=${DAWARICH_API_KEY}" | jq .
```

## Troubleshooting

- `401 unauthorized`: check `BRIDGE_TOKEN`, `BASIC_AUTH_USERNAME`, Bearer
  header, or Basic Auth configuration.
- `400 invalid JSON`: verify OwnTracks is sending JSON and the proxy is not
  rewriting the body.
- `413 request body too large`: raise `MAX_BODY_BYTES` only if needed.
- Dawarich `500`: inspect Dawarich logs and bridge sanitized error response.
- Duplicate Place not created: this is expected when the normalized name is
  already within `DEDUPE_RADIUS_METERS`.
- Place created but not visible in UI yet: refresh the Dawarich UI and verify
  via the Places API.

## Security Checklist Before Exposing

- Cloudflare/TLS configured.
- Reverse proxy exposes only the intended path.
- Reverse proxy passes `Authorization` when bridge auth is used.
- Reverse proxy avoids logging Authorization headers and secret query strings.
- Bridge bound to localhost.
- Strong random `BRIDGE_TOKEN`.
- Dawarich API key stored only on the VM.
- Logs do not expose exact coordinates.
- Repository contains no secrets.

## Public Repo Readiness Checklist

- No `.env`.
- No real tokens.
- No real API keys.
- No real home/work coordinates.
- No screenshots with private information.
- No private domain required to understand examples.

## Roadmap

- Support OwnTracks waypoint to Dawarich Area.
- Report last visit per Place.
- Chronological Places/Visits export.
- Optional tag support.
- Optional Prometheus metrics.
