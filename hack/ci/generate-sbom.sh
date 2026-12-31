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
# Writes SPDX and CycloneDX software bills of materials for an image with Syft.
#
# Usage: ./hack/ci/generate-sbom.sh <image> <output-directory>

set -o nounset
set -o errexit
set -o pipefail

if [ "$#" -ne 2 ]; then
  echo "Usage: $0 <image> <output-directory>" >&2
  exit 1
fi

IMAGE="$1"
mkdir -p "$2"
OUTPUT="$(cd "$2" && pwd)"
ROOT_FOLDER="$(cd "$(dirname "${0}")/../.." && pwd)"
# Pinned by digest in hack/ci/tools/Dockerfile, which Dependabot keeps current.
SYFT_IMAGE="$(awk '$1 == "FROM" && $NF == "syft" {print $2}' "$ROOT_FOLDER/hack/ci/tools/Dockerfile")"

docker run --rm \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v "$OUTPUT:/out" \
  "$SYFT_IMAGE" "$IMAGE" \
  -o spdx-json=/out/sbom.spdx.json \
  -o cyclonedx-json=/out/sbom.cdx.json

echo "Wrote ${OUTPUT}/sbom.spdx.json and ${OUTPUT}/sbom.cdx.json"
