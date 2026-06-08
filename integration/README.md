# Integration Testing

This directory contains mock and real Dawarich integration environments for the
bridge.

Run these tests from the repository root. They are intentionally non-production
and use throwaway local credentials.

## Mock Dawarich

The mock integration runs:

- `mock-dawarich`
- `owntracks-dawarich-bridge`

Required mock endpoints:

- `POST /api/v1/owntracks/points`
- `GET /api/v1/places`
- `POST /api/v1/places`

The mock should validate `api_key`, store places in memory, and make duplicate
checks deterministic.

Run:

```bash
integration/scripts/smoke-mock-dawarich.sh
```

## Real Dawarich

The real Dawarich smoke test starts Dawarich web, Sidekiq, PostgreSQL/PostGIS,
Redis, and the bridge. It creates a disposable Dawarich user inside the Rails
container and uses that user's generated API key for the test.

Run:

```bash
integration/scripts/smoke-real-dawarich.sh
```

You do not need to provide a real `DAWARICH_API_KEY` for this test. The script
generates one inside the throwaway Dawarich container and removes the Docker
volumes on exit.

On ARM64 hosts, the script automatically uses the alternate PostGIS image
recommended by Dawarich. To test another image:

```bash
DAWARICH_POSTGIS_IMAGE=imresamu/postgis:17-3.5-alpine \
  integration/scripts/smoke-real-dawarich.sh
```

Do not reuse integration credentials in production. For production token
generation and env-file handling, see
[../README.md](../README.md#production-secrets).
