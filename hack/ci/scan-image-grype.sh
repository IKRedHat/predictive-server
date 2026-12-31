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
# Second opinion on an image: scans it with Grype, which uses different advisory data
# than Trivy. Only vulnerabilities that have a fix are reported.
#
# Usage: ./hack/ci/scan-image-grype.sh <image>
#   GRYPE_FAIL_ON  Severity that fails the scan (default critical). Use none to only report.

set -o nounset
set -o errexit
set -o pipefail

if [ "$#" -ne 1 ]; then
  echo "Usage: $0 <image>" >&2
  exit 1
fi

IMAGE="$1"
ROOT_FOLDER="$(cd "$(dirname "${0}")/../.." && pwd)"
# Pinned by digest in hack/ci/tools/Dockerfile, which Dependabot keeps current.
GRYPE_IMAGE="$(awk '$1 == "FROM" && $NF == "grype" {print $2}' "$ROOT_FOLDER/hack/ci/tools/Dockerfile")"
CACHE="${GRYPE_CACHE_DIR:-${HOME}/.cache/grype}"
mkdir -p "$CACHE"

fail_args=()
if [ "${GRYPE_FAIL_ON:-critical}" != "none" ]; then
  fail_args=(--fail-on "${GRYPE_FAIL_ON:-critical}")
fi

docker run --rm \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v "$CACHE:/.cache/grype" \
  "$GRYPE_IMAGE" "docker:${IMAGE}" --only-fixed "${fail_args[@]}"
