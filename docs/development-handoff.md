# Development Handoff

The v1 bridge implementation is ready for a development host with Go and
Docker to verify.

## What Exists

- Project module: `github.com/flavio-fernandes/owntracks-dawarich-bridge`
- Living design spec: [../DESIGN.md](../DESIGN.md)
- Security notes: [../SECURITY.md](../SECURITY.md)
- README with operational expectations: [../README.md](../README.md)
- Production secret-generation guidance:
  [../README.md#production-secrets](../README.md#production-secrets)
- Package layout matching the intended production project.
- Scripts for build, test, local run, and mock integration.
- GitHub Actions CI that runs Go checks/builds and the mock Dawarich smoke test
  on pushes, pull requests, and manual dispatches.
- GitHub Actions Docker publishing that pushes
  `ghcr.io/flavio-fernandes/owntracks-dawarich-bridge:latest` after merges to
  `main`.

## Local Tool Requirements

Install:

- Go stable.
- Docker with Compose v2.
- `jq`.
- `curl`.
- `bash`.
- `git`.
- GitHub CLI `gh`.

## Suggested Verification Order

1. Run unit tests and static checks.
2. Run the mock Dawarich smoke test.
3. Run the real Dawarich smoke test.
4. Build the bridge binary.
5. Update README and DESIGN with any changed implementation decisions.

Use these commands on a normal development host:

```bash
scripts/test.sh
integration/scripts/smoke-mock-dawarich.sh
integration/scripts/smoke-real-dawarich.sh
scripts/build.sh
```

In some sandboxes, the default Go build cache under the current user's home
directory may be read-only. If Go fails with a build-cache error, keep the fix
boring and put the cache under `/tmp`:

```bash
GOCACHE=/tmp/go-build scripts/test.sh
GOCACHE=/tmp/go-build integration/scripts/smoke-mock-dawarich.sh
GOCACHE=/tmp/go-build integration/scripts/smoke-real-dawarich.sh
GOCACHE=/tmp/go-build scripts/build.sh
```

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

## Production Secret Notes

Keep the docs aligned around these rules:

- Generate `BRIDGE_TOKEN` with a secure random command such as
  `openssl rand -hex 32`.
- Obtain `DAWARICH_API_KEY` from Dawarich; do not invent or commit one.
- Keep `.env` and the systemd env file root-owned and readable only by root;
  prefer `0400` for steady state and use `0600` while editing if needed.
- Keep `ALLOW_QUERY_TOKEN=false` for production unless compatibility requires
  it.
- Never add real tokens, API keys, private domains, or live coordinates to this
  repository.

## Lessons Learned

Friendly notes for the next person, including future Codex:

- On Debian 13, installing the `golang` package provided Go 1.24.4 and
  `gofmt`, which satisfies this module's `go 1.22` requirement.
- Docker was installed, but Codex sandbox commands needed privileged Docker
  access to use `/var/run/docker.sock`.
- The first mock smoke run may be slow because Docker has to pull and unpack
  `golang:1.22-bookworm` and `debian:bookworm-slim`.
- The real Dawarich smoke run is slower than the mock path because it starts
  PostGIS, Redis, Dawarich web, Sidekiq, and the bridge. It uses
  `freikin/dawarich:latest`, matching Dawarich's current self-hosting compose
  guidance.
- The real smoke test must prove the bridge-created Place is visible through
  Dawarich's normal Places listing endpoint. Keep the final assertion shaped
  like an operator command:
  `curl -fsS "${DAWARICH_URL}/api/v1/places?api_key=${DAWARICH_API_KEY}" | jq '.'`.
- The first real Dawarich smoke run on a fresh Docker host can spend several
  minutes pulling and unpacking image layers before any containers appear in
  `docker ps`. That is normal; wait for service startup before debugging app
  health unless Docker exits with a clear pull/extract error.
- On ARM64 hosts, the real smoke script automatically uses
  `DAWARICH_POSTGIS_IMAGE=imresamu/postgis:17-3.5-alpine`; upstream Dawarich
  docs call out this alternate PostGIS image for ARM. Keep the env override so
  a developer can test a different image when needed.
- The mock Dawarich Docker build must use the repository root as its build
  context. Building from only `integration/mock-dawarich` loses the root
  `go.mod` and fails with `go.mod file not found`.
- The mock smoke script lives at
  `integration/scripts/smoke-mock-dawarich.sh`, not under top-level `scripts/`.
- If a smoke test fails after starting containers, the script's cleanup trap
  should run `docker compose down --remove-orphans`. If debugging manually,
  use the same compose file as the failing script:
  `integration/docker-compose.mock.yml` for the mock smoke test or
  `integration/docker-compose.dawarich.yml` for the real Dawarich smoke test.

Last verified during this implementation pass:

```bash
GOCACHE=/tmp/go-build scripts/test.sh
GOCACHE=/tmp/go-build integration/scripts/smoke-mock-dawarich.sh
GOCACHE=/tmp/go-build integration/scripts/smoke-real-dawarich.sh
GOCACHE=/tmp/go-build scripts/build.sh
```

## GitHub Actions CI

The workflow at [../.github/workflows/ci.yml](../.github/workflows/ci.yml)
runs on `push`, `pull_request`, and `workflow_dispatch`.

Jobs:

- `go`: checks formatting, runs `go vet`, runs unit tests through
  `scripts/test.sh`, builds the native binary through `scripts/build.sh`, and
  cross-builds Linux amd64, Linux arm64, and Darwin arm64 binaries.
- `integration`: matrix job that runs both
  `integration/scripts/smoke-mock-dawarich.sh` and
  `integration/scripts/smoke-real-dawarich.sh` with Docker Compose after the Go
  job passes.

The workflow at [../.github/workflows/docker.yml](../.github/workflows/docker.yml)
publishes a multi-architecture bridge image to GitHub Container Registry on
pushes to `main` and on manual dispatch.

Keep CI pointed at the local scripts where possible. That way a failing PR and
a failing developer-machine run speak the same language.

GitHub Actions warnings to avoid:

- Use action majors that run on GitHub's current JavaScript runtime. As of this
  pass, `actions/checkout@v6` and `actions/setup-go@v6` avoid the Node.js 20
  deprecation warning.
- Keep `actions/setup-go` caching disabled while the module has no `go.sum`.
  Enabling setup-go's cache without a dependency file causes a warning even
  when the workflow succeeds.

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
