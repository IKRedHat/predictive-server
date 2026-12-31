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
"""Where the version is written, shared by verify-version.py and set-version.py."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
VERSION = re.compile(r"^(\d+)\.(\d+)\.(\d+)((a|b|rc)(\d+))?$")
RUNTIMES = ["sklearn", "xgboost", "lightgbm", "onnx"]
PYPROJECT = r'^(version = ")(.*)(")$'
VERSION_MODULE = r'^(__version__ = ")(.*)(")$'
DOCS = r'^(release = ")(.*)(")$'
CORE_REQUIREMENT = r'^(kserve-predictive-server = ")(.*)(")$'


def version_files() -> dict[str, tuple[Path, str]]:
    """The files that carry the version, with the pattern that matches it."""
    files = {
        "pyproject.toml": (ROOT / "pyproject.toml", PYPROJECT),
        "kserve_predictive_server/version.py": (
            ROOT / "kserve_predictive_server/version.py",
            VERSION_MODULE,
        ),
        "docs/conf.py": (ROOT / "docs/conf.py", DOCS),
    }
    for runtime in RUNTIMES:
        base = f"runtimes/{runtime}"
        files[f"{base}/pyproject.toml"] = (ROOT / base / "pyproject.toml", PYPROJECT)
        module = f"kserve_predictive_server_{runtime}/version.py"
        files[f"{base}/{module}"] = (ROOT / base / module, VERSION_MODULE)
    return files


def core_requirement_files() -> dict[str, Path]:
    """The runtime files that say which core versions they accept."""
    return {
        f"runtimes/{runtime}/pyproject.toml": ROOT
        / "runtimes"
        / runtime
        / "pyproject.toml"
        for runtime in RUNTIMES
    }


def read(path: Path, pattern: str) -> str | None:
    match = re.search(pattern, path.read_text(), re.M)
    return match.group(2) if match else None


def write(path: Path, pattern: str, value: str) -> bool:
    """Replace the value, and return whether the file changed."""
    text = path.read_text()
    updated = re.sub(pattern, rf"\g<1>{value}\g<3>", text, count=1, flags=re.M)
    path.write_text(updated)
    return updated != text


def as_tuple(version: str) -> tuple[int, int, int]:
    parts = [int(n) for n in re.sub(r"(a|b|rc)\d+$", "", version).split(".")[:3]]
    parts += [0] * (3 - len(parts))
    return parts[0], parts[1], parts[2]


def range_allows(requirement: str, version: str) -> bool:
    current = as_tuple(version)
    for clause in requirement.split(","):
        match = re.match(r"\s*(>=|<=|<|>|==)\s*(.+)", clause)
        if match is None:
            return False
        operator, bound = match.groups()
        limit = as_tuple(bound)
        ok = {
            ">=": current >= limit,
            "<=": current <= limit,
            "<": current < limit,
            ">": current > limit,
            "==": current == limit,
        }[operator]
        if not ok:
            return False
    return True


def compatible_range(version: str) -> str:
    """The range that a runtime requires of the core: the same minor line."""
    major, minor, _ = as_tuple(version)
    return f">={major}.{minor}.0,<{major}.{minor + 1}"
