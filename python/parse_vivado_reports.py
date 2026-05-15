"""Parse Vivado utilization and timing-summary reports into CSV/Markdown/JSON.

The script is defensive: missing reports do not raise, and parse failures are
recorded as ``N/A`` with a status field instead of crashing. The output files
are always created so downstream documentation and CI can rely on consistent
paths even before Vivado has been executed.
"""

from __future__ import annotations

import argparse
import csv
import json
import re
from pathlib import Path
from typing import Any


COLUMNS = [
    "top",
    "LUT",
    "FF",
    "DSP",
    "BRAM",
    "WNS",
    "target_clock_period_ns",
    "estimated_fmax_mhz",
    "status",
]


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Parse Vivado synthesis reports.")
    parser.add_argument(
        "--report_dir",
        type=str,
        default="reports/synthesis",
        help="Directory containing utilization.rpt and timing_summary.rpt.",
    )
    parser.add_argument("--top", type=str, default="qhar_tiny_int8_top", help="Top module name.")
    parser.add_argument(
        "--model",
        type=str,
        default="",
        help=(
            "Optional logical model id (e.g. hw_tcn_csi, qhar_tiny_int8). When set, an "
            "extra per-run report stem like 'hw_tcn_csi_seq_cost_35t.{md,csv,json}' is "
            "produced alongside the always-written synthesis_summary.* files."
        ),
    )
    parser.add_argument(
        "--profile",
        type=str,
        default="",
        help="Synthesis profile id (PERF/COST/COST_MIN); embedded into the per-run stem.",
    )
    parser.add_argument(
        "--part",
        type=str,
        default="",
        help="Vivado part string (e.g. xc7a35tcpg236-1); embedded into the per-run stem.",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    project = Path(__file__).resolve().parents[1]
    report_dir = (project / args.report_dir).resolve()
    report_dir.mkdir(parents=True, exist_ok=True)

    util_path   = report_dir / "utilization.rpt"
    timing_path = report_dir / "timing_summary.rpt"

    util_data   = parse_utilization(util_path)
    timing_data = parse_timing(timing_path)

    target_period_ns: float | None = timing_data.get("target_clock_period_ns")
    wns: float | None = timing_data.get("WNS")
    estimated_fmax: float | str = "N/A"
    if (
        target_period_ns is not None
        and wns is not None
        and (target_period_ns - wns) > 0.0
    ):
        estimated_fmax = round(1000.0 / (target_period_ns - wns), 3)

    missing_util = not util_path.exists()
    missing_timing = not timing_path.exists()
    status_parts: list[str] = []
    if missing_util:
        status_parts.append("missing utilization.rpt")
    if missing_timing:
        status_parts.append("missing timing_summary.rpt")
    if util_data.get("parse_error"):
        status_parts.append(f"utilization parse error: {util_data['parse_error']}")
    if timing_data.get("parse_error"):
        status_parts.append(f"timing parse error: {timing_data['parse_error']}")
    if timing_path.exists() and wns is None:
        status_parts.append("timing WNS unavailable")
    if util_path.exists() and _looks_trivial_utilization(util_data):
        status_parts.append(
            "trivial synthesized netlist; datapath likely optimized away or not externally observable"
        )
    status = (
        "missing reports"
        if missing_util and missing_timing
        else ("ok" if not status_parts else "; ".join(status_parts))
    )

    row = {
        "top": args.top,
        "LUT":  util_data.get("LUT",  "N/A"),
        "FF":   util_data.get("FF",   "N/A"),
        "DSP":  util_data.get("DSP",  "N/A"),
        "BRAM": util_data.get("BRAM", "N/A"),
        "WNS":  _fmt_float(wns),
        "target_clock_period_ns": _fmt_float(target_period_ns),
        "estimated_fmax_mhz": estimated_fmax if estimated_fmax != "N/A" else "N/A",
        "status": status,
    }

    payload = {
        "top": args.top,
        "model": args.model or None,
        "profile": args.profile or None,
        "part": args.part or None,
        "report_dir": str(report_dir),
        "utilization_report": str(util_path),
        "timing_report": str(timing_path),
        "utilization_present": util_path.exists(),
        "timing_present": timing_path.exists(),
        "parsed": {
            "LUT":  util_data.get("LUT",  None),
            "FF":   util_data.get("FF",   None),
            "DSP":  util_data.get("DSP",  None),
            "BRAM": util_data.get("BRAM", None),
            "WNS":  wns,
            "target_clock_period_ns": target_period_ns,
            "estimated_fmax_mhz": estimated_fmax if estimated_fmax != "N/A" else None,
        },
        "row": row,
        "status": status,
    }

    write_csv(report_dir / "synthesis_summary.csv", [row])
    write_markdown(report_dir / "synthesis_summary.md", [row])
    write_json(report_dir / "synthesis_summary.json", payload)

    print(f"Wrote {report_dir / 'synthesis_summary.csv'}")
    print(f"Wrote {report_dir / 'synthesis_summary.md'}")
    print(f"Wrote {report_dir / 'synthesis_summary.json'}")

    stem = _compose_stem(args.model, args.top, args.profile, args.part)
    if stem:
        write_csv(report_dir / f"{stem}.csv", [row])
        write_markdown(report_dir / f"{stem}.md", [row])
        write_json(report_dir / f"{stem}.json", payload)
        print(f"Wrote {report_dir / (stem + '.csv')}")
        print(f"Wrote {report_dir / (stem + '.md')}")
        print(f"Wrote {report_dir / (stem + '.json')}")

    print(f"status: {status}")


def parse_utilization(path: Path) -> dict[str, Any]:
    """Pull LUT/FF/DSP/BRAM "Used" counts from a Vivado utilization report."""

    if not path.exists():
        return {}
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError as exc:
        return {"parse_error": f"could not read: {exc}"}

    out: dict[str, Any] = {}
    out["LUT"]  = _row_used(text, [r"^\| Slice LUTs", r"^\| LUT as Logic", r"^\| CLB LUTs"])
    out["FF"]   = _row_used(text, [r"^\| Slice Registers", r"^\| Register as Flip Flop", r"^\| CLB Registers"])
    out["DSP"]  = _row_used(text, [r"^\| DSPs"])
    out["BRAM"] = _row_used(text, [r"^\| Block RAM Tile", r"^\| Block RAM/FIFO"])
    if all(value == "N/A" for value in (out["LUT"], out["FF"], out["DSP"], out["BRAM"])):
        out["parse_error"] = "no recognizable rows"
    return out


def _row_used(text: str, patterns: list[str]) -> str:
    """Return the second numeric column ("Used") for the first matching row."""

    for pattern in patterns:
        for line in text.splitlines():
            if re.match(pattern, line):
                # Vivado utilization rows look like:
                # | Slice LUTs   | 1234 | 0 | 0 | 53200 | 2.32 |
                cells = [cell.strip() for cell in line.split("|")]
                cells = [cell for cell in cells if cell != ""]
                # cells[0] = label, cells[1] = used
                if len(cells) >= 2:
                    used = cells[1]
                    if used.replace(",", "").replace(".", "").isdigit():
                        return used
    return "N/A"


def parse_timing(path: Path) -> dict[str, Any]:
    """Extract WNS and the assumed target clock period from the timing summary."""

    if not path.exists():
        return {}
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError as exc:
        return {"parse_error": f"could not read: {exc}"}

    out: dict[str, Any] = {}

    wns = _scan_wns(text)
    if wns is not None:
        out["WNS"] = wns

    target = _scan_target_period(text)
    if target is not None:
        out["target_clock_period_ns"] = target

    if not out:
        out["parse_error"] = "no WNS or clock period found"
    return out


def _scan_wns(text: str) -> float | None:
    # Vivado timing summary usually has a table headed by "WNS(ns)" followed
    # by a separator line and a row whose first numeric cell is WNS.
    lines = text.splitlines()
    for idx, line in enumerate(lines):
        if "WNS(ns)" not in line:
            continue
        for candidate in lines[idx + 1 : idx + 8]:
            cells = [cell.strip() for cell in candidate.split("|") if cell.strip()]
            numeric_cells = [_parse_float(cell) for cell in cells]
            numeric_cells = [value for value in numeric_cells if value is not None]
            if numeric_cells:
                return numeric_cells[0]
            numeric_tokens = re.findall(r"[-+]?\d+(?:\.\d+)?", candidate)
            if numeric_tokens:
                try:
                    return float(numeric_tokens[0])
                except ValueError:
                    return None
    # Fallback: standalone "WNS  : <value>" forms.
    fallback = re.search(r"WNS\s*[:=]\s*([-+]?\d+(?:\.\d+)?)", text)
    if fallback:
        try:
            return float(fallback.group(1))
        except ValueError:
            return None
    return None


def _parse_float(value: str) -> float | None:
    try:
        return float(value.replace(",", ""))
    except ValueError:
        return None


def _scan_target_period(text: str) -> float | None:
    # create_clock -period <value>
    period = re.search(
        r"create_clock\s+(?:[-\w]+\s+)*-period\s+([-+]?\d+(?:\.\d+)?)",
        text,
    )
    if period:
        try:
            return float(period.group(1))
        except ValueError:
            return None
    # Generic "Period(ns):  <value>"
    period_alt = re.search(r"Period\s*\(ns\)\s*[:=]?\s*([-+]?\d+(?:\.\d+)?)", text)
    if period_alt:
        try:
            return float(period_alt.group(1))
        except ValueError:
            return None
    return None


def _fmt_float(value: float | None) -> Any:
    if value is None:
        return "N/A"
    return round(float(value), 4)


def _compose_stem(model: str, top: str, profile: str, part: str) -> str:
    if not model:
        return ""
    parts: list[str] = [model]
    variant = _top_variant(top)
    if variant:
        parts.append(variant)
    if profile:
        parts.append(profile.lower())
    short_part = _short_part(part)
    if short_part:
        parts.append(short_part)
    return "_".join(parts)


def _top_variant(top: str) -> str:
    lower = (top or "").lower()
    if "seq" in lower:
        return "seq"
    if "smoke" in lower:
        return "smoke"
    if "impl" in lower:
        return "impl"
    return ""


def _short_part(part: str) -> str:
    match = re.match(r"xc(7[asz])(\d+)", (part or "").lower())
    if not match:
        return ""
    family, size = match.groups()
    if family == "7a":
        return f"{size}t"
    if family == "7s":
        return f"s{size}"
    if family == "7z":
        return f"z{size}"
    return ""


def _looks_trivial_utilization(util_data: dict[str, Any]) -> bool:
    values: list[int] = []
    for key in ("LUT", "FF", "DSP", "BRAM"):
        raw = util_data.get(key)
        if raw in (None, "N/A"):
            return False
        try:
            values.append(int(str(raw).replace(",", "")))
        except ValueError:
            return False
    return sum(values) <= 2


def write_csv(path: Path, rows: list[dict[str, Any]]) -> None:
    with path.open("w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=COLUMNS)
        writer.writeheader()
        for row in rows:
            writer.writerow({column: row.get(column, "N/A") for column in COLUMNS})


def write_markdown(path: Path, rows: list[dict[str, Any]]) -> None:
    lines = [
        "# Synthesis Summary",
        "",
        "Values are read from Vivado utilization and timing reports under",
        "`reports/synthesis/`. `N/A` means the corresponding field could not be",
        "parsed; `status` describes whether reports were missing or malformed.",
        "",
        "| " + " | ".join(COLUMNS) + " |",
        "| " + " | ".join("---" for _ in COLUMNS) + " |",
    ]
    for row in rows:
        lines.append(
            "| "
            + " | ".join(_md(row.get(column, "N/A")) for column in COLUMNS)
            + " |"
        )
    lines.append("")
    path.write_text("\n".join(lines), encoding="utf-8", newline="\n")


def write_json(path: Path, payload: dict[str, Any]) -> None:
    with path.open("w", encoding="utf-8", newline="\n") as f:
        json.dump(payload, f, indent=2, sort_keys=True)
        f.write("\n")


def _md(value: Any) -> str:
    text = str(value) if value is not None else ""
    return text.replace("|", "\\|")


if __name__ == "__main__":
    main()
