#!/usr/bin/env python3

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from collections import Counter
from pathlib import Path
from typing import Any


REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_SOURCE = REPO_ROOT / "docs" / "go-native-capability-source.json"
DEFAULT_QA_MANIFEST = REPO_ROOT / "examples" / "qa-manifest.json"
DEFAULT_PACKAGE_JSON = REPO_ROOT / "package.json"
DEFAULT_MANIFEST = REPO_ROOT / "docs" / "go-native-capability-manifest.json"
DEFAULT_MATRIX_DOC = REPO_ROOT / "docs" / "go-native-capability-matrix.md"
GENERATED_BY = "scripts/compatibility/generate_go_native_matrix.py"

ALLOWED_STATUSES = {
    "supported",
    "partial",
    "planned",
    "excluded",
    "experimental",
}
STATUS_ORDER = ["supported", "partial", "experimental", "planned", "excluded"]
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
PRIORITY_ORDER = ["p0", "p1", "p2", "p3"]
ALLOWED_POLICY_AXES = {
    "native_authority",
    "native_specialization",
    "native_fallback",
    "strict_policy",
    "auto_planner",
    "runtime_packaging",
    "build_constraints",
}
BEAD_ID = re.compile(r"^haxe_go-[A-Za-z0-9_.-]+$")


class ContractError(Exception):
    pass


def display_path(path: Path) -> str:
    try:
        return path.resolve().relative_to(REPO_ROOT).as_posix()
    except ValueError:
        return path.as_posix()


def load_json(path: Path, label: str) -> dict[str, Any]:
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError as error:
        raise ContractError(f"{label} not found: {display_path(path)}") from error
    except json.JSONDecodeError as error:
        raise ContractError(f"{label} is not valid JSON: {display_path(path)}: {error}") from error
    if not isinstance(value, dict):
        raise ContractError(f"{label} must be a JSON object")
    return value


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def reject_unknown_fields(owner: dict[str, Any], allowed: set[str], label: str) -> None:
    unknown = sorted(set(owner) - allowed)
    if unknown:
        raise ContractError(f"{label} has unknown fields: {unknown}")


def require_object(owner: dict[str, Any], field: str, label: str) -> dict[str, Any]:
    value = owner.get(field)
    if not isinstance(value, dict):
        raise ContractError(f"{label} must declare object {field}")
    return value


def require_list(owner: dict[str, Any], field: str, label: str, allow_empty: bool = False) -> list[Any]:
    value = owner.get(field)
    if not isinstance(value, list) or (not allow_empty and not value):
        suffix = "an array" if allow_empty else "a non-empty array"
        raise ContractError(f"{label} must declare {field} as {suffix}")
    return value


def require_string(owner: dict[str, Any], field: str, label: str) -> str:
    value = owner.get(field)
    if not isinstance(value, str) or not value.strip():
        raise ContractError(f"{label} must declare non-empty string {field}")
    return value


def require_bool(owner: dict[str, Any], field: str, label: str) -> bool:
    value = owner.get(field)
    if not isinstance(value, bool):
        raise ContractError(f"{label} must declare boolean {field}")
    return value


def require_string_list(owner: dict[str, Any], field: str, label: str, allow_empty: bool = False) -> list[str]:
    values = require_list(owner, field, label, allow_empty=allow_empty)
    for value in values:
        if not isinstance(value, str) or not value.strip():
            raise ContractError(f"{label}.{field} contains an empty or non-string value")
    if len(set(values)) != len(values):
        raise ContractError(f"{label}.{field} contains duplicate entries")
    return values


def verify_repo_paths(paths: list[str], label: str) -> None:
    for raw in paths:
        if raw.startswith("/") or ".." in Path(raw).parts:
            raise ContractError(f"{label} must use repository-relative path, got {raw!r}")
        resolved = REPO_ROOT / raw
        if not resolved.exists():
            raise ContractError(f"{label} references path that does not exist: {raw}")


