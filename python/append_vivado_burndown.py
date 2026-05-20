"""Append Vivado utilization/timing data to the cost-down burn-down table."""

from __future__ import annotations

import argparse
import csv
import json
from datetime import datetime
from pathlib import Path
from typing import Any

from python.parse_vivado_reports import parse_timing, parse_utilization


COLUMNS = [
    "stage",
    "flow",
    "profile",
    "part",
    "top",
    "LUT",
    "FF",
    "DSP",
    "BRAM",
    "WNS",
    "target_clock_period_ns",
    "estimated_fmax_mhz",
    "fit",
    "status",
    "report_dir",
    "updated_at",
]


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Append one Vivado report row to reports/util_history.csv."
    )
    parser.add_argument("--stage", required=True, help="Milestone name, e.g. B4-current.")
    parser.add_argument("--flow", choices=("synth", "impl"), required=True)
    parser.add_argument("--profile", choices=("PERF", "COST", "COST_MIN"), required=True)
    parser.add_argument("--part", required=True)
    parser.add_argument("--top", default="qhar_tiny_int8_top_mc_impl")
    parser.add_argument("--report_dir", required=True)
    parser.add_argument("--history_csv", default="reports/util_history.csv")
    parser.add_argument("--history_md", default="reports/util_history.md")
    parser.add_argument(
        "--append",
        action="store_true",
        help="Append duplicate stage/flow/profile/part/top rows instead of replacing them.",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    project = Path(__file__).resolve().parents[1]
    report_dir = (project / args.report_dir).resolve()
    history_csv = (project / args.history_csv).resolve()
    history_md = (project / args.history_md).resolve()

    row = build_row(args, report_dir)
    rows = read_rows(history_csv)
    if not args.append:
        rows = [existing for existing in rows if not same_key(existing, row)]
    rows.append(row)
    rows.sort(key=lambda item: key_tuple(item))

    history_csv.parent.mkdir(parents=True, exist_ok=True)
    write_csv(history_csv, rows)
    write_markdown(history_md, rows)
    print(f"Wrote {history_csv}")
    print(f"Wrote {history_md}")
    print(f"{row['stage']} {row['flow']} {row['profile']} {row['part']} status={row['status']}")


def build_row(args: argparse.Namespace, report_dir: Path) -> dict[str, Any]:
    util_name = "utilization_routed.rpt" if args.flow == "impl" else "utilization.rpt"
    timing_name = "timing_summary_routed.rpt" if args.flow == "impl" else "timing_summary.rpt"
    util_path = report_dir / util_name
    timing_path = report_dir / timing_name

    util = parse_utilization(util_path)
    timing = parse_timing(timing_path)

    wns = timing.get("WNS")
    target_period = timing.get("target_clock_period_ns")
    estimated_fmax = "N/A"
    if (
        isinstance(wns, float)
        and isinstance(target_period, float)
        and (target_period - wns) > 0.0
    ):
        estimated_fmax = round(1000.0 / (target_period - wns), 3)

    status_parts: list[str] = []
    if not util_path.exists():
        status_parts.append(f"missing {util_name}")
    if not timing_path.exists():
        status_parts.append(f"missing {timing_name}")
    if util.get("parse_error"):
        status_parts.append(f"util parse error: {util['parse_error']}")
    if timing.get("parse_error"):
        status_parts.append(f"timing parse error: {timing['parse_error']}")
    if timing_path.exists() and wns is None:
        status_parts.append("timing WNS unavailable")
    status = "ok" if not status_parts else "; ".join(status_parts)

    fit = "N/A"
    if isinstance(wns, float):
        fit = "yes" if wns >= 0.0 else "no"

    return {
        "stage": args.stage,
        "flow": args.flow,
        "profile": args.profile,
        "part": args.part,
        "top": args.top,
        "LUT": util.get("LUT", "N/A"),
        "FF": util.get("FF", "N/A"),
        "DSP": util.get("DSP", "N/A"),
        "BRAM": util.get("BRAM", "N/A"),
        "WNS": fmt_float(wns),
        "target_clock_period_ns": fmt_float(target_period),
        "estimated_fmax_mhz": estimated_fmax,
        "fit": fit,
        "status": status,
        "report_dir": str(report_dir.relative_to(Path.cwd())) if report_dir.is_relative_to(Path.cwd()) else str(report_dir),
        "updated_at": datetime.now().isoformat(timespec="seconds"),
    }


def read_rows(path: Path) -> list[dict[str, Any]]:
    if not path.exists():
        return []
    with path.open("r", encoding="utf-8", newline="") as f:
        reader = csv.DictReader(f)
        rows = []
        for row in reader:
            normalized = {column: row.get(column, "N/A") for column in COLUMNS}
            if not all(normalized.get(column) for column in ("stage", "flow", "profile", "part", "top")):
                continue
            rows.append(normalized)
        return rows


def write_csv(path: Path, rows: list[dict[str, Any]]) -> None:
    with path.open("w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=COLUMNS)
        writer.writeheader()
        for row in rows:
            writer.writerow({column: row.get(column, "N/A") for column in COLUMNS})


def write_markdown(path: Path, rows: list[dict[str, Any]]) -> None:
    lines = [
        "# Vivado Resource Burn-down",
        "",
        "This table is generated from Vivado utilization and timing reports.",
        "Rows with the same stage/flow/profile/part/top are replaced by default.",
        "",
        "| " + " | ".join(COLUMNS) + " |",
        "| " + " | ".join("---" for _ in COLUMNS) + " |",
    ]
    for row in rows:
        lines.append("| " + " | ".join(md(row.get(column, "N/A")) for column in COLUMNS) + " |")
    lines.append("")
    path.write_text("\n".join(lines), encoding="utf-8", newline="\n")


def same_key(left: dict[str, Any], right: dict[str, Any]) -> bool:
    return key_tuple(left) == key_tuple(right)


def key_tuple(row: dict[str, Any]) -> tuple[str, str, str, str, str]:
    return (
        str(row.get("stage", "")),
        str(row.get("flow", "")),
        str(row.get("profile", "")),
        str(row.get("part", "")),
        str(row.get("top", "")),
    )


def fmt_float(value: Any) -> Any:
    if value is None:
        return "N/A"
    if isinstance(value, float):
        return round(value, 4)
    return value


def md(value: Any) -> str:
    text = str(value) if value is not None else ""
    return text.replace("|", "\\|")


if __name__ == "__main__":
    main()
