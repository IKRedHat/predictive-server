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
# Starts an image once per runtime under restrictive container settings, waits for
# readiness, runs one V2 REST inference against the example model of that runtime,
# checks that the documented metrics are exposed and that SIGTERM ends the container
# cleanly.
#
# Restrictions applied: a random non-root user id, a read-only root file system,
# all capabilities dropped and no new privileges. Only /tmp and the data directory
# of the server are writable, both as tmpfs.
#
# Usage: ./hack/ci/smoke-image.sh <image> [runtime ...]
#   image    A tag, or a reference by digest (repo@sha256:...).
#   runtime  sklearn, xgboost, lightgbm or onnx. Defaults to all four.
#   DOCKER_RUN_ARGS  Extra arguments for docker run, for example "--gpus all".

set -o nounset
set -o errexit
set -o pipefail

if [ "$#" -lt 1 ]; then
  echo "Usage: $0 <image> [runtime ...]" >&2
  exit 1
fi

IMAGE="$1"
shift
RUNTIMES=("$@")
if [ "${#RUNTIMES[@]}" -eq 0 ]; then
  RUNTIMES=(sklearn xgboost lightgbm onnx)
fi

ROOT_FOLDER="$(cd "$(dirname "${0}")/../.." && pwd)"
EXAMPLES="$ROOT_FOLDER/docs/examples"
WORK="$(mktemp -d)"
NAME_PREFIX="kps-smoke-$$"
READY_TIMEOUT="${READY_TIMEOUT:-180}"
FAILED=0
read -r -a EXTRA_RUN_ARGS <<<"${DOCKER_RUN_ARGS:-}"

cleanup() {
  docker ps -aq --filter "name=${NAME_PREFIX}" | xargs -r docker rm -f >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

# Per runtime: the example model file, model name, input name, datatype and shape.
spec() {
  case "$1" in
    sklearn)  echo "mnist-svm.joblib mnist-svm predict FP32 1,64" ;;
    xgboost)  echo "mushroom-xgboost.json mushroom-xgboost predict FP32 1,126" ;;
    lightgbm) echo "iris-lightgbm.bst iris-lgb predict-prob FP32 1,4" ;;
    onnx)     echo "linear-model.onnx linear-model input FP32 1,4" ;;
    *)        echo "Unknown runtime: $1" >&2; return 1 ;;
  esac
}

smoke() {
  local runtime="$1"
  local model_file model_name input dtype shape
  read -r model_file model_name input dtype shape <<<"$(spec "$runtime")"
  local name="${NAME_PREFIX}-${runtime}"
  local models="$WORK/${runtime}"
  mkdir -p "$models"
  cp "$EXAMPLES/$runtime/model-settings.json" "$EXAMPLES/$runtime/$model_file" "$models/"
  chmod -R a+rX "$models"

  python3 - "$input" "$dtype" "$shape" >"$WORK/${runtime}.json" <<'PY'
import json
import sys

name, dtype, shape = sys.argv[1], sys.argv[2], [int(n) for n in sys.argv[3].split(",")]
size = 1
for n in shape:
    size *= n
print(json.dumps({"inputs": [{"name": name, "shape": shape, "datatype": dtype, "data": [0.1] * size}]}))
PY

  echo "---> ${runtime}: starting ${IMAGE}"
  docker run -d --name "$name" \
    --read-only \
    --user "$((RANDOM % 50000 + 10000)):0" \
    --cap-drop ALL \
    --security-opt no-new-privileges \
    --tmpfs /tmp \
    --tmpfs /opt/kserve_predictive_server:mode=1777 \
    -v "$models:/mnt/models:ro" \
    -p 127.0.0.1::8080 \
    -p 127.0.0.1::8082 \
    ${EXTRA_RUN_ARGS[@]+"${EXTRA_RUN_ARGS[@]}"} \
    "$IMAGE" >/dev/null

  local port
  port="$(docker port "$name" 8080/tcp | head -1 | sed 's/.*://')"

  local waited=0
  until curl -fsS -o /dev/null "http://127.0.0.1:${port}/v2/health/ready" 2>/dev/null; do
    if [ "$(docker inspect -f '{{.State.Running}}' "$name")" != "true" ]; then
      echo "::error::${runtime}: the container exited before it became ready"
      docker logs --tail 40 "$name" 2>&1 || true
      return 1
    fi
    if [ "$waited" -ge "$READY_TIMEOUT" ]; then
      echo "::error::${runtime}: not ready after ${READY_TIMEOUT} seconds"
      docker logs --tail 40 "$name" 2>&1 || true
      return 1
    fi
    sleep 2
    waited=$((waited + 2))
  done
  echo "     ready after about ${waited} seconds"

  local response status
  response="$WORK/${runtime}.out"
  status="$(curl -sS -o "$response" -w '%{http_code}' \
    -H 'content-type: application/json' \
    -d "@$WORK/${runtime}.json" \
    "http://127.0.0.1:${port}/v2/models/${model_name}/infer")"
  if [ "$status" != "200" ] || ! python3 -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1])).get("outputs") else 1)' "$response"; then
    echo "::error::${runtime}: inference returned HTTP ${status}"
    cat "$response"
    echo
    return 1
  fi
  echo "     inference ok"

  local metrics_port metric
  metrics_port="$(docker port "$name" 8082/tcp | head -1 | sed 's/.*://')"
  curl -fsS -o "$WORK/${runtime}.metrics" "http://127.0.0.1:${metrics_port}/metrics"
  for metric in rest_server_requests_total rest_server_request_duration_seconds model_infer_request_success_total; do
    if ! grep -q "^${metric}" "$WORK/${runtime}.metrics"; then
      echo "::error::${runtime}: the metric ${metric} is missing from the metrics endpoint"
      return 1
    fi
  done
  echo "     metrics ok"

  docker stop --time 30 "$name" >/dev/null
  local code
  code="$(docker inspect -f '{{.State.ExitCode}}' "$name")"
  if [ "$code" != "0" ]; then
    echo "::error::${runtime}: exit code ${code} after SIGTERM"
    docker logs --tail 40 "$name" 2>&1 || true
    return 1
  fi
  echo "     clean shutdown"
  docker rm "$name" >/dev/null
}

for runtime in "${RUNTIMES[@]}"; do
  if ! smoke "$runtime"; then
    FAILED=1
  fi
done

exit "$FAILED"