def validate_source(
    source: dict[str, Any],
    qa_manifest: dict[str, Any],
    package_json: dict[str, Any],
) -> tuple[list[dict[str, Any]], list[dict[str, Any]], list[dict[str, Any]]]:
    reject_unknown_fields(
        source,
        {
            "schema_version",
            "manifest_schema_version",
            "as_of",
            "authority_boundary",
            "statuses",
            "domains",
            "capabilities",
            "canonical_examples",
        },
        "go-native capability source",
    )
    if source.get("schema_version") != 1:
        raise ContractError("go-native capability source schema_version must be 1")
    if source.get("manifest_schema_version") != 1:
        raise ContractError("go-native capability source manifest_schema_version must be 1")
    require_string(source, "as_of", "go-native capability source")

    boundary = require_object(source, "authority_boundary", "go-native capability source")
    reject_unknown_fields(
        boundary,
        {
            "release_scope_authority",
            "policy_preset_authority",
            "summary",
            "coverage_rule",
        },
        "authority_boundary",
    )
    release_authority = require_string(boundary, "release_scope_authority", "authority_boundary")
    policy_authority = require_string(boundary, "policy_preset_authority", "authority_boundary")
    require_string(boundary, "summary", "authority_boundary")
    require_string(boundary, "coverage_rule", "authority_boundary")
    if release_authority != "docs/compatibility-support-manifest.json":
        raise ContractError(
            "authority_boundary.release_scope_authority must be 'docs/compatibility-support-manifest.json'"
        )
    verify_repo_paths([release_authority, policy_authority], "authority_boundary")

    statuses = require_object(source, "statuses", "go-native capability source")
    if set(statuses) != ALLOWED_STATUSES:
        missing = sorted(ALLOWED_STATUSES - set(statuses))
        unknown = sorted(set(statuses) - ALLOWED_STATUSES)
        raise ContractError(f"statuses must be closed; missing={missing}, unknown={unknown}")
    for status_name, spec in statuses.items():
        if not isinstance(spec, dict):
            raise ContractError(f"status {status_name!r} must be an object")
        reject_unknown_fields(spec, {"meaning", "requires_full_evidence"}, f"status {status_name!r}")
        require_string(spec, "meaning", f"status {status_name!r}")
        req_full = require_bool(spec, "requires_full_evidence", f"status {status_name!r}")
        if req_full != (status_name == "supported"):
            raise ContractError(f"status {status_name!r} has inconsistent requires_full_evidence")

    domains = require_list(source, "domains", "go-native capability source")
    domain_ids: list[str] = []
    for entry in domains:
        if not isinstance(entry, dict):
            raise ContractError("each domain must be an object")
        reject_unknown_fields(entry, {"id", "title", "summary"}, "domain")
        dom_id = require_string(entry, "id", "domain")
        require_string(entry, "title", f"domain {dom_id}")
        require_string(entry, "summary", f"domain {dom_id}")
        if dom_id in domain_ids:
            raise ContractError(f"duplicate domain id: {dom_id}")
        domain_ids.append(dom_id)
    if set(domain_ids) != REQUIRED_DOMAINS:
        missing = sorted(REQUIRED_DOMAINS - set(domain_ids))
        unknown = sorted(set(domain_ids) - REQUIRED_DOMAINS)
        raise ContractError(
            f"domains must cover all 9 required Go-native areas; missing={missing}, unknown={unknown}"
        )

    package_scripts = package_json.get("scripts", {})
    if not isinstance(package_scripts, dict):
        raise ContractError("package.json scripts must be an object")

    raw_capabilities = require_list(source, "capabilities", "go-native capability source")
    capabilities_by_id: dict[str, dict[str, Any]] = {}
    covered_domains: set[str] = set()
    for cap in raw_capabilities:
        if not isinstance(cap, dict):
            raise ContractError("each capability must be an object")
        reject_unknown_fields(
            cap,
            {
                "id",
                "domain",
                "title",
                "go_concept",
                "status",
                "priority",
                "summary",
                "typed_api",
                "generated_shape_tests",
                "runtime_evidence",
                "negative_evidence",
                "npm_scripts",
                "profile_authority",
                "gaps",
                "follow_up_beads",
            },
            "capability",
        )
        cap_id = require_string(cap, "id", "capability")
        if cap_id in capabilities_by_id:
            raise ContractError(f"duplicate capability id: {cap_id}")
        domain = require_string(cap, "domain", f"capability {cap_id}")
        if domain not in REQUIRED_DOMAINS:
            raise ContractError(f"capability {cap_id} references unknown domain: {domain!r}")
        covered_domains.add(domain)

        require_string(cap, "title", f"capability {cap_id}")
        require_string(cap, "go_concept", f"capability {cap_id}")
        status = require_string(cap, "status", f"capability {cap_id}")
        if status not in ALLOWED_STATUSES:
            raise ContractError(f"capability {cap_id} has unknown status: {status!r}")
        priority = require_string(cap, "priority", f"capability {cap_id}")
        if priority not in ALLOWED_PRIORITIES:
            raise ContractError(f"capability {cap_id} has unknown priority: {priority!r}")
        require_string(cap, "summary", f"capability {cap_id}")

        typed_api = require_string_list(cap, "typed_api", f"capability {cap_id}", allow_empty=True)
        shape_tests = require_string_list(
            cap, "generated_shape_tests", f"capability {cap_id}", allow_empty=True
        )
        runtime_ev = require_string_list(cap, "runtime_evidence", f"capability {cap_id}", allow_empty=True)
        negative_ev = require_string_list(cap, "negative_evidence", f"capability {cap_id}", allow_empty=True)
        npm_scripts = require_string_list(cap, "npm_scripts", f"capability {cap_id}", allow_empty=True)
        gaps = require_string_list(cap, "gaps", f"capability {cap_id}", allow_empty=True)
        beads = require_string_list(cap, "follow_up_beads", f"capability {cap_id}", allow_empty=True)

        verify_repo_paths(typed_api, f"capability {cap_id}.typed_api")
        verify_repo_paths(shape_tests, f"capability {cap_id}.generated_shape_tests")
        verify_repo_paths(runtime_ev, f"capability {cap_id}.runtime_evidence")
        verify_repo_paths(negative_ev, f"capability {cap_id}.negative_evidence")

        for script in npm_scripts:
            if script not in package_scripts:
                raise ContractError(f"capability {cap_id}.npm_scripts references unknown script: {script!r}")
        for bead in beads:
            if not BEAD_ID.match(bead):
                raise ContractError(f"capability {cap_id}.follow_up_beads has invalid bead id: {bead!r}")

        authority = require_object(cap, "profile_authority", f"capability {cap_id}")
        reject_unknown_fields(
            authority,
            {
                "source_boundary",
                "portable_default_behavior",
                "metal_compatibility_behavior",
                "policy_axes",
                "release_scope_disposition",
            },
            f"capability {cap_id}.profile_authority",
        )
        require_string(authority, "source_boundary", f"capability {cap_id}.profile_authority")
        require_string(authority, "portable_default_behavior", f"capability {cap_id}.profile_authority")
        require_string(authority, "metal_compatibility_behavior", f"capability {cap_id}.profile_authority")
        axes = require_string_list(authority, "policy_axes", f"capability {cap_id}.profile_authority")
        unknown_axes = sorted(set(axes) - ALLOWED_POLICY_AXES)
        if unknown_axes:
            raise ContractError(f"capability {cap_id}.profile_authority has unknown policy_axes: {unknown_axes}")
        require_string(authority, "release_scope_disposition", f"capability {cap_id}.profile_authority")

        if status == "supported":
            if not typed_api:
                raise ContractError(f"supported capability {cap_id} must declare non-empty typed_api")
            if not shape_tests:
                raise ContractError(
                    f"supported capability {cap_id} must declare non-empty generated_shape_tests"
                )
            if not runtime_ev and not negative_ev:
                raise ContractError(
                    f"supported capability {cap_id} must declare non-empty runtime_evidence or negative_evidence"
                )
            for field_name, field_paths in (
                ("typed_api", typed_api),
                ("generated_shape_tests", shape_tests),
                ("runtime_evidence", runtime_ev),
                ("negative_evidence", negative_ev),
            ):
                for raw_path in field_paths:
                    if raw_path.endswith(".md"):
                        raise ContractError(
                            f"supported capability {cap_id}.{field_name} cannot use documentation file as evidence: {raw_path}"
                        )
        if status in {"partial", "experimental", "planned", "excluded"} and not gaps:
            raise ContractError(f"{status} capability {cap_id} must declare non-empty gaps explaining why")
        if status in {"partial", "experimental", "planned"} and not beads:
            raise ContractError(
                f"{status} capability {cap_id} must declare non-empty follow_up_beads for roadmap tracking"
            )

        capabilities_by_id[cap_id] = cap

    missing_domain_caps = sorted(REQUIRED_DOMAINS - covered_domains)
    if missing_domain_caps:
        raise ContractError(f"every domain must have at least one capability; missing={missing_domain_caps}")

    qa_examples = qa_manifest.get("examples", [])
    if not isinstance(qa_examples, list):
        raise ContractError("examples/qa-manifest.json must declare examples array")
    qa_native_examples: dict[str, dict[str, Any]] = {}
    for ex in qa_examples:
        if not isinstance(ex, dict):
            continue
        lanes = ex.get("lanes", {})
        if isinstance(lanes, dict) and any(
            isinstance(lane, dict) and "go-native-metal" in lane.get("productSurfaces", [])
            for lane in lanes.values()
        ):
            qa_native_examples[ex["id"]] = ex

    canonical_examples = require_list(source, "canonical_examples", "go-native capability source")
    seen_examples: set[str] = set()
    for entry in canonical_examples:
        if not isinstance(entry, dict):
            raise ContractError("each canonical_examples entry must be an object")
        reject_unknown_fields(
            entry,
            {"example_id", "tier", "lanes", "capability_ids", "alignment_note"},
            "canonical_examples",
        )
        ex_id = require_string(entry, "example_id", "canonical_examples")
        if ex_id in seen_examples:
            raise ContractError(f"duplicate canonical example id: {ex_id}")
        seen_examples.add(ex_id)
        if ex_id not in qa_native_examples:
            raise ContractError(f"canonical_examples references non-go-native example: {ex_id!r}")
        qa_ex = qa_native_examples[ex_id]
        tier = require_string(entry, "tier", f"canonical_examples.{ex_id}")
        if tier != qa_ex.get("tier"):
            raise ContractError(
                f"canonical_examples.{ex_id}.tier={tier!r} does not match qa-manifest tier {qa_ex.get('tier')!r}"
            )
        lanes = require_string_list(entry, "lanes", f"canonical_examples.{ex_id}")
        for lane in lanes:
            if lane not in qa_ex.get("lanes", {}):
                raise ContractError(f"canonical_examples.{ex_id} references unknown lane: {lane!r}")
        cap_ids = require_string_list(entry, "capability_ids", f"canonical_examples.{ex_id}")
        for cap_id in cap_ids:
            if cap_id not in capabilities_by_id:
                raise ContractError(f"canonical_examples.{ex_id} references unknown capability: {cap_id!r}")
            cap_priority = capabilities_by_id[cap_id]["priority"]
            if cap_priority not in {"p0", "p1"}:
                raise ContractError(
                    f"canonical_examples.{ex_id} maps capability {cap_id!r} with priority {cap_priority!r}; "
                    "canonical example capabilities must carry priority p0 or p1"
                )
        require_string(entry, "alignment_note", f"canonical_examples.{ex_id}")

    if seen_examples != set(qa_native_examples):
        missing = sorted(set(qa_native_examples) - seen_examples)
        extra = sorted(seen_examples - set(qa_native_examples))
        raise ContractError(
            f"canonical_examples must match go-native-metal examples in examples/qa-manifest.json; "
            f"missing={missing}, extra={extra}"
        )

    return domains, raw_capabilities, canonical_examples


