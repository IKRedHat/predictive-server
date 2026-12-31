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
# Measures the REST inference latency and throughput of an image under a steady load of
# concurrent users, with k6 (pinned by digest in hack/ci/tools/Dockerfile). The image
# and k6 run in containers on one network, so the numbers do not depend on how the host
# exposes ports. The result is compared with hack/ci/perf/baseline.json.
#
# Usage: ./hack/ci/perf-image.sh <image> [report-folder]
#   VUS, DURATION   Load shape (default 8 users for 30s)
#   PERF_UPDATE=1   Write the measured values as the new baseline instead of comparing

set -o nounset
set -o errexit
set -o pipefail

if [ "$#" -lt 1 ]; then
  echo "Usage: $0 <image> [report-folder]" >&2
  exit 1
fi

IMAGE="$1"
REPORTS="${2:-reports/perf}"
ROOT_FOLDER="$(cd "$(dirname "${0}")/../.." && pwd)"
K6_IMAGE="$(awk '$1 == "FROM" && $NF == "k6" {print $2}' "$ROOT_FOLDER/hack/ci/tools/Dockerfile")"
WORK="$(mktemp -d)"
NETWORK="kps-perf-$$"
SERVER="kps-perf-server-$$"
mkdir -p "$REPORTS"
REPORTS="$(cd "$REPORTS" && pwd)"

cleanup() {
  docker rm -f "$SERVER" >/dev/null 2>&1 || true
  docker network rm "$NETWORK" >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

mkdir -p "$WORK/models" "$WORK/data"
cp "$ROOT_FOLDER/docs/examples/sklearn/model-settings.json" \
  "$ROOT_FOLDER/docs/examples/sklearn/mnist-svm.joblib" "$WORK/models/"
python3 - >"$WORK/data/request.json" <<'PY'
import json

print(json.dumps({"inputs": [{"name": "predict", "shape": [1, 64], "datatype": "FP32", "data": [0.1] * 64}]}))
PY
chmod -R a+rX "$WORK"

docker network create "$NETWORK" >/dev/null
docker run -d --name "$SERVER" --network "$NETWORK" \
  --tmpfs /tmp --tmpfs /opt/kserve_predictive_server:mode=1777 \
  -v "$WORK/models:/mnt/models:ro" "$IMAGE" >/dev/null

waited=0
until docker exec "$SERVER" python3 -c 'import urllib.request; urllib.request.urlopen("http://localhost:8080/v2/models/mnist-svm/ready")' >/dev/null 2>&1; do
  if [ "$waited" -ge 120 ]; then
    echo "::error::The model was not ready after 120 seconds"
    docker logs --tail 30 "$SERVER" 2>&1 || true
    exit 1
  fi
  sleep 2
  waited=$((waited + 2))
done

cp "$ROOT_FOLDER/hack/ci/perf/rest.js" "$WORK/data/rest.js"
chmod a+r "$WORK/data/rest.js"
chmod a+rwx "$REPORTS"

echo "---> Warming up"
docker run --rm --network "$NETWORK" -v "$WORK/data:/data:ro" \
  -e TARGET="http://${SERVER}:8080" -e VUS=2 -e DURATION=5s \
  "$K6_IMAGE" run --quiet /data/rest.js >/dev/null

echo "---> Measuring"
docker run --rm --network "$NETWORK" -v "$WORK/data:/data:ro" -v "$REPORTS:/reports" \
  -e TARGET="http://${SERVER}:8080" -e VUS="${VUS:-8}" -e DURATION="${DURATION:-30s}" \
  "$K6_IMAGE" run --summary-export /reports/summary.json /data/rest.js

update=()
if [ "${PERF_UPDATE:-0}" = "1" ]; then
  update=(--update)
fi
python3 "$ROOT_FOLDER/hack/ci/perf/compare.py" "$REPORTS/summary.json" \
  "$ROOT_FOLDER/hack/ci/perf/baseline.json" "${update[@]}"
