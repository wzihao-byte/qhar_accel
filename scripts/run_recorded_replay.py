"""Run the recorded/synthetic replay fallback without ESP32 live capture."""

from __future__ import annotations

import argparse
import subprocess
import sys
import time
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[1]


def main() -> int:
    parser = argparse.ArgumentParser(description="Q-HAR recorded replay wrapper.")
    parser.add_argument("--config", default="configs/ut_har_hw_tcn_csi.yaml")
    parser.add_argument("--checkpoint", default="reports/multiseed/ut_har_hw_tcn_csi/seed_42/qat/checkpoint_best.pt")
    parser.add_argument("--quant_dir", default="reports/multiseed/ut_har_hw_tcn_csi/seed_42/qat_int8")
    parser.add_argument("--csi_file", default=None, help="Optional recorded CSI CSV. If omitted, use test-set replay.")
    parser.add_argument("--num_samples", type=int, default=12)
    parser.add_argument("--stride", type=int, default=50)
    parser.add_argument("--output", default=None)
    args = parser.parse_args()

    output = args.output
    if output is None:
        output = str(Path("reports") / "demo" / f"recorded_replay_{int(time.time())}.gif")

    cmd = [
        sys.executable,
        "-m",
        "python.demo.replay_demo",
        "--config",
        args.config,
        "--checkpoint",
        args.checkpoint,
        "--quant_dir",
        args.quant_dir,
        "--num_samples",
        str(args.num_samples),
        "--stride",
        str(args.stride),
        "--requant_mode",
        "hardware_round",
        "--output",
        output,
    ]
    if args.csi_file:
        cmd.extend(["--csi_file", args.csi_file])

    print("[Q-HAR-Accel] Running recorded replay fallback...")
    print("[Q-HAR-Accel] " + " ".join(cmd))
    completed = subprocess.run(cmd, cwd=REPO_ROOT)
    if completed.returncode != 0:
        return completed.returncode
    print(f"[PASS] Recorded replay output: {output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
