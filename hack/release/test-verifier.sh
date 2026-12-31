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
# Checks that the verifier refuses what it must refuse. A verifier that only ever sees
# good input proves nothing, so this runs it against an image that was never signed, a
# repository and a git ref that did not build the image, and a tag instead of a digest.
#
# Usage: ./hack/release/test-verifier.sh <signed-image>@sha256:... <unsigned-image>@sha256:...
#   The same VERIFY_* variables as verify-image.sh describe the signed image.

set -o nounset
set -o errexit
set -o pipefail

if [ "$#" -ne 2 ]; then
  echo "Usage: $0 <signed-image>@sha256:... <unsigned-image>@sha256:..." >&2
  exit 2
fi

SIGNED="$1"
UNSIGNED="$2"
HERE="$(cd "$(dirname "${0}")" && pwd)"
STATUS=0

expect_pass() {
  local description="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    echo "ok     ${description}"
  else
    echo "::error::The verifier rejected a valid image: ${description}"
    STATUS=1
  fi
}

expect_failure() {
  local description="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    echo "::error::The verifier accepted something it must refuse: ${description}"
    STATUS=1
  else
    echo "ok     refused ${description}"
  fi
}

expect_pass "the signed image" "$HERE/verify-image.sh" "$SIGNED"
expect_failure "an image that was never signed" "$HERE/verify-image.sh" "$UNSIGNED"
expect_failure "a different repository" env VERIFY_REPOSITORY=kserve/not-this-repository "$HERE/verify-image.sh" "$SIGNED"
expect_failure "a different workflow file" env VERIFY_WORKFLOW=other.yml "$HERE/verify-image.sh" "$SIGNED"
expect_failure "a different git ref" env VERIFY_REF=refs/heads/attacker "$HERE/verify-image.sh" "$SIGNED"
expect_failure "a tag instead of a digest" "$HERE/verify-image.sh" "${SIGNED%@*}:edge"

exit "$STATUS"
