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
"""Check that every pinned package has a binary wheel for the target platforms.

Some consumers of the packages build on aarch64 and ppc64le with binary wheels only, so
a pin that has no wheel there fails their dependency resolution. The pins of the full
runtime set are read from poetry, and each one is looked up on PyPI for every
combination of Python version and CPU architecture.

Usage: check-resolvability.py [--report FILE] [requirements.txt]
  Without a file the pins come from 'poetry export --with all-runtimes'.
  The exit code is 1 when a package has no wheel for a blocking architecture
  (RESOLVABILITY_BLOCKING, default x86_64,aarch64). Gaps on other architectures are only
  listed, because wheels for them are often built by the consumers themselves.
  RESOLVABILITY_EXIT_CODE overrides the exit code.
"""

import argparse
import json
import os
import re
import subprocess
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

PYTHONS = {"cp311": "3.11", "cp312": "3.12"}
ARCHITECTURES = ["x86_64", "aarch64", "ppc64le"]


def pins(requirements: str) -> list[tuple[str, str]]:
    found = []
    for line in requirements.splitlines():
        match = re.match(r"^([A-Za-z0-9_.\-]+)==([^\s;]+)", line)
        if match:
            found.append((match.group(1), match.group(2)))
    return found


def release_files(name: str, version: str) -> list[dict]:
    url = f"https://pypi.org/pypi/{name}/{version}/json"
    with urllib.request.urlopen(url, timeout=30) as response:
        return json.load(response)["urls"]


def wheel_matches(filename: str, python_tag: str, architecture: str) -> bool:
    if not filename.endswith(".whl"):
        return False
    parts = filename[:-4].split("-")
    py_tags, abi_tags, platform_tags = (
        parts[-3].split("."),
        parts[-2].split("."),
        parts[-1].split("."),
    )
    python_ok = any(
        t in (python_tag, "py3", "py2.py3")
        or (t.startswith("cp3") and t <= python_tag and "abi3" in abi_tags)
        for t in py_tags
    ) or any(t.startswith("py3") for t in py_tags)
    if not python_ok:
        return False
    return any(
        t == "any"
        or (architecture in t and ("manylinux" in t or t.startswith("linux")))
        for t in platform_tags
    )


def missing_for(pin: tuple[str, str]) -> dict:
    name, version = pin
    try:
        files = [f["filename"] for f in release_files(name, version)]
    except Exception as error:  # noqa: BLE001 - report any lookup problem as a gap
        return {
            "package": name,
            "version": version,
            "error": str(error),
            "missing": ["lookup failed"],
        }
    gaps = [
        f"{label} {arch}"
        for python_tag, label in PYTHONS.items()
        for arch in ARCHITECTURES
        if not any(wheel_matches(f, python_tag, arch) for f in files)
    ]
    return {"package": name, "version": version, "missing": gaps}


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--report")
    parser.add_argument("requirements", nargs="?")
    args = parser.parse_args()

    if args.requirements:
        text = Path(args.requirements).read_text()
    else:
        text = subprocess.run(
            [
                "poetry",
                "export",
                "--with",
                "all-runtimes",
                "--without-hashes",
                "--format",
                "requirements.txt",
            ],
            check=True,
            capture_output=True,
            text=True,
        ).stdout
    with ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(missing_for, pins(text)))

    blocking = set(
        os.environ.get("RESOLVABILITY_BLOCKING", "x86_64,aarch64").split(",")
    )
    gaps = [r for r in results if r["missing"]]
    blocked = [
        r
        for r in gaps
        if any(g.split()[-1] in blocking or g == "lookup failed" for g in r["missing"])
    ]
    for r in gaps:
        marker = "BLOCKING" if r in blocked else "info"
        where = ", ".join(r["missing"])
        print(f"{marker:8} {r['package']}=={r['version']}: no wheel for {where}")
    print(f"{len(results)} checked, {len(gaps)} with gaps, {len(blocked)} blocking")
    if args.report:
        Path(args.report).write_text(json.dumps(results, indent=2))
    return int(os.environ.get("RESOLVABILITY_EXIT_CODE", "1")) if blocked else 0


if __name__ == "__main__":
    sys.exit(main())
