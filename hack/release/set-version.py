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
"""Set the version in every file that carries it.

The core requirement of each runtime moves to the same minor line as the new version,
for example 0.2.1 gives >=0.2.0,<0.3. The lock files of the runtimes record the version
of the core package, and the requirement when it changed, so the script reminds you to
run 'poetry lock' in each runtime.

Usage: set-version.py <version>
"""

import sys

import versions


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    version = sys.argv[1].removeprefix("v")
    if not versions.VERSION.match(version):
        print(
            f"::error::{version} is not a release version "
            "(X.Y.Z, optionally with a, b or rc)"
        )
        return 1

    for path, pattern in versions.version_files().values():
        versions.write(path, pattern, version)

    requirement = versions.compatible_range(version)
    for path in versions.core_requirement_files().values():
        versions.write(path, versions.CORE_REQUIREMENT, requirement)
    print(f"The version is now {version}, and the runtimes require core {requirement}")
    print("Run 'poetry lock' in each folder under runtimes/ to refresh their locks.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
