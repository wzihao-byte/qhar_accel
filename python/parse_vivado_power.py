"""Parse Vivado report_power output into stable power summary artifacts."""

from __future__ import annotations

import argparse
import csv
import json
import re
from pathlib import Path
from typing import Any


COLUMNS = [
    "top",
    "total_mw",
    "dynamic_mw",
    "static_mw",
    "io_mw",
    "clock_mw",
    "source",
    "status",
]


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Parse Vivado power reports.")
    parser.add_argument("--report_dir", default="reports/synthesis")
    parser.add_argument("--power_report", default="power.rpt")
    parser.add_argument("--top", default="qhar_tiny_int8_top")
    parser.add_argument("--model", default="")
    parser.add_argument("--profile", default="")
    parser.add_argument("--part", default="")
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    root = Path(__file__).resolve().parents[1]
    report_dir = (root / args.report_dir).resolve()
    report_dir.mkdir(parents=True, exist_ok=True)
    power_path = report_dir / args.power_report

    parsed = parse_power(power_path)
    status_parts: list[str] = []
    if not power_path.exists():
        status_parts.append(f"missing {args.power_report}")
    if parsed.get("parse_error"):
        status_parts.append(f"power parse error: {parsed['parse_error']}")
    if not status_parts and not any(parsed.get(key) is not None for key in ("dynamic_mw", "static_mw")):
        status_parts.append("power fields unavailable")
    status = "ok" if not status_parts else "; ".join(status_parts)

    row = {
        "top": args.top,
        "total_mw": fmt(parsed.get("total_mw")),
        "dynamic_mw": fmt(parsed.get("dynamic_mw")),
        "static_mw": fmt(parsed.get("static_mw")),
        "io_mw": fmt(parsed.get("io_mw")),
        "clock_mw": fmt(parsed.get("clock_mw")),
        "source": args.power_report,
        "status": status,
    }
    payload = {
        "top": args.top,
        "model": args.model or None,
        "profile": args.profile or None,
        "part": args.part or None,
        "report_dir": str(report_dir),
        "power_report": str(power_path),
        "power_present": power_path.exists(),
        "parsed": parsed,
        "row": row,
        "status": status,
    }

    write_csv(report_dir / "power_summary.csv", [row])
    write_markdown(report_dir / "power_summary.md", [row])
    write_json(report_dir / "power_summary.json", payload)
    print(f"Wrote {report_dir / 'power_summary.csv'}")
    print(f"Wrote {report_dir / 'power_summary.md'}")
    print(f"Wrote {report_dir / 'power_summary.json'}")

    stem = compose_stem(args.model, args.top, args.profile, args.part)
    if stem:
        write_csv(report_dir / f"{stem}_power.csv", [row])
        write_markdown(report_dir / f"{stem}_power.md", [row])
        write_json(report_dir / f"{stem}_power.json", payload)
        print(f"Wrote {report_dir / (stem + '_power.csv')}")
        print(f"Wrote {report_dir / (stem + '_power.md')}")
        print(f"Wrote {report_dir / (stem + '_power.json')}")

    print(f"status: {status}")


def parse_power(path: Path) -> dict[str, Any]:
    if not path.exists():
        return {}
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError as exc:
        return {"parse_error": f"could not read: {exc}"}

    parsed = {
        "total_mw": find_power(text, [r"Total\s+On-?Chip\s+Power"]),
        "dynamic_mw": find_power(text, [r"^Dynamic(?:\s+\(W\))?$"]),
        "static_mw": find_power(text, [r"Device\s+Static", r"\bStatic\b"]),
        "io_mw": find_power(text, [r"^(?:I/O|IO)$"]),
        "clock_mw": find_power(text, [r"^Clocks?$"]),
    }
    if all(value is None for value in parsed.values()):
        parsed["parse_error"] = "no recognizable power rows"
    return parsed


def find_power(text: str, label_patterns: list[str]) -> float | None:
    lines = text.splitlines()
    for idx, line in enumerate(lines):
        cells = [cell.strip() for cell in line.split("|") if cell.strip()]
        label = cells[0] if cells else line
        for pattern in label_patterns:
            if not re.search(pattern, label, flags=re.IGNORECASE):
                continue
            value = numeric_from_row(line)
            if value is None:
                continue
            return to_mw(value, unit_near(lines, idx))
    return None


def numeric_from_row(line: str) -> float | None:
    cells = [cell.strip() for cell in line.split("|") if cell.strip()]
    if len(cells) >= 2:
        for cell in cells[1:]:
            value = parse_number(cell)
            if value is not None:
                return value
    match = re.search(r"[-+]?\d+(?:,\d{3})*(?:\.\d+)?", line)
    if match:
        return parse_number(match.group(0))
    return None


def unit_near(lines: list[str], idx: int) -> str:
    window = "\n".join(lines[max(0, idx - 3) : min(len(lines), idx + 2)])
    if re.search(r"\bmW\b", window, flags=re.IGNORECASE):
        return "mw"
    return "w"


def parse_number(value: str) -> float | None:
    match = re.search(r"[-+]?\d+(?:,\d{3})*(?:\.\d+)?", value)
    if not match:
        return None
    try:
        return float(match.group(0).replace(",", ""))
    except ValueError:
        return None


def to_mw(value: float, unit: str) -> float:
    if unit == "mw":
        return round(value, 3)
    return round(value * 1000.0, 3)


def fmt(value: Any) -> Any:
    if value is None:
        return "N/A"
    if isinstance(value, float):
        return round(value, 3)
    return value


def compose_stem(model: str, top: str, profile: str, part: str) -> str:
    if not model:
        return ""
    parts: list[str] = [model]
    variant = top_variant(top)
    if variant:
        parts.append(variant)
    if profile:
        parts.append(profile.lower())
    short = short_part(part)
    if short:
        parts.append(short)
    return "_".join(parts)


def top_variant(top: str) -> str:
    lower = (top or "").lower()
    if "seq" in lower:
        return "seq"
    if "smoke" in lower:
        return "smoke"
    if "impl" in lower:
        return "impl"
    if "axi" in lower:
        return "axi"
    return ""


def short_part(part: str) -> str:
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


def write_csv(path: Path, rows: list[dict[str, Any]]) -> None:
    with path.open("w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=COLUMNS)
        writer.writeheader()
        for row in rows:
            writer.writerow({column: row.get(column, "N/A") for column in COLUMNS})


def write_markdown(path: Path, rows: list[dict[str, Any]]) -> None:
    lines = [
        "# Power Summary",
        "",
        "Values are parsed from Vivado `report_power` output and reported in mW.",
        "",
        "| " + " | ".join(COLUMNS) + " |",
        "| " + " | ".join("---" for _ in COLUMNS) + " |",
    ]
    for row in rows:
        lines.append("| " + " | ".join(md(row.get(column, "N/A")) for column in COLUMNS) + " |")
    lines.append("")
    path.write_text("\n".join(lines), encoding="utf-8", newline="\n")


def write_json(path: Path, payload: dict[str, Any]) -> None:
    with path.open("w", encoding="utf-8", newline="\n") as f:
        json.dump(payload, f, indent=2, sort_keys=True)
        f.write("\n")


def md(value: Any) -> str:
    return str(value).replace("|", "\\|")


if __name__ == "__main__":
    main()
