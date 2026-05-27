"""Environment checker for the Q-HAR-Accel Pro evaluation package."""

from __future__ import annotations

import importlib.metadata
import importlib.util
import shutil
import sys
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[1]


def main() -> int:
    failures: list[str] = []

    _check_python(failures)
    _check_module("torch", "torch", failures)
    _check_module("numpy", "numpy", failures)
    _check_module("yaml", "pyyaml", failures, display_name="PyYAML")
    _check_module("sklearn", "scikit-learn", failures, display_name="scikit-learn")
    _check_module("matplotlib", "matplotlib", failures)

    _check_path(REPO_ROOT / "README.md", "repo root", failures)
    _check_path(REPO_ROOT / "rtl", "rtl/", failures)
    _check_path(REPO_ROOT / "tb", "tb/", failures)
    _check_path(REPO_ROOT / "tb" / "vectors" / "hw_tcn_csi" / "manifest.json", "HWTcnCSI golden vector manifest", failures)
    _check_path(REPO_ROOT / "reports" / "synthesis" / "ppa_matrix.md", "PPA matrix", failures)
    _check_path(REPO_ROOT / "docs" / "ip_interface_spec.md", "AXI interface spec", failures)
    _check_path(REPO_ROOT / "sim" / "expected_logs", "sim/expected_logs/", failures, required=False)

    _check_tool("iverilog", "Icarus Verilog", required=False)
    _check_tool("vvp", "Icarus vvp runtime", required=False)
    _check_vivado()

    if failures:
        print("")
        print("[FAIL] Environment check found required missing items:")
        for item in failures:
            print(f"  - {item}")
        return 1

    print("")
    print("[PASS] Required Python package and repository structure checks passed.")
    print("       Vivado and Icarus are optional for Python-only evaluation, but required for RTL/PPA reproduction.")
    return 0


def _check_python(failures: list[str]) -> None:
    version = sys.version_info
    text = f"{version.major}.{version.minor}.{version.micro}"
    if version >= (3, 10):
        print(f"[OK] Python: {text}")
    else:
        print(f"[FAIL] Python: {text} (need 3.10+)")
        failures.append("Python 3.10+")


def _check_module(
    module_name: str,
    dist_name: str,
    failures: list[str],
    *,
    display_name: str | None = None,
) -> None:
    label = display_name or module_name
    if importlib.util.find_spec(module_name) is None:
        print(f"[FAIL] {label}: not importable")
        failures.append(label)
        return
    try:
        version = importlib.metadata.version(dist_name)
    except importlib.metadata.PackageNotFoundError:
        version = "installed"
    print(f"[OK] {label}: {version}")


def _check_path(path: Path, label: str, failures: list[str], *, required: bool = True) -> None:
    if path.exists():
        print(f"[OK] {label}: {path.relative_to(REPO_ROOT)}")
        return
    prefix = "[FAIL]" if required else "[WARN]"
    print(f"{prefix} {label}: missing at {path.relative_to(REPO_ROOT)}")
    if required:
        failures.append(label)


def _check_tool(command: str, label: str, *, required: bool) -> None:
    found = shutil.which(command)
    if found:
        print(f"[OK] {label}: {found}")
        return
    prefix = "[FAIL]" if required else "[WARN]"
    print(f"{prefix} {label}: {command} not found in PATH")


def _check_vivado() -> None:
    found = shutil.which("vivado")
    if found:
        print(f"[OK] Vivado: {found}")
        return

    candidates = [
        Path("D:/2025.2/Vivado/bin/vivado.bat"),
        Path("C:/Xilinx/Vivado/2025.2/bin/vivado.bat"),
        Path("C:/Xilinx/Vivado/2024.2/bin/vivado.bat"),
    ]
    for candidate in candidates:
        if candidate.exists():
            print(f"[OK] Vivado: {candidate}")
            return
    print("[WARN] Vivado: not found in PATH or known local install paths")


if __name__ == "__main__":
    raise SystemExit(main())
