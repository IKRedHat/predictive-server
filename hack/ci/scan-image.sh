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
# Scans an image for known vulnerabilities with Trivy. Only vulnerabilities that have
# a fixed version are reported, so every finding is actionable. Exceptions live in
# .trivyignore.yaml and each one needs a reason and an expiry date.
#
# Usage: ./hack/ci/scan-image.sh <image> [report-directory]
#   TRIVY_EXIT_CODE  Exit code when findings remain (default 1). Set to 0 to only report.
#   TRIVY_SEVERITY   Severities to report (default CRITICAL,HIGH).

set -o nounset
set -o errexit
set -o pipefail

if [ "$#" -lt 1 ]; then
  echo "Usage: $0 <image> [report-directory]" >&2
  exit 1
fi

IMAGE="$1"
REPORTS="${2:-}"
ROOT_FOLDER="$(cd "$(dirname "${0}")/../.." && pwd)"
# Pinned by digest in hack/ci/tools/Dockerfile, which Dependabot keeps current.
TRIVY_IMAGE="$(awk '$1 == "FROM" && $NF == "trivy" {print $2}' "$ROOT_FOLDER/hack/ci/tools/Dockerfile")"
CACHE="${TRIVY_CACHE_DIR:-${HOME}/.cache/trivy}"
mkdir -p "$CACHE"

trivy() {
  docker run --rm \
    -v /var/run/docker.sock:/var/run/docker.sock \
    -v "$CACHE:/root/.cache" \
    -v "$ROOT_FOLDER:/repo:ro" \
    ${REPORTS:+-v "$REPORTS:/reports"} \
    "$TRIVY_IMAGE" "$@"
}

if [ -n "$REPORTS" ]; then
  mkdir -p "$REPORTS"
  REPORTS="$(cd "$REPORTS" && pwd)"
  trivy image --quiet --scanners vuln --ignore-unfixed \
    --severity "${TRIVY_SEVERITY:-CRITICAL,HIGH}" \
    --ignorefile /repo/.trivyignore.yaml \
    --format json --output /reports/trivy.json "$IMAGE"
fi

trivy image --scanners vuln --ignore-unfixed \
  --severity "${TRIVY_SEVERITY:-CRITICAL,HIGH}" \
  --ignorefile /repo/.trivyignore.yaml \
  --exit-code "${TRIVY_EXIT_CODE:-1}" \
  "$IMAGE"
