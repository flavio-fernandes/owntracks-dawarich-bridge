# Security Policy

This project handles live location data. Treat the bridge, its logs, and its
configuration as sensitive.

## Reporting

This is a private early-stage project. Report security issues directly to the
repository owner through a trusted private channel. Do not include live
coordinates, raw OwnTracks payloads, bridge tokens, or Dawarich API keys in the
initial report.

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

1. Generate a new strong random token on the production host:

   ```bash
   openssl rand -hex 32
   ```

2. Update the bridge env file.
3. Update OwnTracks Basic Auth password.
4. Restart the bridge service.
5. Verify `/owntracks` accepts the new token.
6. Remove the old token from any notes, password managers, or proxy config.

## Dawarich API Key Rotation

To rotate `DAWARICH_API_KEY`:

1. Create or obtain a new Dawarich API key.
2. Update the bridge env file on the production host.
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

## Secret Handling

Recommended production env file:

```text
/etc/owntracks-dawarich-bridge/owntracks-dawarich-bridge.env
```

Recommended permissions:

```bash
sudo chown root:root /etc/owntracks-dawarich-bridge/owntracks-dawarich-bridge.env
sudo chmod 0400 /etc/owntracks-dawarich-bridge/owntracks-dawarich-bridge.env
```

Do not paste `BRIDGE_TOKEN` or `DAWARICH_API_KEY` into shell commands that will
be stored in history. Use `sudoedit`, a password manager, or a local env file
with restrictive permissions. Use `0600` while editing or rotating secrets if
that fits your editor workflow, then return to `0400` for steady state.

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
