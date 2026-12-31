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
"""Fail when a workflow job can publish outside the upstream repository.

Copies of the workflows end up in forks and mirrors. A job that can write to a
registry, request an OIDC token or create a release must therefore carry a
condition on the repository name, so that a copy does nothing.

Usage: check-workflow-guard.py [workflow-directory]
"""

import re
import sys
from pathlib import Path

import yaml  # type: ignore[import-untyped]

REPOSITORY = "kserve/predictive-server"
GUARD = re.compile(
    r"github\.repository\s*==\s*['\"]" + re.escape(REPOSITORY) + r"['\"]"
)
PRIVILEGED_PERMISSIONS = {"id-token", "packages", "attestations"}
PUBLISH_PATTERNS = [
    re.compile(p)
    for p in (
        r"pypa/gh-action-pypi-publish",
        r"docker/login-action",
        r"sigstore/cosign-installer",
        r"actions/attest",
        r"\btwine\s+upload\b",
        r"\bpoetry\s+publish\b",
        r"\bgh\s+release\s+(create|upload)\b",
        r"\bdocker\s+push\b",
    )
]


def job_needs_guard(job: dict) -> str | None:
    permissions = job.get("permissions")
    if isinstance(permissions, dict):
        for name, level in permissions.items():
            if name in PRIVILEGED_PERMISSIONS and level == "write":
                return f"requests {name}: write"
    for step in job.get("steps", []):
        text = " ".join(str(step.get(k, "")) for k in ("uses", "run"))
        for pattern in PUBLISH_PATTERNS:
            if pattern.search(text):
                return f"has a publishing step ({pattern.pattern})"
    return None


def main(directory: Path) -> int:
    failures = []
    for path in sorted(directory.glob("*.y*ml")):
        workflow = yaml.safe_load(path.read_text())
        for name, job in (workflow.get("jobs") or {}).items():
            reason = job_needs_guard(job)
            if reason is None:
                continue
            workflow_guard = GUARD.search(str(workflow.get("if", "")))
            if not (workflow_guard or GUARD.search(str(job.get("if", "")))):
                failures.append(
                    f"{path}: job '{name}' {reason} without a repository guard"
                )
    for failure in failures:
        print(f"::error::{failure}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1] if len(sys.argv) > 1 else ".github/workflows")))
