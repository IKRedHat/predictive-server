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
"""Check that the version is the same everywhere it is written.

The version lives in the core package, in each runtime package, in the version module of
each of them and in the documentation. A release with one of them left behind would
publish packages that disagree about what they are. This reads all of them, and fails
when they differ, when the version is not a valid release version, when a runtime
requires a core version range that excludes it, or when a tag is given that does not
match.

Usage: verify-version.py [--tag vX.Y.Z]
"""

import argparse
import sys

import versions


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--tag")
    args = parser.parse_args()

    problems = []
    found = {
        place: versions.read(path, pattern)
        for place, (path, pattern) in versions.version_files().items()
    }
    for place, value in found.items():
        if value is None:
            problems.append(f"No version found in {place}")
    distinct = {v for v in found.values() if v}
    if len(distinct) > 1:
        for place, value in sorted(found.items(), key=lambda item: str(item[1])):
            print(f"  {value}  {place}")
        problems.append(f"The version differs between files: {sorted(distinct)}")
    version = next(iter(distinct)) if len(distinct) == 1 else None

    if version and not versions.VERSION.match(version):
        problems.append(
            f"{version} is not a release version (X.Y.Z, optionally with a, b or rc)"
        )
    if version:
        for place, path in versions.core_requirement_files().items():
            requirement = versions.read(path, versions.CORE_REQUIREMENT)
            if requirement is None:
                problems.append(f"{place} has no core requirement")
            elif not versions.range_allows(requirement, version):
                problems.append(
                    f"{place} requires core {requirement}, which excludes {version}"
                )
    if args.tag and version and args.tag != f"v{version}":
        problems.append(f"The tag {args.tag} does not match the version v{version}")

    for problem in problems:
        print(f"::error::{problem}")
    if not problems:
        print(f"The version is {version} everywhere")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