def build_manifest(
    source: dict[str, Any],
    source_path: Path,
    qa_path: Path,
    domains: list[dict[str, Any]],
    capabilities: list[dict[str, Any]],
    canonical_examples: list[dict[str, Any]],
) -> dict[str, Any]:
    status_counts = Counter(cap["status"] for cap in capabilities)
    domain_counts = Counter(cap["domain"] for cap in capabilities)
    priority_counts = Counter(cap["priority"] for cap in capabilities)

    return {
        "schema_version": source["manifest_schema_version"],
        "kind": "haxe.go-go-native-capability-manifest",
        "generated_by": GENERATED_BY,
        "source": display_path(source_path),
        "source_sha256": sha256(source_path),
        "qa_manifest": display_path(qa_path),
        "qa_manifest_sha256": sha256(qa_path),
        "as_of": source["as_of"],
        "authority_boundary": source["authority_boundary"],
        "statuses": source["statuses"],
        "summary": {
            "total_capabilities": len(capabilities),
            "by_status": {status: status_counts.get(status, 0) for status in STATUS_ORDER},
            "by_domain": {dom["id"]: domain_counts.get(dom["id"], 0) for dom in domains},
            "by_priority": {prio: priority_counts.get(prio, 0) for prio in PRIORITY_ORDER},
            "canonical_example_count": len(canonical_examples),
        },
        "domains": domains,
        "capabilities": capabilities,
        "canonical_examples": canonical_examples,
    }


