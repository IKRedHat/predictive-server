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
# Installs each runtime package into a clean virtual environment from the wheels
# in the given directory, then imports it. This proves that the runtime packages
# resolve the core package without a registry and that their metadata is usable.
# The core package and the runtimes are taken only from the wheel directory.
# Third-party dependencies come from the configured package index.
#
# Usage: ./hack/ci/check-wheels.sh <wheel-directory>

set -o nounset
set -o errexit
set -o pipefail

if [ "$#" -ne 1 ]; then
  echo "Usage: $0 <wheel-directory>" >&2
  exit 1
fi

WHEELS="$(cd "$1" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

for wheel in "$WHEELS"/kserve_predictive_server_*-*.whl; do
  name="$(basename "$wheel" | cut -d- -f1)"
  echo "---> Installing ${name} into a clean environment"
  python -m venv "$WORK/$name"
  "$WORK/$name/bin/python" -m pip install --quiet --upgrade pip
  spec="${name//_/-}"
  # The onnx runtime ships its inference engine as an extra, by design.
  if [ "$name" = "kserve_predictive_server_onnx" ]; then
    spec="${spec}[cpu]"
  fi
  "$WORK/$name/bin/python" -m pip install --quiet --find-links "$WHEELS" "$spec"
  # Run from a neutral directory so the source tree is not imported by accident.
  (cd "$WORK" && "$WORK/$name/bin/python" -c "import ${name}; print('imported ${name}')")
  "$WORK/$name/bin/python" -m pip check
done

echo "---> Installing the core package alone"
python -m venv "$WORK/core"
"$WORK/core/bin/python" -m pip install --quiet --upgrade pip
"$WORK/core/bin/python" -m pip install --quiet "$(ls "$WHEELS"/kserve_predictive_server-*.whl)"
(cd "$WORK" && "$WORK/core/bin/python" -c "import kserve_predictive_server; print('imported kserve_predictive_server')")
