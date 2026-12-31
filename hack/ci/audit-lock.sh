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
# Checks that every lock file matches its pyproject.toml, then audits the pinned
# packages of the full runtime set against the Python advisory databases.
#
# Needs poetry with the poetry-plugin-export plugin, and pip-audit.
#
# Usage: ./hack/ci/audit-lock.sh [report-directory]
#   AUDIT_EXIT_CODE  Exit code when vulnerabilities are found (default 1). Set to 0 to only report.

set -o nounset
set -o errexit
set -o pipefail

ROOT_FOLDER="$(cd "$(dirname "${0}")/../.." && pwd)"
REPORTS="${1:-}"
FAILED=0

for directory in "$ROOT_FOLDER" "$ROOT_FOLDER"/runtimes/*; do
  echo "---> Checking the lock file in ${directory#"$ROOT_FOLDER"/}"
  if ! (cd "$directory" && poetry check --lock); then
    echo "::error::The lock file in ${directory#"$ROOT_FOLDER"/} does not match its pyproject.toml. Run 'poetry lock'."
    FAILED=1
  fi
done

if [ "$FAILED" -ne 0 ]; then
  exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Environment markers are removed because pip-audit skips lines whose markers do not
# match the interpreter it runs on, which would hide every package.
(cd "$ROOT_FOLDER" && poetry export --with all-runtimes --without-hashes --format requirements.txt) \
  | grep -v '^-e ' | sed 's/ ;.*//' > "$WORK/requirements.txt"

echo "---> Auditing $(wc -l < "$WORK/requirements.txt") pinned packages"
audit_args=(-r "$WORK/requirements.txt" --no-deps --disable-pip)
if [ -n "$REPORTS" ]; then
  mkdir -p "$REPORTS"
  pip-audit "${audit_args[@]}" --format json --output "$REPORTS/pip-audit.json" >/dev/null 2>&1 || true
fi

if pip-audit "${audit_args[@]}"; then
  exit 0
fi
exit "${AUDIT_EXIT_CODE:-1}"
