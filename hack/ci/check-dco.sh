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
# Fails when a commit in a range has no Signed-off-by line that matches its author.
# Merge commits are ignored.
#
# Usage: ./hack/ci/check-dco.sh <base-sha> <head-sha>

set -o nounset
set -o errexit
set -o pipefail

if [ "$#" -ne 2 ]; then
  echo "Usage: $0 <base-sha> <head-sha>" >&2
  exit 1
fi

status=0
for commit in $(git rev-list --no-merges "$1..$2"); do
  author="$(git log -1 --format='%an <%ae>' "$commit")"
  if git log -1 --format='%(trailers:key=Signed-off-by,valueonly)' "$commit" | grep -Fqx "$author"; then
    continue
  fi
  echo "::error::Commit ${commit:0:12} ($(git log -1 --format=%s "$commit")) is not signed off by its author ${author}. Amend it with 'git commit -s --amend' or rebase with '--signoff'."
  status=1
done
exit "$status"
