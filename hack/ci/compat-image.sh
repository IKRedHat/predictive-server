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
# Compatibility gate. Deployments that exist today were written for the MLServer that
# this project came from: the environment variables of their runtime templates use the
# MLSERVER_ prefix, and their model-settings.json files use mlserver_* import paths. The
# agreed promise is that an image started with those names keeps serving, during a
# deprecation window, with a warning.
#
# This starts the image with the environment of such a template and with such settings
# files, and checks that the model loads and answers an inference request. The first case
# uses the current names as a control, so a failure of the test itself is not mistaken
# for a compatibility failure.
#
# Usage: ./hack/ci/compat-image.sh <image>
#   COMPAT_MODE  enforce (default) fails when a legacy case fails. report prints the
#                result of every case and only fails when the control fails.

set -o nounset
set -o errexit
set -o pipefail

if [ "$#" -ne 1 ]; then
  echo "Usage: $0 <image>" >&2
  exit 1
fi

IMAGE="$1"
MODE="${COMPAT_MODE:-enforce}"
ROOT_FOLDER="$(cd "$(dirname "${0}")/../.." && pwd)"
EXAMPLES="$ROOT_FOLDER/docs/examples"
WORK="$(mktemp -d)"
NAME_PREFIX="kps-compat-$$"
READY_TIMEOUT="${READY_TIMEOUT:-120}"
RESULTS=()

cleanup() {
  docker ps -aq --filter "name=${NAME_PREFIX}" | xargs -r docker rm -f >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

# Per runtime: model file, model name, input name, shape, current import path, legacy path.
spec() {
  case "$1" in
    sklearn)  echo "mnist-svm.joblib mnist-svm predict 1,64 kserve_predictive_server_sklearn.SKLearnModel mlserver_sklearn.SKLearnModel" ;;
    xgboost)  echo "mushroom-xgboost.json mushroom-xgboost predict 1,126 kserve_predictive_server_xgboost.XGBoostModel mlserver_xgboost.XGBoostModel" ;;
    lightgbm) echo "iris-lightgbm.bst iris-lgb predict-prob 1,4 kserve_predictive_server_lightgbm.LightGBMModel mlserver_lightgbm.LightGBMModel" ;;
    onnx)     echo "linear-model.onnx linear-model input 1,4 kserve_predictive_server_onnx.OnnxModel mlserver_onnx.OnnxModel" ;;
  esac
}

# run_case <description> <runtime> <implementation in the file or "none"> <container port> [KEY=value ...]
run_case() {
  local description="$1" runtime="$2" implementation="$3" port="$4"
  shift 4
  local model_file model_name input shape
  read -r model_file model_name input shape _ _ <<<"$(spec "$runtime")"
  local name="${NAME_PREFIX}-${#RESULTS[@]}"
  local models="$WORK/${name}"
  mkdir -p "$models"
  cp "$EXAMPLES/$runtime/$model_file" "$models/"
  python3 - "$models/model-settings.json" "$model_name" "$model_file" "$implementation" <<'PY'
import json
import sys

path, name, uri, implementation = sys.argv[1:5]
settings = {"name": name, "parameters": {"uri": f"./{uri}"}}
if implementation != "none":
    settings["implementation"] = implementation
json.dump(settings, open(path, "w"))
PY
  chmod -R a+rX "$models"

  python3 - "$input" "$shape" >"$WORK/${name}.json" <<'PY'
import json
import sys

name, shape = sys.argv[1], [int(n) for n in sys.argv[2].split(",")]
size = 1
for n in shape:
    size *= n
print(json.dumps({"inputs": [{"name": name, "shape": shape, "datatype": "FP32", "data": [0.1] * size}]}))
PY

  local env_args=()
  local pair
  for pair in "$@"; do
    env_args+=(--env "$pair")
  done

  local outcome="failed"
  docker run -d --name "$name" \
    --read-only --user "$((RANDOM % 50000 + 10000)):0" --cap-drop ALL \
    --security-opt no-new-privileges --tmpfs /tmp \
    --tmpfs /opt/kserve_predictive_server:mode=1777 \
    -v "$models:/mnt/models:ro" \
    -p "127.0.0.1::${port}" \
    "${env_args[@]}" \
    "$IMAGE" >/dev/null

  local host_port waited=0
  host_port="$(docker port "$name" "${port}/tcp" | head -1 | sed 's/.*://')"
  while [ "$waited" -lt "$READY_TIMEOUT" ]; do
    if curl -fsS -o /dev/null "http://127.0.0.1:${host_port}/v2/health/ready" 2>/dev/null; then
      local status
      status="$(curl -sS -o "$WORK/${name}.out" -w '%{http_code}' -H 'content-type: application/json' \
        -d "@$WORK/${name}.json" "http://127.0.0.1:${host_port}/v2/models/${model_name}/infer" || true)"
      if [ "$status" = "200" ]; then
        outcome="ok"
      fi
      break
    fi
    if [ "$(docker inspect -f '{{.State.Running}}' "$name")" != "true" ]; then
      break
    fi
    sleep 2
    waited=$((waited + 2))
  done

  if [ "$outcome" = "ok" ]; then
    echo "ok       ${description}"
  else
    echo "FAILED   ${description}"
    docker logs "$name" 2>&1 | grep -iE "error|invalid|not found|no module" | tail -3 | cut -c1-200 | sed 's/^/           /' || true
  fi
  RESULTS+=("${outcome}")
  docker rm -f "$name" >/dev/null 2>&1 || true
}

read -r _ _ _ _ CURRENT_SKLEARN LEGACY_SKLEARN <<<"$(spec sklearn)"
TEMPLATE_ENV=(MLSERVER_HTTP_PORT=8080 MLSERVER_MODELS_DIR=/mnt/models
  MLSERVER_EMPTY_REGISTRY_READINESS=false CHECK_REPOSITORY_POPULATED=true)

echo "---> Control: the current names"
run_case "control, current names in the file" sklearn "$CURRENT_SKLEARN" 8080
CONTROL="${RESULTS[0]}"

echo "---> Legacy names, as in the runtime templates and customer files"
run_case "template environment, implementation from MLSERVER_MODEL_IMPLEMENTATION" \
  sklearn none 8080 "MLSERVER_MODEL_IMPLEMENTATION=${LEGACY_SKLEARN}" "${TEMPLATE_ENV[@]}"
run_case "legacy import path in model-settings.json" sklearn "$LEGACY_SKLEARN" 8080
for runtime in xgboost lightgbm onnx; do
  read -r _ _ _ _ _ legacy <<<"$(spec "$runtime")"
  run_case "legacy import path in model-settings.json (${runtime})" "$runtime" "$legacy" 8080
done
run_case "MLSERVER_HTTP_PORT moves the port" sklearn "$CURRENT_SKLEARN" 9090 MLSERVER_HTTP_PORT=9090

if [ "$CONTROL" != "ok" ]; then
  echo "::error::The control case failed, so the result says nothing about compatibility"
  exit 1
fi

LEGACY_FAILED=0
for result in "${RESULTS[@]:1}"; do
  [ "$result" = "ok" ] || LEGACY_FAILED=$((LEGACY_FAILED + 1))
done
if [ "$LEGACY_FAILED" -gt 0 ]; then
  if [ "$MODE" = "enforce" ]; then
    echo "::error::${LEGACY_FAILED} legacy case(s) do not work with this image"
    exit 1
  fi
  echo "::warning::${LEGACY_FAILED} legacy case(s) do not work with this image (report mode)"
fi