def render_code_list(items: list[str], empty: str = "—") -> str:
    if not items:
        return empty
    return ", ".join(f"`{item}`" for item in items)


def escape_cell(text: str) -> str:
    return text.replace("|", "\\|").replace("\n", " ")


def render_markdown(manifest: dict[str, Any]) -> str:
    lines: list[str] = [
        "<!-- GENERATED FILE: DO NOT EDIT DIRECTLY. -->",
        f"<!-- Source: {manifest['source']} | Generator: {manifest['generated_by']} -->",
        "",
        "# Go-Native Capability Matrix",
        "",
        "This document is the authoritative, machine-generated map of Go language, runtime, standard-library, tooling, and interop support in `haxe.go`.",
        "",
        "## Authority Boundary",
        "",
        f"- **Release-scope authority:** [compatibility-support-matrix.md](compatibility-support-matrix.md) (`{manifest['authority_boundary']['release_scope_authority']}`)",
        f"- **Native policy presets:** [native-policy-presets.md](native-policy-presets.md) (`{manifest['authority_boundary']['policy_preset_authority']}`)",
        f"- **Boundary rule:** {manifest['authority_boundary']['summary']}",
        f"- **Coverage rule:** {manifest['authority_boundary']['coverage_rule']}",
        f"- **As of:** `{manifest['as_of']}`",
        "",
        "## Status Vocabulary",
        "",
        "| Status | Meaning | Full Evidence Required |",
        "| --- | --- | --- |",
    ]
    for status in STATUS_ORDER:
        spec = manifest["statuses"][status]
        req = "Yes (`typed_api` + `generated_shape_tests` + runtime/negative + `profile_authority`)" if spec["requires_full_evidence"] else "No (gaps/tracking required where applicable)"
        lines.append(f"| `{status}` | {escape_cell(spec['meaning'])} | {req} |")

    summary = manifest["summary"]
    lines.extend(
        [
            "",
            "## Summary Counts",
            "",
            f"Total tracked Go-native capabilities: **{summary['total_capabilities']}** across **{len(manifest['domains'])}** domains and **{summary['canonical_example_count']}** canonical Go-native examples.",
            "",
            "| Status | Count |",
            "| --- | ---: |",
        ]
    )
    for status in STATUS_ORDER:
        lines.append(f"| `{status}` | {summary['by_status'][status]} |")

    lines.extend(
        [
            "",
            "| Domain | Capabilities |",
            "| --- | ---: |",
        ]
    )
    for dom in manifest["domains"]:
        lines.append(f"| `{dom['id']}` — {escape_cell(dom['title'])} | {summary['by_domain'][dom['id']]} |")

    caps_by_domain: dict[str, list[dict[str, Any]]] = {dom["id"]: [] for dom in manifest["domains"]}
    for cap in manifest["capabilities"]:
        caps_by_domain[cap["domain"]].append(cap)

    lines.extend(["", "## Capabilities by Domain"])
    for dom in manifest["domains"]:
        lines.extend(
            [
                "",
                f"### {dom['title']} (`{dom['id']}`)",
                "",
                dom["summary"],
                "",
                "| ID | Go Concept | Status | Priority | Typed API | Shape Tests | Runtime / Negative Evidence | Profile Authority |",
                "| --- | --- | --- | --- | --- | --- | --- | --- |",
            ]
        )
        for cap in caps_by_domain[dom["id"]]:
            rt_neg = [*cap["runtime_evidence"], *cap["negative_evidence"]]
            auth = cap["profile_authority"]
            auth_summary = (
                f"{auth['source_boundary']}; axes: {', '.join(auth['policy_axes'])}; "
                f"release: {auth['release_scope_disposition']}"
            )
            lines.append(
                "| "
                + " | ".join(
                    [
                        f"`{cap['id']}`",
                        escape_cell(cap["go_concept"]),
                        f"`{cap['status']}`",
                        f"`{cap['priority']}`",
                        render_code_list(cap["typed_api"]),
                        render_code_list(cap["generated_shape_tests"]),
                        render_code_list(rt_neg),
                        escape_cell(auth_summary),
                    ]
                )
                + " |"
            )

    lines.extend(
        [
            "",
            "## Gaps and Follow-Up Tracking",
            "",
            "Every `partial`, `planned`, `experimental`, and `excluded` capability states its explicit semantic gap and any tracked Beads follow-up work.",
            "",
            "| ID | Status | Priority | Gaps / Boundaries | Follow-Up Beads |",
            "| --- | --- | --- | --- | --- |",
        ]
    )
    for cap in manifest["capabilities"]:
        if cap["status"] == "supported" and not cap["gaps"] and not cap["follow_up_beads"]:
            continue
        gap_text = "; ".join(cap["gaps"]) if cap["gaps"] else "—"
        lines.append(
            f"| `{cap['id']}` | `{cap['status']}` | `{cap['priority']}` | {escape_cell(gap_text)} | {render_code_list(cap['follow_up_beads'])} |"
        )

    lines.extend(
        [
            "",
            "## Canonical Examples Alignment",
            "",
            "Every example declaring the `go-native-metal` surface in `examples/qa-manifest.json` maps to `p0` or `p1` capabilities in this matrix.",
            "",
            "| Example | Tier | Lanes | Capabilities | Alignment |",
            "| --- | --- | --- | --- | --- |",
        ]
    )
    for entry in manifest["canonical_examples"]:
        lines.append(
            "| "
            + " | ".join(
                [
                    f"`examples/{entry['example_id']}`",
                    f"`{entry['tier']}`",
                    render_code_list(entry["lanes"]),
                    render_code_list(entry["capability_ids"]),
                    escape_cell(entry["alignment_note"]),
                ]
            )
            + " |"
        )

    lines.extend(
        [
            "",
            "## Regenerating and Checking",
            "",
            "```bash",
            "npm run compatibility:go-native:generate",
            "npm run compatibility:go-native:verify",
            "python3 test/test_go_native_capability_matrix.py",
            "```",
            "",
        ]
    )
    return "\n".join(lines)


