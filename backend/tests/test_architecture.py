"""The layering rules in pyproject.toml ([tool.importlinter]) are part of the test suite."""

import shutil
import subprocess

from tests.conftest import BACKEND_DIR


def test_import_contracts_hold() -> None:
    lint_imports = shutil.which("lint-imports")
    assert lint_imports is not None, "import-linter is not installed (uv sync --dev)"

    result = subprocess.run(
        [lint_imports, "--no-cache"], cwd=BACKEND_DIR, capture_output=True, text=True, check=False
    )

    assert result.returncode == 0, result.stdout + result.stderr
