// Copyright 2026 The KServe Authors.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

// Sends V2 REST inference requests to the example sklearn model at a steady number of
// concurrent users and reports the latency and the error rate. The run fails on any
// error. Latency and throughput are compared with the committed baseline afterwards by
// compare.py, because the limits depend on the runner.
import http from "k6/http";
import { check } from "k6";

const target = __ENV.TARGET || "http://localhost:8080";
const payload = open("/data/request.json");

export const options = {
  scenarios: {
    steady: {
      executor: "constant-vus",
      vus: Number(__ENV.VUS || 8),
      duration: __ENV.DURATION || "30s",
    },
  },
  thresholds: { http_req_failed: ["rate==0"] },
  summaryTrendStats: ["avg", "med", "p(90)", "p(95)", "max"],
};

export default function () {
  const response = http.post(`${target}/v2/models/mnist-svm/infer`, payload, {
    headers: { "Content-Type": "application/json" },
  });
  check(response, { "status is 200": (r) => r.status === 200 });
}
