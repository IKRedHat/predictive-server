# Continuous integration

Every pull request runs `.github/workflows/tests.yml`. The workflow publishes
nothing and uses no secrets.

## Required status

`Required checks` is the only status that a branch ruleset needs to require. It
depends on every other job and fails if one of them failed, was cancelled or
was skipped. The one allowed skip is `dependency-review`, which only runs on
pull requests.

| Job | What it checks |
|-----|----------------|
| `generate` | Generated code is up to date |
| `lint` | black, flake8 and mypy, with the runtime and test dependencies installed |
| `pre-commit` | The hooks in `.pre-commit-config.yaml`, including actionlint and zizmor |
| `workflow-guard` | Jobs that can publish carry a `github.repository` condition |
| `dependency-review` | New dependencies with high severity advisories |
| `packages` | The core and runtime packages build, and each runtime installs and imports in a clean environment, on x64 and arm64 |
| `test-*` | The test suites through tox, on Python 3.11 and 3.12 |

## Run the checks locally

```bash
pre-commit install --install-hooks
pre-commit run --all-files
make install-dev
make lint
./hack/build-wheels.sh ./dist && ./hack/ci/check-wheels.sh ./dist
```

## Workflow rules

- Set `permissions` explicitly and grant write access per job.
- Give every job a `timeout-minutes`.
- Pin every action to a full commit SHA and write the release in a trailing
  comment. Dependabot keeps the pins current.
- Use `pull_request`, never `pull_request_target`, for jobs that run code from
  a pull request.
- Put `if: github.repository == 'kserve/predictive-server'` on any job that
  publishes, signs or requests an OIDC token. `hack/ci/check-workflow-guard.py`
  enforces this.
