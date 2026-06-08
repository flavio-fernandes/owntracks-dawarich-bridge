# Integration Testing

This directory will hold mock and real Dawarich integration environments.

## Mock Dawarich

The mock integration should run:

- `mock-dawarich`
- `owntracks-dawarich-bridge`

Required mock endpoints:

- `POST /api/v1/owntracks/points`
- `GET /api/v1/places`
- `POST /api/v1/places`

The mock should validate `api_key`, store places in memory, and make duplicate
checks deterministic.

Run after implementation:

```bash
scripts/smoke-mock-dawarich.sh
```

## Real Dawarich

The real Dawarich compose file must be based on current upstream Dawarich docs.
Do not guess blindly. Keep the environment non-production and use throwaway
local credentials only.

Run after implementation and after providing a test `DAWARICH_API_KEY`:

```bash
scripts/smoke-real-dawarich.sh
```
