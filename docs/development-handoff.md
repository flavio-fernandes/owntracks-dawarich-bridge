# Development Handoff

The v1 bridge implementation is ready for a development host with Go and
Docker to verify.

## What Exists

- Project module: `github.com/flavio-fernandes/owntracks-dawarich-bridge`
- Living design spec: [../DESIGN.md](../DESIGN.md)
- Security notes: [../SECURITY.md](../SECURITY.md)
- README with operational expectations: [../README.md](../README.md)
- Package layout matching the intended production project.
- Scripts for build, test, local run, and mock integration.
- GitHub Actions CI that runs Go checks/builds and the mock Dawarich smoke test
  on pushes, pull requests, and manual dispatches.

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
3. Build the bridge binary.
4. Inspect current upstream Dawarich docs before writing real Dawarich compose.
5. Update README and DESIGN with any changed implementation decisions.

Use these commands on a normal development host:

```bash
scripts/test.sh
integration/scripts/smoke-mock-dawarich.sh
scripts/build.sh
```

In the Codex sandbox, `/home/ff/.cache/go-build` may be read-only. If Go fails
with a build-cache error, keep the fix boring and put the cache under `/tmp`:

```bash
GOCACHE=/tmp/go-build scripts/test.sh
GOCACHE=/tmp/go-build integration/scripts/smoke-mock-dawarich.sh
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

## Lessons Learned

Friendly notes for the next person, including future Codex:

- On Debian 13, installing the `golang` package provided Go 1.24.4 and
  `gofmt`, which satisfies this module's `go 1.22` requirement.
- Docker was installed, but Codex sandbox commands needed privileged Docker
  access to use `/var/run/docker.sock`.
- The first mock smoke run may be slow because Docker has to pull and unpack
  `golang:1.22-bookworm` and `debian:bookworm-slim`.
- The mock Dawarich Docker build must use the repository root as its build
  context. Building from only `integration/mock-dawarich` loses the root
  `go.mod` and fails with `go.mod file not found`.
- The mock smoke script lives at
  `integration/scripts/smoke-mock-dawarich.sh`, not under top-level `scripts/`.
- If a smoke test fails after starting containers, the script's cleanup trap
  should run `docker compose down --remove-orphans`. If debugging manually,
  use the same compose file: `docker compose -f integration/docker-compose.mock.yml`.

Last verified during this implementation pass:

```bash
GOCACHE=/tmp/go-build scripts/test.sh
GOCACHE=/tmp/go-build integration/scripts/smoke-mock-dawarich.sh
GOCACHE=/tmp/go-build scripts/build.sh
```

## GitHub Actions CI

The workflow at [../.github/workflows/ci.yml](../.github/workflows/ci.yml)
runs on `push`, `pull_request`, and `workflow_dispatch`.

Jobs:

- `go`: checks formatting, runs `go vet`, runs unit tests through
  `scripts/test.sh`, builds the native binary through `scripts/build.sh`, and
  cross-builds Linux amd64, Linux arm64, and Darwin arm64 binaries.
- `mock-integration`: runs `integration/scripts/smoke-mock-dawarich.sh` with
  Docker Compose after the Go job passes.

Keep CI pointed at the local scripts where possible. That way a failing PR and
a failing developer-machine run speak the same language.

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