def check_or_write(path: Path, expected: str, check: bool) -> list[str]:
    if check:
        if not path.exists():
            return [f"{display_path(path)} is missing (out of date)"]
        actual = path.read_text(encoding="utf-8")
        if actual != expected:
            return [f"{display_path(path)} is out of date; run {GENERATED_BY}"]
        return []
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(expected, encoding="utf-8")
    return []


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Validate and generate the Go-native capability matrix.")
    parser.add_argument("--check", action="store_true", help="Fail if generated artifacts are out of date.")
    parser.add_argument("--source", type=Path, default=DEFAULT_SOURCE)
    parser.add_argument("--qa-manifest", type=Path, default=DEFAULT_QA_MANIFEST)
    parser.add_argument("--package-json", type=Path, default=DEFAULT_PACKAGE_JSON)
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST)
    parser.add_argument("--matrix-doc", type=Path, default=DEFAULT_MATRIX_DOC)
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv or sys.argv[1:])
    try:
        source = load_json(args.source, "go-native capability source")
        qa_manifest = load_json(args.qa_manifest, "examples QA manifest")
        package_json = load_json(args.package_json, "package.json")
        domains, capabilities, canonical_examples = validate_source(source, qa_manifest, package_json)
        manifest = build_manifest(
            source,
            args.source,
            args.qa_manifest,
            domains,
            capabilities,
            canonical_examples,
        )
        manifest_text = json.dumps(manifest, indent=2) + "\n"
        markdown_text = render_markdown(manifest)

        drift = []
        drift.extend(check_or_write(args.manifest, manifest_text, args.check))
        drift.extend(check_or_write(args.matrix_doc, markdown_text, args.check))
        if drift:
            for line in drift:
                print(f"ERROR: {line}", file=sys.stderr)
            return 1
        mode = "verified" if args.check else "generated"
        print(
            f"go-native capability matrix {mode}: "
            f"{manifest['summary']['total_capabilities']} capabilities across {len(domains)} domains"
        )
        return 0
    except ContractError as error:
        print(f"CONTRACT ERROR: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
