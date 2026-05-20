"""Generate firmware/qhar_pynq_z2/qhar_weights.c from existing exports.

The PYNQ-Z2 hello-world firmware in main.c expects every cfg target as a
contiguous 32-bit-word array in DDR so the AXI DMA can replay it through the
weight / input stream bridges. This script materialises those arrays by
combining:

* INT8 weights from ``reports/quantization/<model>/weights_int8.npz``
* INT32 biases from ``reports/quantization/<model>/biases_int32.npz``
* INT8 input sample 0 from ``tb/vectors/hw_tcn_csi/input_int8_sample_0.hex``
* Requant ``M`` (int32) / ``S`` (small int) pairs from
  ``tb/vectors/hw_tcn_csi/requant/*.hex``

Every hex-suffixed input is decimal-encoded one value per line (matches the
``$fscanf("%d")`` used by ``tb/verilog/tb_hw_tcn_csi_top_mc.v``).

Usage::

    python firmware/qhar_pynq_z2/embed_weights.py \\
        --quant_dir reports/quantization/ut_har_hw_tcn_csi_int8 \\
        --vectors_dir tb/vectors/hw_tcn_csi \\
        --out firmware/qhar_pynq_z2/qhar_weights.c

The generated file is excluded from git so each evaluator can regenerate it
against their own checkpoint.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path
from typing import Iterable

import numpy as np


# Target id -> npz key (INT8 weight / INT32 bias). Matches the cfg target
# encoding in rtl/hw_tcn_csi_top_mc_seq.v and docs/ip_interface_spec.md.
NPZ_TARGETS: tuple[tuple[int, str, str], ...] = (
    (1,  "weights",  "stem_weight"),
    (2,  "biases",   "stem_bias"),
    (3,  "weights",  "block1_dw_weight"),
    (4,  "biases",   "block1_dw_bias"),
    (5,  "weights",  "block1_pw_weight"),
    (6,  "biases",   "block1_pw_bias"),
    (7,  "weights",  "block2_dw_weight"),
    (8,  "biases",   "block2_dw_bias"),
    (9,  "weights",  "block2_pw_weight"),
    (10, "biases",   "block2_pw_bias"),
    (11, "weights",  "block3_dw_weight"),
    (12, "biases",   "block3_dw_bias"),
    (13, "weights",  "block3_pw_weight"),
    (14, "biases",   "block3_pw_bias"),
    (15, "weights",  "fc_weight"),
    (16, "biases",   "fc_bias"),
)

# Requant boundary order -> filename stem under <vectors_dir>/requant/.
REQUANT_FILES: tuple[str, ...] = (
    "stem_acc_to_stem",
    "block1_dw_acc_to_block1_dw",
    "block1_pw_acc_to_block1_pw",
    "block1_pw_to_block1_residual",
    "stem_to_block1_residual",
    "block1_residual_to_block1_relu",
    "block2_dw_acc_to_block2_dw",
    "block2_pw_acc_to_block2_pw",
    "block2_pw_to_block2_relu",
    "block3_dw_acc_to_block3_dw",
    "block3_pw_acc_to_block3_pw",
    "block3_pw_to_block3_relu",
    "gap_sum_to_gap",
    "fc_acc_to_logits",
)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--quant_dir", type=Path, required=True)
    parser.add_argument("--vectors_dir", type=Path, required=True)
    parser.add_argument("--sample_index", type=int, default=0)
    parser.add_argument("--out", type=Path, required=True)
    return parser.parse_args()


def read_decimal_ints(path: Path) -> list[int]:
    values: list[int] = []
    with path.open("r", encoding="utf-8") as fh:
        for line_no, raw in enumerate(fh, start=1):
            stripped = raw.strip()
            if not stripped:
                continue
            try:
                values.append(int(stripped, 10))
            except ValueError as exc:
                raise ValueError(
                    f"{path}: line {line_no} not a decimal integer: {stripped!r}"
                ) from exc
    return values


def int8_to_word(values: Iterable[int]) -> np.ndarray:
    """Pack a list of INT8 values as uint32_t low-byte words."""
    arr = np.asarray(list(values), dtype=np.int32)
    return (arr & 0xFF).astype(np.uint32)


def int32_to_word(values: Iterable[int]) -> np.ndarray:
    arr = np.asarray(list(values), dtype=np.int64)
    return (arr & 0xFFFFFFFF).astype(np.uint32)


def emit_uint32_array(out, name: str, words: np.ndarray, *, qualifier: str = "static const") -> None:
    out.write(f"{qualifier} uint32_t {name}[{len(words)}] = {{\n")
    cols = 8
    for i in range(0, len(words), cols):
        chunk = words[i : i + cols]
        formatted = ", ".join(f"0x{int(v):08x}" for v in chunk)
        out.write(f"    {formatted},\n")
    out.write("};\n\n")


def collect_blobs(quant_dir: Path, vectors_dir: Path, sample_index: int) -> list[tuple[int, str, np.ndarray]]:
    weights = np.load(quant_dir / "weights_int8.npz")
    biases = np.load(quant_dir / "biases_int32.npz")

    blobs: list[tuple[int, str, np.ndarray]] = []

    # cfg target 0: input sample
    sample_path = vectors_dir / f"input_int8_sample_{sample_index}.hex"
    sample_ints = read_decimal_ints(sample_path)
    blobs.append((0, "qhar_input_sample", int8_to_word(sample_ints)))

    # cfg targets 1..16: weights & biases from npz
    for target_id, kind, key in NPZ_TARGETS:
        source = weights if kind == "weights" else biases
        if key not in source.files:
            raise KeyError(f"{quant_dir}/{kind}_*.npz missing key {key!r}")
        arr = source[key].reshape(-1)
        if kind == "weights":
            words = int8_to_word(arr.astype(np.int32).tolist())
        else:
            words = int32_to_word(arr.astype(np.int64).tolist())
        symbol = f"qhar_target_{target_id:02d}_{key}"
        blobs.append((target_id, symbol, words))

    # cfg target 17: 14 boundaries, alternating M (int32) and S (low byte).
    requant_words: list[int] = []
    for stem in REQUANT_FILES:
        path = vectors_dir / "requant" / f"{stem}_m_s.hex"
        ms = read_decimal_ints(path)
        if len(ms) != 2:
            raise ValueError(f"{path}: expected 2 lines (M then S), got {len(ms)}")
        m_value, s_value = ms
        requant_words.append(int(m_value) & 0xFFFFFFFF)
        requant_words.append(int(s_value) & 0xFF)
    blobs.append((17, "qhar_target_17_requant", np.asarray(requant_words, dtype=np.uint32)))

    return blobs


def write_source(out_path: Path, blobs: list[tuple[int, str, np.ndarray]], sample_index: int) -> None:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with out_path.open("w", encoding="utf-8", newline="\n") as fh:
        fh.write('/* Generated by firmware/qhar_pynq_z2/embed_weights.py.\n')
        fh.write(f' * Sample index: {sample_index}.\n')
        fh.write(' * Do not edit by hand — regenerate from a current INT8 export.\n')
        fh.write(' */\n\n')
        fh.write('#include "qhar_weights.h"\n\n')

        # Input sample first so the symbol is visible before the blob table.
        sample_target_id, sample_name, sample_words = blobs[0]
        if sample_target_id != 0:
            raise RuntimeError("first blob must be the input sample (target 0)")
        if sample_name != "qhar_input_sample":
            raise RuntimeError("input sample symbol must be qhar_input_sample")
        if len(sample_words) != 22500:
            raise RuntimeError(f"input sample length {len(sample_words)} != 22500")
        emit_uint32_array(fh, "qhar_input_sample", sample_words, qualifier="const")

        for target_id, name, words in blobs[1:]:
            emit_uint32_array(fh, name, words)

        fh.write("const qhar_weight_blob_t qhar_weight_blobs[] = {\n")
        for target_id, name, words in blobs[1:]:
            fh.write(
                f"    {{ .target_id = {target_id}, .word_count = {len(words)}, .data = {name} }},\n"
            )
        fh.write("};\n\n")
        fh.write(
            "const uint32_t QHAR_NUM_WEIGHT_TARGETS = "
            "(uint32_t)(sizeof(qhar_weight_blobs) / sizeof(qhar_weight_blobs[0]));\n"
        )


def main() -> int:
    args = parse_args()
    if not args.quant_dir.is_dir():
        print(f"quant_dir does not exist: {args.quant_dir}", file=sys.stderr)
        return 2
    if not args.vectors_dir.is_dir():
        print(f"vectors_dir does not exist: {args.vectors_dir}", file=sys.stderr)
        return 2

    blobs = collect_blobs(args.quant_dir, args.vectors_dir, args.sample_index)
    write_source(args.out, blobs, args.sample_index)

    total_words = sum(len(w) for _, _, w in blobs)
    print(
        f"[embed_weights] wrote {args.out} "
        f"({len(blobs)} blobs, {total_words} 32-bit words, "
        f"{total_words * 4} bytes)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
