# Security Policy

This project handles live location data. Treat the bridge, its logs, and its
configuration as sensitive.

## Reporting

This is a private early-stage project. For now, report security issues directly
to the repository owner. Replace this placeholder with a public reporting
process before making the repository public.

## Sensitive Data

Sensitive data includes:

- Dawarich API keys.
- `BRIDGE_TOKEN`.
- Basic Auth credentials.
- Authorization headers.
- Query strings containing `token=`.
- Raw OwnTracks payloads.
- Exact latitude/longitude.
- Location history and Place names.
- Private infrastructure hostnames or domains.

## Token Rotation

To rotate `BRIDGE_TOKEN`:

1. Generate a new strong random token on the Dawarich VM.
2. Update the bridge env file.
3. Update OwnTracks Basic Auth password.
4. Restart the bridge service.
5. Verify `/owntracks` accepts the new token.
6. Remove the old token from any notes, password managers, or proxy config.

## Dawarich API Key Rotation

To rotate `DAWARICH_API_KEY`:

1. Create or obtain a new Dawarich API key.
2. Update the bridge env file on the VM.
3. Restart the bridge service.
4. Send a fake POI test.
5. Revoke the old API key.

## Log Scrubbing

Before sharing logs:

- Remove Authorization headers.
- Remove query strings with `token=`.
- Remove Dawarich API keys.
- Remove exact coordinates.
- Remove raw OwnTracks payloads.
- Remove private hostnames, domains, and IPs if they are not needed.

## Threat Model Notes

Primary risks:

- Exposure of live or historical location data.
- Leakage of bridge token or Dawarich API key.
- Reverse proxy accidentally exposing more than the intended endpoint.
- Query-token compatibility leaking secrets into logs.
- Overly verbose logs containing exact coordinates.

Default mitigations:

- Bind to localhost.
- Require auth for `/owntracks`.
- Keep `/healthz` unauthenticated but non-sensitive.
- Keep query-token auth disabled by default.
- Do not log raw bodies, auth headers, tokens, or exact coordinates by default.
- Keep TLS termination outside the binary with a reverse proxy or Cloudflare.
