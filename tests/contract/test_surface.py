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
# limitations under the License.
"""The public surface that other systems rely on, pinned in surface.json.

Deployment templates, probes, dashboards and customer configuration depend on the
names in this file. A change shows up as a diff of surface.json in the pull request,
which a reviewer then has to accept on purpose. Regenerate the file with

    UPDATE_CONTRACT=1 pytest tests/contract
"""

import json
import os
import re
from pathlib import Path
from typing import Any

import pytest

from kserve_predictive_server.rest.app import create_app
from kserve_predictive_server.settings import (
    ENV_PREFIX_MODEL_SETTINGS,
    ENV_PREFIX_SETTINGS,
    ModelSettings,
    Settings,
)

CONTRACT_FILE = Path(__file__).parent / "surface.json"
ROOT = Path(__file__).parents[2]
# Defaults that depend on the working directory are recorded by name only.
PATH_DEFAULTS = {"environments_dir", "metrics_dir"}
# Defaults that follow the package version change with every release.
VERSION_DEFAULTS = {"server_version"}


def _jsonable(value: Any) -> Any:
    if isinstance(value, (str, int, float, bool)) or value is None:
        return value
    if isinstance(value, (list, tuple)):
        return [_jsonable(v) for v in value]
    if isinstance(value, dict):
        return {str(k): _jsonable(v) for k, v in value.items()}
    return repr(value)


def _fields(model: Any, prefix: str) -> dict:
    fields = {}
    for name, info in sorted(model.model_fields.items()):
        default = None
        if name in PATH_DEFAULTS:
            default = "<path under the working directory>"
        elif name in VERSION_DEFAULTS:
            default = "<the package version>"
        if default is None:
            default = (
                _jsonable(info.default) if not info.is_required() else "<required>"
            )
        fields[name] = {"env": f"{prefix}{name}".upper(), "default": default}
    return fields


def _routes(settings: Settings, data_plane: Any, handlers: Any) -> list:
    app = create_app(settings, data_plane, handlers)
    routes = []
    for route in app.routes:
        path = getattr(route, "path", None)
        methods = sorted(getattr(route, "methods", None) or [])
        if path and methods:
            routes.append(f"{','.join(m for m in methods if m != 'HEAD')} {path}")
    return sorted(set(routes))


def _dockerfile(path: Path) -> dict:
    text = path.read_text()
    env = dict(re.findall(r"^(?:ENV\s+|\s+)([A-Z_]+)=(\S+?)\s*\\?$", text, re.M))
    return {
        "user": re.findall(r"^USER (\S+)", text, re.M)[-1],
        "env": {k: v for k, v in sorted(env.items()) if k.startswith("KSERVE_")},
        "cmd": re.findall(r"^CMD (.+)$", text, re.M)[-1],
        "labels": sorted(set(re.findall(r'^\s*(?:LABEL\s+)?([a-z.]+)="', text, re.M))),
    }


@pytest.fixture
def surface(settings, data_plane, model_repository_handlers) -> dict:
    return {
        "settings": _fields(Settings, ENV_PREFIX_SETTINGS),
        "model_settings": _fields(ModelSettings, ENV_PREFIX_MODEL_SETTINGS),
        "rest_routes": _routes(settings, data_plane, model_repository_handlers),
        "ports": {
            "http": Settings().http_port,
            "grpc": Settings().grpc_port,
            "metrics": Settings().metrics_port,
            "metrics_path": Settings().metrics_endpoint,
        },
        "environment_prefixes": [ENV_PREFIX_SETTINGS, ENV_PREFIX_MODEL_SETTINGS],
        "image": {
            "cpu": _dockerfile(ROOT / "Dockerfile"),
            "cuda": _dockerfile(ROOT / "Dockerfile.cuda"),
        },
        "entry_points": sorted(
            re.findall(
                r"^(\S+) = ['\"]kserve_predictive_server",
                (ROOT / "pyproject.toml").read_text(),
                re.M,
            )
        ),
    }


def test_public_surface_is_unchanged(surface: dict) -> None:
    rendered = json.dumps(surface, indent=2, sort_keys=True) + "\n"
    if os.environ.get("UPDATE_CONTRACT"):
        CONTRACT_FILE.write_text(rendered)
    expected = CONTRACT_FILE.read_text() if CONTRACT_FILE.exists() else ""
    assert rendered == expected, (
        "The public surface changed. If that is intended, regenerate surface.json with "
        "UPDATE_CONTRACT=1 pytest tests/contract and have the diff reviewed."
    )
