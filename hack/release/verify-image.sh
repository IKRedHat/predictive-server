#!/usr/bin/env bash
# Copyright Seldon Technologies Ltd.
# Copyright 2026 The KServe Authors.
#
# Modified from MLServer by The KServe Authors in 2026.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
#
# Verifies a published image: the keyless cosign signature, the build provenance and
# the SBOM attestation. Anyone can run it, with cosign and the GitHub CLI installed.
# The image must be given by digest, because a tag can move.
#
# The signature must come from one workflow file in one repository at one git ref.
# The identity is matched exactly, never with a pattern.
#
# Usage: ./hack/release/verify-image.sh <image>@sha256:<digest>
#   VERIFY_REPOSITORY  Repository that built the image (default kserve/predictive-server)
#   VERIFY_WORKFLOW    Workflow file name (default publish-edge.yml)
#   VERIFY_REF         Git ref of the run (default refs/heads/main). Release images use
#                      refs/tags/vX.Y.Z with release.yml.

set -o nounset
set -o errexit
set -o pipefail

if [ "$#" -ne 1 ]; then
  echo "Usage: $0 <image>@sha256:<digest>" >&2
  exit 2
fi

REFERENCE="$1"
if [[ ! "$REFERENCE" =~ @sha256:[0-9a-f]{64}$ ]]; then
  echo "The image must be referenced by digest (name@sha256:...), not by tag: $REFERENCE" >&2
  exit 2
fi

REPOSITORY="${VERIFY_REPOSITORY:-kserve/predictive-server}"
WORKFLOW="${VERIFY_WORKFLOW:-publish-edge.yml}"
REF="${VERIFY_REF:-refs/heads/main}"
IDENTITY="https://github.com/${REPOSITORY}/.github/workflows/${WORKFLOW}@${REF}"

echo "---> Verifying the signature of ${REFERENCE}"
cosign verify "$REFERENCE" \
  --certificate-identity "$IDENTITY" \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com >/dev/null

echo "---> Verifying the build provenance"
gh attestation verify "oci://${REFERENCE}" \
  --repo "$REPOSITORY" \
  --signer-workflow "${REPOSITORY}/.github/workflows/${WORKFLOW}" >/dev/null

echo "---> Verifying the SBOM attestation"
gh attestation verify "oci://${REFERENCE}" \
  --repo "$REPOSITORY" \
  --signer-workflow "${REPOSITORY}/.github/workflows/${WORKFLOW}" \
  --predicate-type https://spdx.dev/Document/v2.3 >/dev/null

echo "Verified ${REFERENCE}"
