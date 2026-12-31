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
"""Validate the OWNERS files that the chatops commands read.

Every OWNERS file must be a mapping whose approvers and reviewers are lists of
GitHub logins, and every approver must also be a reviewer.

Usage: check-owners.py [OWNERS ...]
"""

import re
import sys
from pathlib import Path

import yaml  # type: ignore[import-untyped]

LOGIN = re.compile(r"^[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})$")
KEYS = {"approvers", "reviewers", "labels", "options", "filters"}


def check(path: Path) -> list[str]:
    errors = []
    data = yaml.safe_load(path.read_text())
    if not isinstance(data, dict):
        return [f"{path}: expected a mapping"]
    for key in data:
        if key not in KEYS:
            errors.append(f"{path}: unknown key '{key}'")
    for key in ("approvers", "reviewers"):
        people = data.get(key)
        if not isinstance(people, list) or not people:
            errors.append(f"{path}: '{key}' must be a non-empty list")
            continue
        for person in people:
            if not isinstance(person, str) or not LOGIN.match(person):
                errors.append(f"{path}: '{person}' is not a GitHub login")
        if len(set(map(str.lower, map(str, people)))) != len(people):
            errors.append(f"{path}: '{key}' has duplicates")
    approvers = {str(p).lower() for p in data.get("approvers") or []}
    reviewers = {str(p).lower() for p in data.get("reviewers") or []}
    for missing in sorted(approvers - reviewers):
        errors.append(f"{path}: approver '{missing}' is not listed as a reviewer")
    return errors


def main(paths: list[str]) -> int:
    files = [Path(p) for p in paths] or sorted(Path(".").rglob("OWNERS"))
    errors = [e for f in files for e in check(f)]
    for error in errors:
        print(f"::error::{error}")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
