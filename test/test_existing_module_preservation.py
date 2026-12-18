#!/usr/bin/env python3

from __future__ import annotations

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parent.parent


def haxe_env() -> dict[str, str]:
    env = os.environ.copy()
    env["HAXE_NO_SERVER"] = "1"
    return env


def write_project(module_root: Path, *, with_go_sum: bool = True) -> tuple[bytes, bytes | None]:
    go_mod = b"// caller comment\n\nmodule   example.com/caller/project\n\ngo 1.24.0\n"
    go_sum = b"example.com/dependency v1.0.0 h1:caller-owned-bytes\n" if with_go_sum else None
    (module_root / "go.mod").write_bytes(go_mod)
    if go_sum is not None:
        (module_root / "go.sum").write_bytes(go_sum)
    (module_root / "Main.hx").write_text(
        'class Main { static function main():Void { trace("existing module"); } }\n',
        encoding="utf-8",
    )
    manifest = {
        "schemaVersion": 1,
        "mode": "existing-module",
        "moduleRoot": ".",
        "packageDir": ".",
        "packageName": "main",
        "runtimeDir": "hxrt",
        "entrypoint": {"kind": "compiler-main"},
        "build": {"kind": "none"},
    }
    (module_root / "reflaxe-go-project.json").write_text(
        json.dumps(manifest, indent=2) + "\n", encoding="utf-8"
    )
    return go_mod, go_sum


def run_compiler(module_root: Path, extra_args: list[str] | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [
            shutil.which("haxe") or "haxe",
            "-cp",
            str(module_root),
            "-cp",
            str(ROOT / "src"),
            "-cp",
            str(ROOT / "std"),
            "-cp",
            str(ROOT / "std" / "go" / "_std"),
            "-cp",
            str(ROOT / "vendor" / "reflaxe" / "src"),
            "-D",
            "reflaxe=4.0.0-beta",
            "-D",
            "reflaxe.go=0.0.0-development",
            "--macro",
            'nullSafety("reflaxe.go")',
            "--macro",
            "reflaxe.go.CompilerBootstrap.Start()",
            "--macro",
            "reflaxe.go.CompilerInit.Start()",
            "-D",
            f"go_output={module_root}",
            "-D",
            f"reflaxe_go_project={module_root / 'reflaxe-go-project.json'}",
            "-D",
            "no-traces",
            "-D",
            "reflaxe.dont_output_metadata_id",
            *(extra_args or []),
            "-main",
            "Main",
        ],
        cwd=module_root,
        env=haxe_env(),
        capture_output=True,
        text=True,
        timeout=180,
    )


def assert_module_files_unchanged(
    case: unittest.TestCase,
    module_root: Path,
    go_mod: bytes,
    go_sum: bytes | None,
) -> None:
    case.assertEqual(go_mod, (module_root / "go.mod").read_bytes())
    if go_sum is None:
        case.assertFalse((module_root / "go.sum").exists())
    else:
        case.assertEqual(go_sum, (module_root / "go.sum").read_bytes())


