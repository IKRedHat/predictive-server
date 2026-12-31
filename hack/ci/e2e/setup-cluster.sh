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
# Creates a kind cluster and installs cert-manager and KServe in standard (raw
# deployment) mode with the published helm charts, then loads the image into the nodes.
#
# Usage: ./hack/ci/e2e/setup-cluster.sh <image>
#   KSERVE_VERSION        KServe release to install (default v0.21.0)
#   CERT_MANAGER_VERSION  cert-manager release (default v1.17.2)
#   CLUSTER_NAME          kind cluster name (default kps-e2e)

set -o nounset
set -o errexit
set -o pipefail

if [ "$#" -ne 1 ]; then
  echo "Usage: $0 <image>" >&2
  exit 1
fi

IMAGE="$1"
KSERVE_VERSION="${KSERVE_VERSION:-v0.21.0}"
CERT_MANAGER_VERSION="${CERT_MANAGER_VERSION:-v1.17.2}"
CLUSTER_NAME="${CLUSTER_NAME:-kps-e2e}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

kind create cluster --name "$CLUSTER_NAME" --wait 180s
kubectl config use-context "kind-${CLUSTER_NAME}"

helm repo add jetstack https://charts.jetstack.io >/dev/null
helm upgrade --install cert-manager jetstack/cert-manager \
  --namespace cert-manager --create-namespace \
  --version "$CERT_MANAGER_VERSION" --set crds.enabled=true --wait --timeout 5m

for chart in kserve-crd kserve-resources; do
  curl -fsSL -o "$WORK/${chart}.tgz" \
    "https://github.com/kserve/kserve/releases/download/${KSERVE_VERSION}/helm-chart-${chart}-${KSERVE_VERSION}.tgz"
done
helm upgrade --install kserve-crd "$WORK/kserve-crd.tgz" \
  --namespace kserve --create-namespace --wait --timeout 5m
helm upgrade --install kserve "$WORK/kserve-resources.tgz" \
  --namespace kserve \
  --set kserve.controller.deploymentMode=Standard \
  --set kserve.controller.gateway.disableIngressCreation=true \
  --wait --timeout 8m

# The runtime in serving-runtime.yaml refers to this name and never pulls it.
docker tag "$IMAGE" kps:e2e
kind load docker-image kps:e2e --name "$CLUSTER_NAME"
