#!/usr/bin/env python3

from __future__ import annotations

import copy
import json
import subprocess
import tempfile
import unittest
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parent.parent
GENERATOR = REPO_ROOT / "scripts" / "compatibility" / "generate_go_native_matrix.py"
SOURCE = REPO_ROOT / "docs" / "go-native-capability-source.json"
MANIFEST = REPO_ROOT / "docs" / "go-native-capability-manifest.json"
MATRIX_DOC = REPO_ROOT / "docs" / "go-native-capability-matrix.md"
QA_MANIFEST = REPO_ROOT / "examples" / "qa-manifest.json"

ALLOWED_STATUSES = {
    "supported",
    "partial",
    "planned",
    "excluded",
    "experimental",
}
REQUIRED_DOMAINS = {
    "errors-results",
    "concurrency",
    "data",
    "control-flow",
    "metadata",
    "stdlib",
    "tooling",
    "external-packages",
    "unsafe-cgo",
}
ALLOWED_PRIORITIES = {"p0", "p1", "p2", "p3"}


def run_generator(*args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["python3", str(GENERATOR), *args],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
    )


class GoNativeCapabilityMatrixTest(unittest.TestCase):
    def load_source(self) -> dict[str, object]:
        return json.loads(SOURCE.read_text(encoding="utf-8"))

    def load_manifest(self) -> dict[str, object]:
        return json.loads(MANIFEST.read_text(encoding="utf-8"))

    def assert_mutation_fails(self, mutator, expected_substring: str) -> None:
        source = self.load_source()
        mutator(source)
        with tempfile.TemporaryDirectory() as tmpdir:
            tmp = Path(tmpdir)
            mutated_source = tmp / "source.json"
            mutated_source.write_text(json.dumps(source, indent=2) + "\n", encoding="utf-8")
            completed = run_generator(
                "--source",
                str(mutated_source),
                "--manifest",
                str(tmp / "manifest.json"),
                "--matrix-doc",
                str(tmp / "matrix.md"),
            )
            self.assertNotEqual(
                completed.returncode,
                0,
                f"expected mutation to fail with {expected_substring!r}, stdout={completed.stdout!r}",
            )
            combined = (completed.stdout + completed.stderr).lower()
            self.assertIn(expected_substring.lower(), combined)

    def test_generated_artifacts_are_current_and_versioned(self) -> None:
        completed = run_generator("--check")
        self.assertEqual(completed.returncode, 0, completed.stdout + completed.stderr)

        manifest = self.load_manifest()
        self.assertEqual(manifest["schema_version"], 1)
        self.assertEqual(manifest["kind"], "haxe.go-go-native-capability-manifest")
        self.assertEqual(manifest["generated_by"], "scripts/compatibility/generate_go_native_matrix.py")
        self.assertEqual(set(manifest["statuses"]), ALLOWED_STATUSES)
        self.assertEqual({entry["id"] for entry in manifest["domains"]}, REQUIRED_DOMAINS)

        matrix_text = MATRIX_DOC.read_text(encoding="utf-8")
        self.assertIn("docs/go-native-capability-source.json", matrix_text)
        self.assertIn("compatibility-support-matrix.md", matrix_text)

    def test_every_domain_and_supported_capability_meets_evidence_bar(self) -> None:
        manifest = self.load_manifest()
        capabilities = manifest["capabilities"]
        self.assertTrue(capabilities)

        seen_ids: set[str] = set()
        covered_domains: set[str] = set()
        for cap in capabilities:
            cap_id = cap["id"]
            self.assertNotIn(cap_id, seen_ids)
            seen_ids.add(cap_id)
            self.assertIn(cap["status"], ALLOWED_STATUSES, cap_id)
            self.assertIn(cap["domain"], REQUIRED_DOMAINS, cap_id)
            self.assertIn(cap["priority"], ALLOWED_PRIORITIES, cap_id)
            covered_domains.add(cap["domain"])

            authority = cap["profile_authority"]
            self.assertTrue(authority["source_boundary"], cap_id)
            self.assertTrue(authority["portable_default_behavior"], cap_id)
            self.assertTrue(authority["metal_compatibility_behavior"], cap_id)
            self.assertTrue(authority["policy_axes"], cap_id)
            self.assertTrue(authority["release_scope_disposition"], cap_id)

            if cap["status"] == "supported":
                self.assertTrue(cap["typed_api"], f"{cap_id}: missing typed_api")
                self.assertTrue(cap["generated_shape_tests"], f"{cap_id}: missing generated_shape_tests")
                self.assertTrue(
                    cap["runtime_evidence"] or cap["negative_evidence"],
                    f"{cap_id}: missing runtime or negative evidence",
                )
                for path in [
                    *cap["typed_api"],
                    *cap["generated_shape_tests"],
                    *cap["runtime_evidence"],
                    *cap["negative_evidence"],
                ]:
                    self.assertTrue((REPO_ROOT / path).exists(), f"{cap_id}: missing path {path}")

            if cap["status"] in {"partial", "excluded"}:
                self.assertTrue(cap["gaps"], f"{cap_id}: partial/excluded must explain gaps")

        self.assertEqual(covered_domains, REQUIRED_DOMAINS)

    def test_honest_go_semantics_classifications_and_release_authority_boundary(self) -> None:
        manifest = self.load_manifest()
        by_id = {cap["id"]: cap for cap in manifest["capabilities"]}

        # Honest Go-semantics distinctions:
        self.assertEqual(by_id["select-priority-polling-helpers"]["status"], "supported")
        self.assertIn("src/go/PriorityPoll.hx", by_id["select-priority-polling-helpers"]["typed_api"])
        self.assertEqual(by_id["select-native-go-dsl"]["status"], "supported")
        self.assertIn("src/reflaxe/go/macros/GoSelectMacro.hx", by_id["select-native-go-dsl"]["typed_api"])
        self.assertEqual(by_id["native-go-channel-carrier-interop"]["status"], "supported")
        self.assertIn("src/go/NativeChan.hx", by_id["native-go-channel-carrier-interop"]["typed_api"])
        self.assertEqual(by_id["raw-go-injection-escape"]["status"], "excluded")
        self.assertEqual(by_id["cgo-interop-boundary"]["status"], "excluded")

        # Release-scope authority remains in compatibility-support-manifest.json:
        boundary = manifest["authority_boundary"]
        self.assertEqual(boundary["release_scope_authority"], "docs/compatibility-support-manifest.json")
        self.assertIn("portable", boundary["summary"].lower())

    def test_canonical_examples_alignment_with_qa_manifest(self) -> None:
        manifest = self.load_manifest()
        qa = json.loads(QA_MANIFEST.read_text(encoding="utf-8"))
        expected_examples = {
            ex["id"]
            for ex in qa["examples"]
            if any("go-native-metal" in lane["productSurfaces"] for lane in ex["lanes"].values())
        }
        actual_examples = {entry["example_id"] for entry in manifest["canonical_examples"]}
        self.assertEqual(actual_examples, expected_examples)

        by_id = {cap["id"]: cap for cap in manifest["capabilities"]}
        for entry in manifest["canonical_examples"]:
            self.assertTrue(entry["capability_ids"], entry["example_id"])
            for cap_id in entry["capability_ids"]:
                self.assertIn(cap_id, by_id, entry["example_id"])
                self.assertIn(by_id[cap_id]["priority"], {"p0", "p1"}, f"{entry['example_id']}:{cap_id}")

    def test_unknown_status_fails_governance(self) -> None:
        def mutate(source: dict[str, object]) -> None:
            source["capabilities"][0]["status"] = "beta-ready"

        self.assert_mutation_fails(mutate, "unknown status")

    def test_missing_required_domain_fails_governance(self) -> None:
        def mutate(source: dict[str, object]) -> None:
            source["domains"] = [d for d in source["domains"] if d["id"] != "unsafe-cgo"]
            source["capabilities"] = [c for c in source["capabilities"] if c["domain"] != "unsafe-cgo"]

        self.assert_mutation_fails(mutate, "domains must cover")

    def test_supported_without_typed_api_fails_governance(self) -> None:
        def mutate(source: dict[str, object]) -> None:
            for cap in source["capabilities"]:
                if cap["status"] == "supported":
                    cap["typed_api"] = []
                    return

        self.assert_mutation_fails(mutate, "typed_api")

    def test_supported_without_generated_shape_tests_fails_governance(self) -> None:
        def mutate(source: dict[str, object]) -> None:
            for cap in source["capabilities"]:
                if cap["status"] == "supported":
                    cap["generated_shape_tests"] = []
                    return

        self.assert_mutation_fails(mutate, "generated_shape_tests")

    def test_supported_without_runtime_or_negative_evidence_fails_governance(self) -> None:
        def mutate(source: dict[str, object]) -> None:
            for cap in source["capabilities"]:
                if cap["status"] == "supported":
                    cap["runtime_evidence"] = []
                    cap["negative_evidence"] = []
                    return

        self.assert_mutation_fails(mutate, "runtime_evidence or negative_evidence")

    def test_supported_without_profile_authority_fails_governance(self) -> None:
        def mutate(source: dict[str, object]) -> None:
            for cap in source["capabilities"]:
                if cap["status"] == "supported":
                    cap["profile_authority"]["source_boundary"] = ""
                    return

        self.assert_mutation_fails(mutate, "source_boundary")

    def test_partial_without_gaps_fails_governance(self) -> None:
        def mutate(source: dict[str, object]) -> None:
            for cap in source["capabilities"]:
                if cap["status"] == "partial":
                    cap["gaps"] = []
                    return

        self.assert_mutation_fails(mutate, "gaps")

    def test_excluded_without_gaps_fails_governance(self) -> None:
        def mutate(source: dict[str, object]) -> None:
            for cap in source["capabilities"]:
                if cap["status"] == "excluded":
                    cap["gaps"] = []
                    return

        self.assert_mutation_fails(mutate, "gaps")

    def test_missing_canonical_example_fails_governance(self) -> None:
        def mutate(source: dict[str, object]) -> None:
            source["canonical_examples"] = source["canonical_examples"][:-1]

        self.assert_mutation_fails(mutate, "canonical_examples must match")

    def test_canonical_example_low_priority_mismatch_fails_governance(self) -> None:
        def mutate(source: dict[str, object]) -> None:
            target_id = source["canonical_examples"][0]["capability_ids"][0]
            for cap in source["capabilities"]:
                if cap["id"] == target_id:
                    cap["priority"] = "p3"
                    return

        self.assert_mutation_fails(mutate, "priority p0 or p1")

    def test_missing_referenced_path_fails_governance(self) -> None:
        def mutate(source: dict[str, object]) -> None:
            for cap in source["capabilities"]:
                if cap["status"] == "supported":
                    cap["typed_api"].append("src/go/DoesNotExist.hx")
                    return

        self.assert_mutation_fails(mutate, "does not exist")

    def test_supported_with_markdown_as_evidence_fails_governance(self) -> None:
        def mutate(source: dict[str, object]) -> None:
            for cap in source["capabilities"]:
                if cap["status"] == "supported":
                    cap["runtime_evidence"] = ["docs/concurrency-contract.md"]
                    return

        self.assert_mutation_fails(mutate, "documentation file")

    def test_planned_without_follow_up_beads_fails_governance(self) -> None:
        def mutate(source: dict[str, object]) -> None:
            for cap in source["capabilities"]:
                if cap["status"] == "planned":
                    cap["follow_up_beads"] = []
                    return

        self.assert_mutation_fails(mutate, "follow_up_beads")

    def test_wired_into_release_contracts_and_package_scripts(self) -> None:
        runner = (REPO_ROOT / "test" / "run-release-contracts.py").read_text(encoding="utf-8")
        package_json = json.loads((REPO_ROOT / "package.json").read_text(encoding="utf-8"))
        self.assertIn("test/test_go_native_capability_matrix.py", runner)
        self.assertIn("compatibility:go-native:generate", package_json["scripts"])
        self.assertIn("compatibility:go-native:verify", package_json["scripts"])

    def test_stale_generated_artifacts_fail_check(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            tmp = Path(tmpdir)
            manifest_copy = tmp / "manifest.json"
            doc_copy = tmp / "matrix.md"
            manifest_copy.write_text('{"stale": true}\n', encoding="utf-8")
            doc_copy.write_text("# stale\n", encoding="utf-8")
            completed = run_generator(
                "--check",
                "--source",
                str(SOURCE),
                "--manifest",
                str(manifest_copy),
                "--matrix-doc",
                str(doc_copy),
            )
            self.assertNotEqual(completed.returncode, 0)
            self.assertIn("out of date", (completed.stdout + completed.stderr).lower())


if __name__ == "__main__":
    unittest.main()
