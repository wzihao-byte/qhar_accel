from __future__ import annotations

import argparse
import shutil
from pathlib import Path
from typing import Iterable

import numpy as np

from .utils import ensure_dir, resolve_project_path


WEIGHT_EXPORTS = {
    "conv1_weight": "conv1_weight_int8.hex",
    "conv2_weight": "conv2_weight_int8.hex",
    "fc_weight": "fc_weight_int8.hex",
}

BIAS_EXPORTS = {
    "conv1_bias": "conv1_bias_int32.hex",
    "conv2_bias": "conv2_bias_int32.hex",
    "fc_bias": "fc_bias_int32.hex",
}


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Export INT8/INT32 weights for RTL.")
    parser.add_argument(
        "--quant_dir",
        type=str,
        default="reports/quantization/tiny_csi_cnn_int8",
        help="Directory containing quant_params.json, weights_int8.npz, and biases_int32.npz.",
    )
    parser.add_argument(
        "--out_dir",
        type=str,
        default="tb/vectors",
        help="Output directory for text vectors.",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    quant_dir = resolve_project_path(args.quant_dir)
    out_dir = ensure_dir(resolve_project_path(args.out_dir))

    weights = np.load(quant_dir / "weights_int8.npz")
    biases = np.load(quant_dir / "biases_int32.npz")

    for array_name, filename in WEIGHT_EXPORTS.items():
        write_signed_decimal_lines(out_dir / filename, flatten_rtl_order(weights[array_name]))

    for array_name, filename in BIAS_EXPORTS.items():
        write_signed_decimal_lines(out_dir / filename, flatten_rtl_order(biases[array_name]))

    shutil.copy2(quant_dir / "quant_params.json", out_dir / "quant_params.json")
    print(f"Exported weight and bias vectors to {out_dir}")


def write_signed_decimal_lines(path: str | Path, values: Iterable[int | np.integer]) -> None:
    path = Path(path)
    ensure_dir(path.parent)
    with path.open("w", encoding="utf-8", newline="\n") as f:
        for value in values:
            f.write(f"{int(value)}\n")


def flatten_rtl_order(array: np.ndarray) -> np.ndarray:
    """Flatten using the project RTL vector order.

    NumPy C-order flatten matches:
    - [C, T]: c outer, t inner
    - [O, I, K]: o outer, i middle, k inner
    - [O, I]: o outer, i inner
    - [N]: n increasing
    """

    return np.asarray(array).reshape(-1)


if __name__ == "__main__":
    main()
