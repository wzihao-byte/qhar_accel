# Stage 10 Unknown Class + FPR

## Approach

Adds an 8th "noactivity" class to UT-HAR so HWTcnCSI can reject inputs that
fall outside its closed 7-class set. The unknown samples are synthesized,
not measured: real no-human CSI captures are a Stage 12 dependency and not
available here.

Synthesis procedure (`python/data_prep/synthesize_noactivity.py`):

1. Compute per-sample temporal variance ``var(sample, axis=-1).mean(axis=-1)``
   on the UT-HAR training split and rank the samples by that score.
2. Take the quietest 10% as the parametric basis for "static CSI": their
   per-channel mean and std define a Gaussian per channel.
3. For each split, draw ``round(split_size * 0.10)`` new tensors of shape
   ``[C, T]`` from those per-channel Gaussians and label them ``7``.

The original UT-HAR samples are untouched -- the synthetic unknowns live in
a separate file tree under ``data/UT_HAR_unknown/`` so there is no label
conflict between the quiet base samples (still labelled with their original
activity) and the synthetic unknowns.

## New / Changed Files

- `python/data_prep/synthesize_noactivity.py` (new) -- synthesis CLI.
- `python/datasets/ut_har_unknown.py` (new) -- `UTHARUnknownDataset` wraps
  `UTHARDataset` and concatenates the synthetic class-7 samples.
- `python/datasets/__init__.py` (M) -- registers the new dataset name
  `"ut_har_unknown"`.
- `python/utils.py` (M) -- new `per_class_fpr_fnr(matrix)` helper; populated
  into the metrics dict returned by `evaluate_model`.
- `python/evaluate.py` (M) -- new `--report_fpr_on_class N` flag; prints the
  per-class FPR/FNR for the requested class on top of the existing summary.
- `configs/ut_har_hw_tcn_csi_unknown.yaml` (new) -- `num_classes: 8`,
  `dataset.name: ut_har_unknown`.
- `scripts/run_ut_har_unknown.ps1` (new) -- chain: synth -> FP32 train ->
  FP32 evaluate with FPR -> PTQ -> INT8 golden eval.

## Dataset Composition After Synthesis

| Split | UT-HAR (classes 0-6) | Synthetic (class 7) | Total |
| --- | ---: | ---: | ---: |
| train | 3977 | 398 | 4375 |
| val | 496 | 50 | 546 |
| test | 500 | 50 | 550 |

Test split class distribution: 31..147 known samples per class plus 50
unknown. FPR resolution is therefore at best 1/500 = 0.2 percentage points
(when the negatives are the 500 known samples).

## Per-Class Results (FP32 test split, seed=42)

| Class | TP | FP | FN | Support+ | Support- | FPR | FNR |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0 | 50 | 9 | 16 | 66 | 484 | 0.0186 | 0.2424 |
| 1 | 41 | 6 | 4 | 45 | 505 | 0.0119 | 0.0889 |
| 2 | 133 | 11 | 14 | 147 | 403 | 0.0273 | 0.0952 |
| 3 | 40 | 4 | 10 | 50 | 500 | 0.0080 | 0.2000 |
| 4 | 119 | 15 | 2 | 121 | 429 | 0.0350 | 0.0165 |
| 5 | 29 | 7 | 11 | 40 | 510 | 0.0137 | 0.2750 |
| 6 | 20 | 16 | 11 | 31 | 519 | 0.0308 | 0.3548 |
| **7** | **50** | **0** | **0** | **50** | **500** | **0.0000** | **0.0000** |

Aggregate: test accuracy 0.8764, macro F1 0.8437.

The class-7 row is the Stage 10 completion criterion: **FPR_class7 = 0.0000
<= 0.05 target**, so the gate is PASS. FNR_class7 = 0.0000 is the dual
view: the model also catches every synthetic unknown.

## INT8 (PTQ from FP32 checkpoint)

`int8_acc = 0.8727`, `int8_macro_f1 = 0.8369`, FP32<->INT8 prediction
agreement `0.9727`. INT8 lost only 0.37 pp accuracy and 0.68 pp macro F1
versus the FP32 reference. INT8 per-class FPR/FNR is not produced by
`python.golden_int8` today; that would be a small follow-up.

## Caveats

- **Synthetic, not measured**: the unknown samples come from a Gaussian
  parametric model of UT-HAR quiet segments, not from real no-human CSI
  captures. The 0.0% FPR is therefore an optimistic lower bound -- it
  proves the model *can* learn to separate this synthetic distribution
  but does not prove robustness to real no-activity environments. Stage
  12 (ESP32 capture) is the natural follow-up to retest with real data.
- **Single seed (42)**: this is a prototype gate; multi-seed evidence
  would harden the FPR estimate but is unlikely to change the qualitative
  PASS given the magnitude of the margin (target 5%, observed 0%).
- **Class imbalance unaffected**: the per-class FNR table shows classes 0,
  3, 5, 6 still have FNR in the 20-35% range. That is a baseline UT-HAR
  property (small per-class support), not caused by adding class 7.
- **Activations key set unchanged**: HWTcnCSI's `forward_features` keys are
  unchanged, so the existing PTQ/golden_int8 pipelines pick up the 8-class
  output via the `num_classes` config alone without any code edits to the
  quantization side.
