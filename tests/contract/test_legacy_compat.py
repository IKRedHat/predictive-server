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
"""Compatibility with deployments written for the MLServer this project came from.

The runtime templates and customer files that exist today use the MLSERVER_
environment prefix and mlserver_* import paths. The agreed promise is a deprecation
window that accepts both with a warning. Until that is implemented these tests are
expected to fail. They are strict, so the day the shim lands they fail loudly and
the markers get removed.
"""

import pytest

from kserve_predictive_server.settings import ModelSettings, Settings

NOT_IMPLEMENTED = pytest.mark.xfail(
    strict=True,
    reason="the MLSERVER_ prefix and mlserver_* import paths are not accepted yet",
)

LEGACY_IMPORT_PATHS = [
    "mlserver_sklearn.SKLearnModel",
    "mlserver_xgboost.XGBoostModel",
    "mlserver_lightgbm.LightGBMModel",
    "mlserver_onnx.OnnxModel",
]


@NOT_IMPLEMENTED
def test_legacy_http_port_is_honored(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setenv("MLSERVER_HTTP_PORT", "9999")
    assert Settings().http_port == 9999


@NOT_IMPLEMENTED
def test_legacy_model_implementation_is_honored(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setenv("MLSERVER_MODEL_IMPLEMENTATION", "mlserver_sklearn.SKLearnModel")
    assert ModelSettings(name="model").implementation is not None


@NOT_IMPLEMENTED
@pytest.mark.parametrize("legacy_path", LEGACY_IMPORT_PATHS)
def test_legacy_import_path_is_accepted(legacy_path: str) -> None:
    ModelSettings(name="model", implementation=legacy_path)
