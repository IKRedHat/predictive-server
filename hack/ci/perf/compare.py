#!/usr/bin/env python3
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
"""Compare a k6 summary with the committed baseline.

The run fails when the 95th percentile latency is more than FACTOR times the baseline,
or the throughput is below the baseline divided by FACTOR. The factor is generous on
purpose: shared runners vary, and the goal is to catch a regression of a different
order, such as a request path that became twice as slow, and to leave a trend in the
reports.

Usage: compare.py <summary.json> <baseline.json> [--update]
  --update  Write the summary values as the new baseline instead of comparing.
  PERF_FACTOR  Allowed ratio (default 2.0)
"""

import json
import os
import sys
from pathlib import Path


def measure(summary: dict) -> dict:
    duration = summary["metrics"]["http_req_duration"]
    return {
        "p95_ms": round(duration["p(95)"], 2),
        "median_ms": round(duration["med"], 2),
        "requests_per_second": round(summary["metrics"]["http_reqs"]["rate"], 1),
    }


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    summary = json.loads(Path(sys.argv[1]).read_text())
    baseline_path = Path(sys.argv[2])
    current = measure(summary)
    print(f"Measured: {current}")
    if "--update" in sys.argv:
        baseline_path.write_text(json.dumps(current, indent=2) + "\n")
        print(f"Wrote {baseline_path}")
        return 0

    baseline = json.loads(baseline_path.read_text())
    factor = float(os.environ.get("PERF_FACTOR", "2.0"))
    print(f"Baseline: {baseline} (allowed factor {factor})")
    problems = []
    if current["p95_ms"] > baseline["p95_ms"] * factor:
        problems.append(
            f"p95 latency {current['p95_ms']} ms is above "
            f"{baseline['p95_ms']} ms x {factor}"
        )
    floor = baseline["requests_per_second"] / factor
    if current["requests_per_second"] < floor:
        problems.append(
            f"throughput {current['requests_per_second']}/s is below {floor:.1f}/s"
        )
    for problem in problems:
        print(f"::error::{problem}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
