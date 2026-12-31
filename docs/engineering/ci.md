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
| `images` | The CPU images (x64 and arm64) and the CUDA image build, the CPU images pass the container smoke test, and every image is scanned (report only for now) and gets SBOMs. Nothing is pushed |
| `e2e` | The image is deployed through KServe on a kind cluster, and each runtime answers an inference request through the cluster |
| `test-*` | The test suites through tox, on Python 3.11 and 3.12 |

## Pull request hygiene

`.github/workflows/pr-hygiene.yml` reports one more status, `PR hygiene`, that a
ruleset can require next to `Required checks`. It checks that:

- every commit is signed off by its author (DCO, `hack/ci/check-dco.sh`),
- the title follows `type(scope): description` and is at most 75 characters,
- the description has no HTML comment lines left over from the template,
- the `OWNERS` files are valid.

Dependabot pull requests are exempt from the DCO, title and description checks.

## Chatops

Comment commands work on issues and pull requests:

| Command | Effect |
|---------|--------|
| `/lgtm`, `/approve`, `/hold` | Review state. `/lgtm` and `/approve` need an entry in `OWNERS` |
| `/assign`, `/unassign`, `/cc`, `/uncc` | Assignees and reviewers |
| `/area`, `/kind`, `/priority`, `/remove` | Labels from `.github/labels.yaml` |
| `/retitle`, `/close`, `/reopen`, `/lock`, `/milestone` | Issue and pull request state |
| `/rerun-failed`, `/rerun-all`, `/rerun-workflow <name>` | Rerun failed or cancelled workflow runs. Owners, members and collaborators only |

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

## Releases

Releases are described in [releasing.md](releasing.md). The pull request checks include
`e2e`, which deploys the image through KServe on a kind cluster, and the `packages` job
also checks that the version is the same in every file.
