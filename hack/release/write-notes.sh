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
# Writes the part of the release notes that does not come from the pull requests: where
# the images are, their digests, and how to verify them. The list of changes is added by
# GitHub from the merged pull requests, grouped by label (see .github/release.yml).
#
# Usage: ./hack/release/write-notes.sh <version> <image> <cpu-digest> <cuda-digest> <cuda-suffix>
#   Example: write-notes.sh 0.1.0 ghcr.io/kserve/predictive-server sha256:... sha256:... -cuda12

set -o nounset
set -o errexit
set -o pipefail

if [ "$#" -ne 5 ]; then
  echo "Usage: $0 <version> <image> <cpu-digest> <cuda-digest> <cuda-suffix>" >&2
  exit 2
fi

VERSION="$1"
IMAGE="$2"
CPU_DIGEST="$3"
CUDA_DIGEST="$4"
CUDA_SUFFIX="$5"
REPOSITORY="${IMAGE#ghcr.io/}"

cat <<NOTES
## Images

| Image | Platforms | Digest |
| --- | --- | --- |
| \`${IMAGE}:${VERSION}\` | linux/amd64, linux/arm64 | \`${CPU_DIGEST}\` |
| \`${IMAGE}:${VERSION}${CUDA_SUFFIX}\` | linux/amd64 | \`${CUDA_DIGEST}\` |

Pin the digest in deployments, because a tag can be moved.

## Verify before you run

Every image is signed without a long-lived key and carries a build provenance
attestation and an SBOM attestation. With [cosign](https://docs.sigstore.dev/cosign/)
and the GitHub CLI installed:

\`\`\`bash
git clone --branch v${VERSION} https://github.com/${REPOSITORY}
cd predictive-server
VERIFY_WORKFLOW=release.yml VERIFY_REF=refs/tags/v${VERSION} \\
  ./hack/release/verify-image.sh ${IMAGE}@${CPU_DIGEST}
\`\`\`

## Python packages

\`kserve-predictive-server\` and the four runtime packages \`kserve-predictive-server-sklearn\`,
\`-xgboost\`, \`-lightgbm\` and \`-onnx\` are attached to this release and published to PyPI
at version ${VERSION}.

NOTES
