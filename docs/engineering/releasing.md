# Releasing

This is the procedure for maintainers. The promises that the project makes are in
[RELEASES.md](../../RELEASES.md).

## How the pieces fit

| Piece | File | What it does |
| --- | --- | --- |
| Version check | `hack/release/verify-version.py` | The version is the same in every file, the runtimes accept it, and a given tag matches |
| Version change | `hack/release/set-version.py` | Writes the version everywhere and moves the runtime requirement to the new minor line |
| Release workflow | `.github/workflows/release.yml` | Starts on a pushed tag, verifies, builds, scans, signs, attests, drafts the release |
| Verifier | `hack/release/verify-image.sh` | Checks the signature and the attestations of an image by digest |
| Notes | `hack/release/write-notes.sh` and `.github/release.yml` | The image table, the verification steps and the grouped list of changes |

The release workflow publishes nothing unless the repository variable `PUBLISH_RELEASE`
is `true`, and PyPI needs a second variable, `PUBLISH_PYPI`. Without them a pushed tag is
still checked, which is how a release can be rehearsed.

## Cut a release

1. Make the version change in a pull request.

   ```bash
   ./hack/release/set-version.py 0.2.0
   ```

   Run `poetry lock` in each folder under `runtimes/`, because their lock files record
   the version of the core package, and commit the result. The `prepare-release`
   workflow does all of this and shows the diff.
   `./hack/release/verify-version.py` must pass.

2. Merge the pull request after `Required checks` is green.

3. Tag the merge commit and push the tag. The tag is the release.

   ```bash
   git switch main && git pull
   git tag -s v0.2.0 -m "v0.2.0"
   git push origin v0.2.0
   ```

4. Watch the `Release` workflow. The `release` environment asks for an approval before
   the images are built. The workflow stops, and publishes nothing, when the tag does
   not match the version, when the commit is not on `main`, when the contract tests
   fail, when a fixable critical vulnerability is found in an image, when the smoke test
   fails, or when the signature cannot be verified with the exact workflow identity.

5. Read the draft release that the workflow created. Check the notes and the digests,
   run the verification from the notes on the digest, then publish the draft.

6. The `pypi` environment asks for a last approval. PyPI is last because an upload
   cannot be taken back.

## Rehearse a release

A rehearsal runs the same workflow in a fork, with the repository guard changed in a
test branch and the variables set in the fork. It builds, signs and verifies real images
in the fork's own registry and creates a draft release there. Nothing reaches the
project's registry or PyPI.

A rehearsal is only worth something if it also fails when it should. Before the first
release, run these on the fork and check that nothing was published each time:

- a tag that does not match the version in the files,
- a tag on a commit that is not on the branch the workflow checks,
- the variables `RELEASE_SCAN_EXIT_CODE` and `RELEASE_COMPAT_MODE` unset, so that the
  vulnerability gate and the compatibility gate are enforced,
- a re-run of a finished release, which builds the image again and must be refused when it
  tries to move the version tag.

The two variables above exist only to rehearse with an image that still has findings. They
must not be set in the upstream repository.

## After publication

The release workflow checks its own result. A clean runner on each architecture resolves
the version tag and requires the digest that was verified, pulls the image by that tag and
runs the smoke test, and verifies the signature and attestations again. After a PyPI
upload, a clean environment installs all five packages at the new version and imports
them.

## Roll back

Never delete a published version. Digests and versions are referenced by deployments and
by provenance records. Move the floating things and add a fixed version.

| What | Action |
| --- | --- |
| `edge` tags | Point them back at the last good digest: `docker buildx imagetools create --tag ghcr.io/kserve/predictive-server:edge ghcr.io/kserve/predictive-server@sha256:<good digest>` |
| A version that is broken | Do not move its tag. Publish a fixed patch release and say in the release notes of the broken one which version replaces it |
| PyPI | Yank the bad version in the PyPI project, which keeps existing pins working and stops new resolutions, then release the fix |
| The GitHub release | Edit the notes at the top to name the replacement, and mark the release as a pre-release if it must not be the latest |
| A leaked secret or a compromised release | Follow [SECURITY.md](../../SECURITY.md) first, then the steps above |

After a rollback, write down what happened and what check would have caught it, and add
that check.

## What other projects can rely on

Projects that rebuild these packages from source depend on a few things, and a change to
them needs notice in the release notes:

- the tag format `vX.Y.Z` and that a tag is never moved,
- the package names and that all five packages share one version,
- the folder layout `runtimes/<name>/` with one `pyproject.toml` each,
- the supported Python versions, 3.11 and 3.12,
- that every pinned dependency has a binary wheel for x86_64 and aarch64 (checked every
  night by `hack/ci/check-resolvability.py`),
- the public surface recorded in `tests/contract/surface.json`.
