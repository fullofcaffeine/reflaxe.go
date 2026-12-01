#!/usr/bin/env python3

from __future__ import annotations

import os
import subprocess
import tempfile
import unittest
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parent.parent
ACTION_PATH = REPO_ROOT / ".github" / "actions" / "setup-haxe-linux" / "action.yml"
WORKFLOW_PATHS = [
    REPO_ROOT / ".github" / "workflows" / "ci-quality.yml",
    REPO_ROOT / ".github" / "workflows" / "ci-harness.yml",
]
HAXE_ACTION_REF = (
    "uses: krdlab/setup-haxe@d93667502be3b4f31a94a3308a74388f2e178a8d"
    " # v2.1.0"
)


def ensure_toolchain_script() -> str:
    """Return the shell script of the action's "Ensure Haxe toolchain" step."""
    lines = ACTION_PATH.read_text(encoding="utf-8").splitlines()
    start = lines.index("    - name: Ensure Haxe toolchain (linux)")
    run = next(i for i in range(start, len(lines)) if lines[i].strip() == "run: |")
    body = []
    for line in lines[run + 1 :]:
        if line.strip() and not line.startswith("        "):
            break
        body.append(line[8:])
    return "\n".join(body) + "\n"


FAKE_FALLBACK = """#!/usr/bin/env bash
# Stands in for scripts/ci/setup-haxe-linux-fallback.sh: installs stub tools
# and publishes them the way the real installer does, through GITHUB_PATH and
# GITHUB_ENV, which the runner applies only to later steps.
set -euo pipefail
root="$FAKE_TOOL_ROOT"
mkdir -p "$root/haxe" "$root/neko"
printf '#!/bin/sh\\necho 4.3.7\\n' > "$root/haxe/haxe"
printf '#!/bin/sh\\necho 4.1.1\\n' > "$root/haxe/haxelib"
chmod +x "$root/haxe/haxe" "$root/haxe/haxelib"
if [[ "${FAKE_FALLBACK_PUBLISHES:-1}" == 1 ]]; then
  printf '%s\\n' "$root/haxe" "$root/neko" >> "$GITHUB_PATH"
  printf 'HAXE_STD_PATH=%s\\n' "$root/haxe/std" >> "$GITHUB_ENV"
fi
"""


class CiHaxeSetupActionTest(unittest.TestCase):
    def test_linux_haxe_setup_is_centralized_in_composite_action(self) -> None:
        action = ACTION_PATH.read_text(encoding="utf-8")
        self.assertIn(HAXE_ACTION_REF, action)
        self.assertIn("bash scripts/ci/setup-haxe-linux-fallback.sh", action)
        self.assertIn("warmup_attempts=", action)
        self.assertIn("SETUP_HAXE_OUTCOME", action)

        for path in WORKFLOW_PATHS:
            workflow = path.read_text(encoding="utf-8")
            self.assertIn("uses: ./.github/actions/setup-haxe-linux", workflow)
            self.assertNotIn("bash scripts/ci/setup-haxe-linux-fallback.sh", workflow)
            self.assertNotIn("id: setup_haxe_linux", workflow)

        harness = WORKFLOW_PATHS[1].read_text(encoding="utf-8")
        self.assertNotIn("uses: krdlab/setup-haxe@", harness)

    def run_ensure_step(self, publishes: bool) -> subprocess.CompletedProcess[str]:
        with tempfile.TemporaryDirectory() as tmp:
            work = Path(tmp)
            fallback = work / "scripts" / "ci" / "setup-haxe-linux-fallback.sh"
            fallback.parent.mkdir(parents=True)
            fallback.write_text(FAKE_FALLBACK, encoding="utf-8")
            empty_bin = work / "empty-bin"
            empty_bin.mkdir()
            (work / "github_path").write_text("", encoding="utf-8")
            (work / "github_env").write_text("", encoding="utf-8")
            env = {
                "PATH": f"{empty_bin}:/usr/bin:/bin",
                "HOME": str(work),
                "GITHUB_PATH": str(work / "github_path"),
                "GITHUB_ENV": str(work / "github_env"),
                "SETUP_HAXE_OUTCOME": "failure",
                "HAXE_SETUP_WARMUP_ATTEMPTS": "1",
                "FAKE_TOOL_ROOT": str(work / "tools"),
                "FAKE_FALLBACK_PUBLISHES": "1" if publishes else "0",
            }
            return subprocess.run(
                ["bash", "-c", ensure_toolchain_script()],
                cwd=work,
                env=env,
                capture_output=True,
                text=True,
                timeout=60,
            )

    def test_fallback_install_is_usable_in_the_same_step(self) -> None:
        # GitHub can refuse the primary setup's neko download (HTTP 618). The
        # fallback installer then runs in a child bash, so its PATH export is
        # lost; the step must read what it published to GITHUB_PATH and
        # GITHUB_ENV before the warmup checks haxe and haxelib.
        result = self.run_ensure_step(publishes=True)
        self.assertEqual(0, result.returncode, result.stdout + result.stderr)
        self.assertIn("warmup success", result.stdout)

    def test_step_still_fails_when_the_fallback_provides_no_haxe(self) -> None:
        result = self.run_ensure_step(publishes=False)
        self.assertNotEqual(0, result.returncode, result.stdout + result.stderr)

    def test_ci_harness_uses_shared_haxe_setup_for_each_haxe_job(self) -> None:
        workflow = (REPO_ROOT / ".github" / "workflows" / "ci-harness.yml").read_text(encoding="utf-8")
        # Quality, official inventory, both performance jobs, and release all
        # compile Haxe on Linux and must share the hardened setup action.
        self.assertEqual(workflow.count("uses: ./.github/actions/setup-haxe-linux"), 5)

    def test_ci_quality_keeps_macos_setup_separate(self) -> None:
        workflow = (REPO_ROOT / ".github" / "workflows" / "ci-quality.yml").read_text(encoding="utf-8")
        self.assertEqual(workflow.count("uses: ./.github/actions/setup-haxe-linux"), 1)
        self.assertIn("Setup Haxe (macOS)", workflow)
        self.assertIn(HAXE_ACTION_REF, workflow)
        self.assertIn("haxe-version: ${{ env.HAXE_VERSION }}", workflow)
        self.assertNotIn("brew install haxe neko", workflow)


if __name__ == "__main__":
    unittest.main()
