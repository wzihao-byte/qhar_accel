"""Aggregate the stage-4 HWTcnCSI Vivado PPA matrix.

Reads per-run reports produced by scripts/run_ppa_matrix.ps1 and writes the
four-row matrix requested by docs/code_execution_plan_v2.md.
"""

from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path
from typing import Any

from python.parse_vivado_reports import parse_timing, parse_utilization
from python.parse_vivado_power import parse_power


COLUMNS = [
    "tag",
    "profile",
    "part",
    "top",
    "clock_period_ns",
    "LUT",
    "FF",
    "DSP",
    "BRAM",
    "synth_WNS",
    "routed_WNS",
    "synth_dynamic_mw",
    "synth_static_mw",
    "routed_dynamic_mw",
    "routed_static_mw",
    "routed_io_mw",
    "routed_clock_mw",
    "routed_clean",
    "status",
    "report_dir",
]


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Aggregate HWTcnCSI PPA matrix reports.")
    parser.add_argument("--matrix_dir", default="reports/ppa_matrix")
    parser.add_argument("--out_csv", default="reports/synthesis/ppa_matrix.csv")
    parser.add_argument("--out_md", default="reports/synthesis/ppa_matrix.md")
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    root = Path(__file__).resolve().parents[1]
    matrix_dir = root / args.matrix_dir
    rows = [build_row(run_dir, root) for run_dir in sorted(matrix_dir.glob("stage4_*")) if run_dir.is_dir()]
    rows.sort(key=lambda row: (str(row["profile"]), str(row["part"])))

    out_csv = root / args.out_csv
    out_md = root / args.out_md
    out_csv.parent.mkdir(parents=True, exist_ok=True)
    write_csv(out_csv, rows)
    write_markdown(out_md, rows)
    print(f"Wrote {out_csv}")
    print(f"Wrote {out_md}")
    print(f"rows={len(rows)} routed_clean={sum(1 for row in rows if row['routed_clean'] == 'yes')}")


def build_row(run_dir: Path, root: Path) -> dict[str, Any]:
    meta = read_json(run_dir / "run_meta.json")
    synth_util = parse_utilization(run_dir / "utilization.rpt")
    synth_timing = parse_timing(run_dir / "timing_summary.rpt")
    routed_util = parse_utilization(run_dir / "utilization_routed.rpt")
    routed_timing = parse_timing(run_dir / "timing_summary_routed.rpt")
    synth_power = parse_power(run_dir / "power.rpt")
    routed_power = parse_power(run_dir / "power_routed.rpt")

    routed_wns = routed_timing.get("WNS")
    synth_wns = synth_timing.get("WNS")
    routed_clean = "yes" if isinstance(routed_wns, float) and routed_wns >= 0.0 else "no"

    util_source = routed_util if has_util(routed_util) else synth_util
    status = row_status(
        run_dir,
        meta,
        synth_util,
        synth_timing,
        routed_util,
        routed_timing,
        synth_power,
        routed_power,
    )

    return {
        "tag": meta.get("tag", run_dir.name),
        "profile": meta.get("profile", infer_profile(run_dir.name)),
        "part": meta.get("part", "N/A"),
        "top": meta.get("top", "N/A"),
        "clock_period_ns": fmt(meta.get("clock_period_ns", synth_timing.get("target_clock_period_ns"))),
        "LUT": util_source.get("LUT", "N/A"),
        "FF": util_source.get("FF", "N/A"),
        "DSP": util_source.get("DSP", "N/A"),
        "BRAM": util_source.get("BRAM", "N/A"),
        "synth_WNS": fmt(synth_wns),
        "routed_WNS": fmt(routed_wns),
        "synth_dynamic_mw": fmt(synth_power.get("dynamic_mw")),
        "synth_static_mw": fmt(synth_power.get("static_mw")),
        "routed_dynamic_mw": fmt(routed_power.get("dynamic_mw")),
        "routed_static_mw": fmt(routed_power.get("static_mw")),
        "routed_io_mw": fmt(routed_power.get("io_mw")),
        "routed_clock_mw": fmt(routed_power.get("clock_mw")),
        "routed_clean": routed_clean,
        "status": status,
        "report_dir": rel(run_dir, root),
    }


def row_status(
    run_dir: Path,
    meta: dict[str, Any],
    synth_util: dict[str, Any],
    synth_timing: dict[str, Any],
    routed_util: dict[str, Any],
    routed_timing: dict[str, Any],
    synth_power: dict[str, Any],
    routed_power: dict[str, Any],
) -> str:
    parts: list[str] = []
    synth_exit = meta.get("synth_exit_code")
    impl_exit = meta.get("impl_exit_code")
    if synth_exit not in (0, "0", None):
        parts.append(f"synth exit {synth_exit}")
    if impl_exit not in (0, "0", None):
        parts.append(f"impl exit {impl_exit}")
    for name in ("utilization.rpt", "timing_summary.rpt"):
        if not (run_dir / name).exists():
            parts.append(f"missing {name}")
    if not (run_dir / "utilization_routed.rpt").exists():
        parts.append("missing utilization_routed.rpt")
    if not (run_dir / "timing_summary_routed.rpt").exists():
        parts.append("missing timing_summary_routed.rpt")
    if not (run_dir / "power.rpt").exists():
        parts.append("missing power.rpt")
    if not (run_dir / "power_routed.rpt").exists():
        parts.append("missing power_routed.rpt")
    for label, parsed in (
        ("synth util", synth_util),
        ("synth timing", synth_timing),
        ("routed util", routed_util),
        ("routed timing", routed_timing),
        ("synth power", synth_power),
        ("routed power", routed_power),
    ):
        if parsed.get("parse_error"):
            parts.append(f"{label}: {parsed['parse_error']}")
    return "ok" if not parts else "; ".join(parts)


def has_util(parsed: dict[str, Any]) -> bool:
    return any(parsed.get(key) not in (None, "N/A") for key in ("LUT", "FF", "DSP", "BRAM"))


def read_json(path: Path) -> dict[str, Any]:
    if not path.exists():
        return {}
    return json.loads(path.read_text(encoding="utf-8-sig"))


def write_csv(path: Path, rows: list[dict[str, Any]]) -> None:
    with path.open("w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=COLUMNS)
        writer.writeheader()
        for row in rows:
            writer.writerow({column: row.get(column, "N/A") for column in COLUMNS})


def write_markdown(path: Path, rows: list[dict[str, Any]]) -> None:
    lines = [
        "# HWTcnCSI Stage 4 PPA Matrix",
        "",
        "Generated from `reports/ppa_matrix/stage4_*` Vivado reports.",
        "",
        "| " + " | ".join(COLUMNS) + " |",
        "| " + " | ".join("---" for _ in COLUMNS) + " |",
    ]
    for row in rows:
        lines.append("| " + " | ".join(md(row.get(column, "N/A")) for column in COLUMNS) + " |")
    lines.append("")
    path.write_text("\n".join(lines), encoding="utf-8", newline="\n")


def fmt(value: Any) -> Any:
    if value is None:
        return "N/A"
    if isinstance(value, float):
        return round(value, 4)
    return value


def md(value: Any) -> str:
    return str(value).replace("|", "\\|")


def rel(path: Path, root: Path) -> str:
    try:
        return str(path.relative_to(root))
    except ValueError:
        return str(path)


def infer_profile(tag: str) -> str:
    if "_perf_" in tag:
        return "PERF"
    if "_cost_" in tag:
        return "COST"
    return "N/A"


if __name__ == "__main__":
    main()
