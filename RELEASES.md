# Releases

This page is the promise that the project makes about its releases. The steps that a
maintainer follows are in [docs/engineering/releasing.md](docs/engineering/releasing.md).

## What a release is

A release is a git tag `vX.Y.Z` on a commit of `main`. One release produces:

- the Python packages `kserve-predictive-server`, `kserve-predictive-server-sklearn`,
  `kserve-predictive-server-xgboost`, `kserve-predictive-server-lightgbm` and
  `kserve-predictive-server-onnx`, all at the same version,
- the container images `ghcr.io/kserve/predictive-server:X.Y.Z` (linux/amd64 and
  linux/arm64) and `ghcr.io/kserve/predictive-server:X.Y.Z-cuda12` (linux/amd64),
- a GitHub release with the notes, the wheels, the SBOMs and a checksum file.

The version is the same in every package and in the tag. A tag that disagrees with the
files is rejected before anything is built.

## Versioning

The project follows [semantic versioning](https://semver.org). Before 1.0, a minor
release (0.Y.0) can change behavior and a patch release (0.Y.Z) only fixes defects. A
runtime package accepts the core packages of its own minor line, for example 0.2.x.

Pre-releases carry a suffix (`a`, `b` or `rc`, for example 0.2.0rc1). They are published
as exact versions only and are never selected by `pip install` without `--pre`.

## What does not change inside a minor line

The public surface is recorded in `tests/contract/surface.json`: the settings and their
environment variables, the REST routes, the ports and the metrics path, the environment
and command of the images, and the console entry points. The file is checked on every
pull request and on every release, so a change to it is always a visible, reviewed
change.

## Image tags

| Tag | Meaning | Moves |
| --- | --- | --- |
| `X.Y.Z`, `X.Y.Z-cuda12` | One release | Never. Use the digest in deployments |
| `edge`, `edge-cuda12` | The latest build of `main` | With every merge, once publishing is switched on |

There is no `latest` tag. Every image is signed without a long-lived key and carries a
provenance and an SBOM attestation, see the release notes for how to verify it.

## Support

Only the most recent minor line receives fixes until 1.0. A defect or vulnerability that
affects an older line is fixed in the newest one. Report vulnerabilities as described in
[SECURITY.md](SECURITY.md).

## Cadence

There is no fixed calendar yet. Patch releases are made when a fix is ready, and minor
releases when a set of changes is complete.
