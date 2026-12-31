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
# Deploys the image through KServe and sends inference requests through the cluster.
# It expects a cluster with KServe installed in standard (raw deployment) mode, and the
# image loaded into the nodes under the name used by serving-runtime.yaml (kps:e2e).
# The example models are served from a pod as tar archives, and the storage initializer
# of KServe downloads them, the same path that real deployments take.
#
# Usage: ./hack/ci/e2e/run.sh [runtime ...]
#   Defaults to sklearn, xgboost, lightgbm and onnx.
#   NAMESPACE  Namespace to use (default kps-e2e). It is deleted at the end unless KEEP=1.

set -o nounset
set -o errexit
set -o pipefail

HERE="$(cd "$(dirname "${0}")" && pwd)"
ROOT_FOLDER="$(cd "$HERE/../../.." && pwd)"
EXAMPLES="$ROOT_FOLDER/docs/examples"
NAMESPACE="${NAMESPACE:-kps-e2e}"
RUNTIMES=("$@")
if [ "${#RUNTIMES[@]}" -eq 0 ]; then
  RUNTIMES=(sklearn xgboost lightgbm onnx)
fi
WORK="$(mktemp -d)"
FAILED=0
FORWARDS=()

cleanup() {
  for pid in "${FORWARDS[@]:-}"; do
    [ -n "$pid" ] && kill "$pid" 2>/dev/null || true
  done
  if [ "${KEEP:-0}" != "1" ]; then
    kubectl delete namespace "$NAMESPACE" --wait=false >/dev/null 2>&1 || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

# Per runtime: model file, model name, model format name and version, input name, shape.
spec() {
  case "$1" in
    sklearn)  echo "mnist-svm.joblib mnist-svm sklearn 1 predict 1,64" ;;
    xgboost)  echo "mushroom-xgboost.json mushroom-xgboost xgboost 2 predict 1,126" ;;
    lightgbm) echo "iris-lightgbm.bst iris-lgb lightgbm 4 predict-prob 1,4" ;;
    onnx)     echo "linear-model.onnx linear-model onnx 1 input 1,4" ;;
    *)        echo "Unknown runtime: $1" >&2; return 1 ;;
  esac
}

kubectl create namespace "$NAMESPACE" >/dev/null 2>&1 || true
kubectl config set-context --current --namespace "$NAMESPACE" >/dev/null

echo "---> Publishing the example models"
for runtime in "${RUNTIMES[@]}"; do
  read -r model_file _ _ _ _ _ <<<"$(spec "$runtime")"
  tar -czf "$WORK/${runtime}.tar.gz" -C "$EXAMPLES/$runtime" model-settings.json "$model_file"
done
kubectl create configmap example-models --from-file="$WORK" >/dev/null
kubectl apply -f "$HERE/model-server.yaml" >/dev/null
kubectl rollout status deployment/model-server --timeout=180s
kubectl apply -f "$HERE/serving-runtime.yaml" >/dev/null

infer() {
  local runtime="$1" model_name="$2" input="$3" shape="$4" port="$5"
  local request status
  request="$WORK/${runtime}-request.json"
  python3 - "$input" "$shape" >"$request" <<'PY'
import json
import sys

name, shape = sys.argv[1], [int(n) for n in sys.argv[2].split(",")]
size = 1
for n in shape:
    size *= n
print(json.dumps({"inputs": [{"name": name, "shape": shape, "datatype": "FP32", "data": [0.1] * size}]}))
PY
  status="$(curl -sS -o "$WORK/${runtime}-response.json" -w '%{http_code}' \
    -H 'content-type: application/json' -d "@${request}" \
    "http://127.0.0.1:${port}/v2/models/${model_name}/infer")"
  [ "$status" = "200" ] && python3 -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1])).get("outputs") else 1)' "$WORK/${runtime}-response.json"
}

check_runtime() {
  local runtime="$1" port="$2"
  local model_file model_name format version input shape
  read -r model_file model_name format version input shape <<<"$(spec "$runtime")"
  local isvc="kps-${runtime}"

  echo "---> ${runtime}: deploying InferenceService ${isvc}"
  kubectl apply -f - >/dev/null <<YAML
apiVersion: serving.kserve.io/v1beta1
kind: InferenceService
metadata:
  name: ${isvc}
  annotations:
    serving.kserve.io/deploymentMode: Standard
spec:
  predictor:
    model:
      modelFormat:
        name: ${format}
        version: "${version}"
      runtime: kps-e2e
      protocolVersion: v2
      storageUri: http://model-server.${NAMESPACE}.svc.cluster.local/${runtime}.tar.gz
YAML
  if ! kubectl wait --for=condition=Ready "inferenceservice/${isvc}" --timeout=300s >/dev/null; then
    echo "::error::${runtime}: the InferenceService did not become ready"
    kubectl get inferenceservice "$isvc" -o yaml | tail -30
    kubectl get pods -l "serving.kserve.io/inferenceservice=${isvc}"
    kubectl logs -l "serving.kserve.io/inferenceservice=${isvc}" --all-containers --tail=40 || true
    return 1
  fi
  echo "     ready"

  kubectl port-forward "service/${isvc}-predictor" "${port}:80" >/dev/null 2>&1 &
  FORWARDS+=("$!")
  local waited=0
  until curl -fsS -o /dev/null "http://127.0.0.1:${port}/v2/health/ready" 2>/dev/null; do
    [ "$waited" -ge 30 ] && { echo "::error::${runtime}: the service does not answer through the cluster"; return 1; }
    sleep 1
    waited=$((waited + 1))
  done
  if ! infer "$runtime" "$model_name" "$input" "$shape" "$port"; then
    echo "::error::${runtime}: inference through the cluster failed"
    cat "$WORK/${runtime}-response.json" 2>/dev/null || true
    echo
    return 1
  fi
  echo "     inference through the cluster ok"
}

port=18080
for runtime in "${RUNTIMES[@]}"; do
  if ! check_runtime "$runtime" "$port"; then
    FAILED=1
  fi
  port=$((port + 1))
done

exit "$FAILED"
