# Development Handoff

This scaffold is ready for a development host with Go and Docker.

## What Exists

- Project module: `github.com/flavio-fernandes/owntracks-dawarich-bridge`
- Living design spec: [../DESIGN.md](../DESIGN.md)
- Security notes: [../SECURITY.md](../SECURITY.md)
- README with operational expectations: [../README.md](../README.md)
- Placeholder directory layout matching the intended production project.
- Scripts that fail clearly until implementation and local tools exist.
- CI workflow scaffold that runs real checks once implementation files exist.

## Local Tool Requirements

Install:

- Go stable.
- Docker with Compose v2.
- `jq`.
- `curl`.
- `bash`.
- `git`.
- GitHub CLI `gh`.

## Suggested Implementation Order

1. Implement `internal/geo` Haversine calculation and tests.
2. Implement OwnTracks payload parsing and normalization helpers.
3. Implement Dawarich client with context timeouts and defensive JSON parsing.
4. Implement bridge handler with auth, body limits, forwarding, dedupe, and
   sanitized responses.
5. Implement `cmd/owntracks-dawarich-bridge/main.go` with env config,
   timeouts, logging, and `-version`/`--version`.
6. Implement mock Dawarich service and mock compose file.
7. Implement systemd packaging and install/uninstall scripts.
8. Inspect current upstream Dawarich docs before writing real Dawarich compose.
9. Run unit tests and mock smoke test.
10. Update README and DESIGN with any changed decisions.

## Auth Policy to Preserve

Accepted:

- Bearer token using `BRIDGE_TOKEN`.
- Basic Auth username `BASIC_AUTH_USERNAME`, password `BRIDGE_TOKEN`.
- Query `token=` only when `ALLOW_QUERY_TOKEN=true`.

Rejected:

- Missing credentials.
- Wrong Basic Auth username.
- Wrong Basic Auth password.
- Wrong Bearer token.
- Query token when disabled.

All failures return the same sanitized `401` body.

## Known Local Scaffold Limitation

The scaffold was created on a host without `go` or `docker` in `PATH`, so tests
and integration smoke runs were not executed here.

Run this on the development host:

```bash
scripts/test.sh
scripts/smoke-mock-dawarich.sh
```

## GitHub CLI Auth

Authenticate once on the machine that will push:

```bash
gh auth login
```

Recommended choices:

- GitHub.com
- HTTPS or SSH according to your local preference
- Login with browser if available, otherwise paste one-time code

Verify:

```bash
gh auth status
```

Then create the private repo if it does not exist:

```bash
gh repo create owntracks-dawarich-bridge --private --source=. --remote=origin --push
```

If the repo already exists:

```bash
git remote add origin git@github.com:flavio-fernandes/owntracks-dawarich-bridge.git
git push -u origin main
```