@unittest.skipUnless(shutil.which("haxe"), "requires Haxe")
class ExistingModulePreservationTest(unittest.TestCase):
    def test_success_preserves_present_module_files_byte_for_byte(self) -> None:
        with tempfile.TemporaryDirectory(prefix="haxe-go-existing-module-") as raw:
            module_root = Path(raw)
            go_mod, go_sum = write_project(module_root)

            completed = run_compiler(module_root)
            output = completed.stdout + completed.stderr

            self.assertEqual(0, completed.returncode, output)
            assert_module_files_unchanged(self, module_root, go_mod, go_sum)
            go_test = subprocess.run(
                ["go", "test", "./..."],
                cwd=module_root,
                capture_output=True,
                text=True,
                timeout=180,
            )
            self.assertEqual(
                0, go_test.returncode, go_test.stdout + go_test.stderr
            )
            assert_module_files_unchanged(self, module_root, go_mod, go_sum)
            self.assertTrue((module_root / "haxego_generated_main.go").is_file())
            self.assertTrue((module_root / "hxrt").is_dir())
            self.assertFalse((module_root / "_GeneratedFiles.json").exists())
            ownership = json.loads(
                (module_root / ".reflaxe-go-owned.json").read_text(encoding="utf-8")
            )
            owned_paths = {entry["path"] for entry in ownership["files"]}
            self.assertNotIn("go.mod", owned_paths)
            self.assertNotIn("go.sum", owned_paths)

    def test_success_keeps_an_absent_go_sum_absent(self) -> None:
        with tempfile.TemporaryDirectory(prefix="haxe-go-existing-module-") as raw:
            module_root = Path(raw)
            go_mod, go_sum = write_project(module_root, with_go_sum=False)

            completed = run_compiler(module_root)
            output = completed.stdout + completed.stderr

            self.assertEqual(0, completed.returncode, output)
            assert_module_files_unchanged(self, module_root, go_mod, go_sum)

    def test_reserved_module_file_alias_in_legacy_metadata_grants_no_authority(self) -> None:
        with tempfile.TemporaryDirectory(prefix="haxe-go-existing-module-") as raw:
            module_root = Path(raw)
            go_mod, go_sum = write_project(module_root)
            metadata = {
                "version": 1,
                "id": 1,
                "wasCached": False,
                "filesGenerated": ["GO.MOD"],
            }
            (module_root / "_GeneratedFiles.json").write_text(
                json.dumps(metadata), encoding="utf-8"
            )

            completed = run_compiler(module_root)
            output = completed.stdout + completed.stderr

            self.assertEqual(0, completed.returncode, output)
            assert_module_files_unchanged(self, module_root, go_mod, go_sum)
            self.assertTrue((module_root / "haxego_generated_main.go").exists())
            ownership = json.loads(
                (module_root / ".reflaxe-go-owned.json").read_text(encoding="utf-8")
            )
            self.assertNotIn("go.mod", {entry["path"].lower() for entry in ownership["files"]})
            self.assertNotIn(str(module_root), output)

    def test_unknown_manifest_field_fails_before_generation(self) -> None:
        with tempfile.TemporaryDirectory(prefix="haxe-go-existing-module-") as raw:
            module_root = Path(raw)
            go_mod, go_sum = write_project(module_root)
            manifest_path = module_root / "reflaxe-go-project.json"
            manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
            manifest["unexpected"] = True
            manifest_path.write_text(json.dumps(manifest), encoding="utf-8")

            completed = run_compiler(module_root)
            output = completed.stdout + completed.stderr

            self.assertNotEqual(0, completed.returncode, output)
            self.assertIn("GO-EXISTING-MODULE-MANIFEST", output)
            assert_module_files_unchanged(self, module_root, go_mod, go_sum)
            self.assertFalse((module_root / "main.go").exists())
            self.assertNotIn(str(module_root), output)

    def test_output_failure_still_preserves_module_files(self) -> None:
        with tempfile.TemporaryDirectory(prefix="haxe-go-existing-module-") as raw:
            module_root = Path(raw)
            outside = module_root / "outside"
            outside.mkdir()
            go_mod, go_sum = write_project(module_root)
            (module_root / "hxrt").symlink_to(outside, target_is_directory=True)

            completed = run_compiler(module_root)
            output = completed.stdout + completed.stderr

            self.assertNotEqual(0, completed.returncode, output)
            self.assertIn("GO-PACKAGE-DIR", output)
            assert_module_files_unchanged(self, module_root, go_mod, go_sum)
            self.assertEqual([], list(outside.iterdir()))
            self.assertNotIn(str(module_root), output)

    def test_noop_rebuild_preserves_generated_file_mtimes(self) -> None:
        with tempfile.TemporaryDirectory(prefix="haxe-go-existing-module-") as raw:
            module_root = Path(raw)
            go_mod, go_sum = write_project(module_root)

            first = run_compiler(module_root)
            self.assertEqual(0, first.returncode, first.stdout + first.stderr)
            assert_module_files_unchanged(self, module_root, go_mod, go_sum)

            ownership = module_root / ".reflaxe-go-owned.json"
            main_go = module_root / "haxego_generated_main.go"
            hxrt_files = sorted((module_root / "hxrt").glob("*.go"))
            self.assertTrue(main_go.is_file())
            self.assertTrue(ownership.is_file())
            self.assertTrue(len(hxrt_files) > 0)

            old_ns = 1_700_000_000_000_000_000
            tracked = [main_go, ownership, *hxrt_files]
            for path in tracked:
                os.utime(path, ns=(old_ns, old_ns))

            second = run_compiler(module_root)
            self.assertEqual(0, second.returncode, second.stdout + second.stderr)
            for path in tracked:
                self.assertEqual(
                    old_ns,
                    path.stat().st_mtime_ns,
                    f"no-op rebuild unexpectedly rewrote {path.name}",
                )

    def test_partial_edit_preserves_unchanged_generated_file_mtimes(self) -> None:
        with tempfile.TemporaryDirectory(prefix="haxe-go-existing-module-") as raw:
            module_root = Path(raw)
            write_project(module_root)
            (module_root / "Helper.hx").write_text(
                'class Helper { public static function label():String { return "v1"; } }\n',
                encoding="utf-8",
            )
            (module_root / "Main.hx").write_text(
                'class Main { static function main():Void { trace(Helper.label()); } }\n',
                encoding="utf-8",
            )

            first = run_compiler(module_root)
            self.assertEqual(0, first.returncode, first.stdout + first.stderr)

            hxrt_files = sorted((module_root / "hxrt").glob("*.go"))
            self.assertTrue(len(hxrt_files) > 0)
            old_ns = 1_700_000_000_000_000_000
            for path in hxrt_files:
                os.utime(path, ns=(old_ns, old_ns))

            (module_root / "Helper.hx").write_text(
                'class Helper { public static function label():String { return "v2"; } }\n',
                encoding="utf-8",
            )
            second = run_compiler(module_root)
            self.assertEqual(0, second.returncode, second.stdout + second.stderr)
            for path in hxrt_files:
                self.assertEqual(
                    old_ns,
                    path.stat().st_mtime_ns,
                    f"partial edit unexpectedly rewrote unchanged {path.name}",
                )

    def test_profile_phases_define_emits_phase_timings_without_changing_output(self) -> None:
        with tempfile.TemporaryDirectory(prefix="haxe-go-existing-module-") as raw:
            module_root = Path(raw)
            write_project(module_root)

            baseline = run_compiler(module_root)
            self.assertEqual(0, baseline.returncode, baseline.stdout + baseline.stderr)
            self.assertNotIn("[reflaxe.go:profile]", baseline.stderr)
            main_before = (module_root / "haxego_generated_main.go").read_bytes()

            profiled = run_compiler(module_root, ["-D", "reflaxe_go_profile_phases"])
            self.assertEqual(0, profiled.returncode, profiled.stdout + profiled.stderr)
            self.assertIn("[reflaxe.go:profile]", profiled.stderr)
            self.assertIn("commit=", profiled.stderr)
            self.assertEqual(main_before, (module_root / "haxego_generated_main.go").read_bytes())


if __name__ == "__main__":
    unittest.main()
