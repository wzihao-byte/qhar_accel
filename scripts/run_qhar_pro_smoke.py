"""Fast package smoke test for the Q-HAR-Accel Pro RC1 materials.

This does not train, quantize, synthesize, or run RTL simulation. It verifies
that the self-service package has the expected structure and that the committed
sample vector metadata is internally readable.
"""

from __future__ import annotations

import csv
import json
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[1]


REQUIRED_FILES = [
    "QUICKSTART.md",
    "PACKAGE_MANIFEST.md",
    "KNOWN_LIMITATIONS.md",
    "LICENSE_MATRIX.md",
    "COMMERCIAL_EVALUATION_LICENSE.md",
    "NOTICE.md",
    "docs/REPRODUCE_INT8.md",
    "docs/GOLDEN_VECTOR_FORMAT.md",
    "docs/RTL_INTERFACE.md",
    "docs/AXI_REGISTER_MAP.md",
    "docs/AXIS_DATA_FORMAT.md",
    "docs/ICARUS_REGRESSION.md",
    "docs/VIVADO_REPRODUCE.md",
    "docs/PPA_REPORT.md",
    "docs/FAQ.md",
    "scripts/run_int8_eval.ps1",
    "scripts/run_icarus_regression.ps1",
]


def main() -> int:
    failures: list[str] = []

    print("[Q-HAR-Accel] Running Pro RC1 package smoke test...")
    for rel in REQUIRED_FILES:
        _require_file(rel, failures)

    _check_hw_tcn_manifest(failures)
    _check_ppa_matrix(failures)
    _check_existing_runners(failures)

    if failures:
        print("")
        print("[FAIL] Package smoke test found issues:")
        for item in failures:
            print(f"  - {item}")
        return 1

    print("")
    print("[PASS] Q-HAR-Accel Pro RC1 package smoke test completed.")
    return 0


def _require_file(rel: str, failures: list[str]) -> None:
    path = REPO_ROOT / rel
    if path.is_file():
        print(f"[OK] {rel}")
    else:
        print(f"[FAIL] {rel} missing")
        failures.append(f"missing {rel}")


def _check_hw_tcn_manifest(failures: list[str]) -> None:
    manifest_path = REPO_ROOT / "tb" / "vectors" / "hw_tcn_csi" / "manifest.json"
    if not manifest_path.is_file():
        failures.append("missing tb/vectors/hw_tcn_csi/manifest.json")
        print("[FAIL] HWTcnCSI manifest missing")
        return

    data = json.loads(manifest_path.read_text(encoding="utf-8"))
    shape = data.get("tensor_shapes", {}).get("input_int8")
    samples = data.get("samples", [])
    if shape != [90, 250]:
        failures.append(f"unexpected input_int8 shape in manifest: {shape}")
        print(f"[FAIL] input_int8 shape: {shape}")
    else:
        print("[OK] HWTcnCSI input shape: [90, 250]")
    if len(samples) < 1:
        failures.append("manifest has no exported samples")
        print("[FAIL] no exported samples in HWTcnCSI manifest")
        return

    sample0 = samples[0].get("files", {})
    input_rel = sample0.get("input_int8")
    logits_rel = sample0.get("logits_int8")
    if input_rel:
        _check_line_count("tb/vectors/hw_tcn_csi/" + input_rel, 90 * 250, failures)
    if logits_rel:
        _check_line_count("tb/vectors/hw_tcn_csi/" + logits_rel, 7, failures)


def _check_line_count(rel: str, expected: int, failures: list[str]) -> None:
    path = REPO_ROOT / rel
    if not path.is_file():
        failures.append(f"missing vector file {rel}")
        print(f"[FAIL] vector file missing: {rel}")
        return
    with path.open("r", encoding="utf-8") as handle:
        count = sum(1 for line in handle if line.strip())
    if count == expected:
        print(f"[OK] {rel}: {count} values")
    else:
        failures.append(f"{rel} has {count} values, expected {expected}")
        print(f"[FAIL] {rel}: {count} values, expected {expected}")


def _check_ppa_matrix(failures: list[str]) -> None:
    csv_path = REPO_ROOT / "reports" / "synthesis" / "ppa_matrix.csv"
    md_path = REPO_ROOT / "reports" / "synthesis" / "ppa_matrix.md"
    if not csv_path.is_file():
        failures.append("missing reports/synthesis/ppa_matrix.csv")
        print("[FAIL] PPA matrix CSV missing")
        return
    rows = list(csv.DictReader(csv_path.open("r", encoding="utf-8")))
    by_tag = {row.get("tag"): row for row in rows}
    for tag in ("stage4_cost_35t", "stage4_cost_s25"):
        row = by_tag.get(tag)
        if not row:
            failures.append(f"missing PPA row {tag}")
            print(f"[FAIL] PPA row missing: {tag}")
        elif str(row.get("routed_clean", "")).lower() == "yes":
            print(f"[OK] {tag}: 50 MHz routed clean")
        else:
            failures.append(f"PPA row {tag} is not routed_clean=yes")
            print(f"[FAIL] {tag}: routed_clean={row.get('routed_clean')}")
    if md_path.is_file():
        print("[OK] PPA matrix Markdown present")


def _check_existing_runners(failures: list[str]) -> None:
    for rel in (
        "scripts/run_ut_har_hw_tcn_compare.ps1",
        "scripts/run_export_hw_tcn_vectors.ps1",
        "scripts/run_iverilog.ps1",
        "scripts/run_ppa_matrix.ps1",
    ):
        if (REPO_ROOT / rel).is_file():
            print(f"[OK] existing runner: {rel}")
        else:
            failures.append(f"missing existing runner {rel}")
            print(f"[FAIL] existing runner missing: {rel}")


if __name__ == "__main__":
    raise SystemExit(main())
