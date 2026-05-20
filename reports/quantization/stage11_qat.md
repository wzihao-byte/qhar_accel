# Stage 11 QAT Prototype

## Approach

This is "QAT-aware fine-tuning with PTQ export", not a deployment-flow QAT.
Symmetric per-tensor INT8 fake-quant is injected during training so the FP32
weights settle into a quantization-friendly basin; the final scales used by
the RTL test-vector pipeline are still recomputed by `python.quantize_ptq`
from the trained FP32 weights, which keeps the bit-exact RTL contract
untouched.

The original plan called for `torch.ao.quantization.prepare_qat`, but the
default fbgemm qconfig is per-channel + asymmetric activations + reduce_range,
which does not match the existing hardware contract (per-tensor symmetric
INT8, zero point 0, no reduce_range). Custom-qconfig'ing fbgemm around all of
that plus extracting scales back out of the converted graph would have been
more invasive than the hand-rolled fake-quant.

## New / Changed Files

- `python/qat_fake_quant.py` — `SymmetricInt8FakeQuant` with EMA over per-batch
  `max_abs` for activations, on-the-fly scale for weights, STE backward.
- `python/models/tiny_csi_cnn.py` — `HWTcnCSI.enable_qat()` installs activation
  and weight fake-quants matching PTQ's `HW_TCN_CSI_ACTIVATION_KEYS` set.
  FP32 forward path (when `qat_mode=False`) is bit-identical to the previous
  implementation; `features` dict still stores pre-fake-quant tensors at every
  boundary so PTQ calibration sees raw FP32 values.
- `python/qat_train.py` — load FP32 init checkpoint, enable QAT, fine-tune
  with `lr=1e-4`. Saves a checkpoint whose `model_state_dict` is filtered to
  exclude `_qat_*` keys so `quantize_ptq` can load it without modification;
  fake-quant running stats are stored separately under
  `qat_buffers_state_dict` for resumability.
- `configs/ut_har_hw_tcn_csi_qat.yaml` — 20 epochs, batch 64, Adam lr 1e-4,
  init from existing FP32 multi-seed checkpoint.
- `scripts/run_qat.ps1` — for each seed: QAT fine-tune -> `quantize_ptq` ->
  `golden_int8` INT8 test evaluation; prints mean/std and target check.

## Timing

- FP32 baseline epoch (probe): 12.3 s on CPU.
- QAT epoch: 14.6 s on CPU (+2.3 s overhead from fake-quant ops, ~19%).
- Full 3-seed × 20-epoch run: ~16 min wall time.

## INT8 Test Accuracy Results

| Seed | INT8 test acc | INT8 macro F1 | Note |
| ---: | ---: | ---: | --- |
| 42 | **0.9000** | 0.8698 | best seed |
| 52 | 0.8840 | 0.8285 | |
| 62 | 0.8700 | 0.8230 | |
| **mean** | **0.8847** | 0.8404 | n=3, std=0.0150 |

**STATUS: PASS** (mean 0.8847 ≥ plan target 0.8820).

Comparison vs the existing FP32-PTQ pipeline:

| Stage | INT8 test acc (mean over seeds 42/52/62) | Delta |
| --- | ---: | ---: |
| FP32-trained + PTQ (reports/comparison/ut_har_multiseed_summary.md) | 0.8493 | — |
| QAT-aware fine-tune + PTQ (this stage) | **0.8847** | **+3.54 pp** |

## Bit-Exact RTL Verification

`scripts/run_export_hw_tcn_vectors.ps1` was re-run with the seed-42 QAT
checkpoint and its derived quant parameters:

```
-Checkpoint reports/multiseed/ut_har_hw_tcn_csi/seed_42/qat/checkpoint_best.pt
-QuantDir   reports/multiseed/ut_har_hw_tcn_csi/seed_42/qat_int8
-OutDir     tb/vectors/hw_tcn_csi
-RequantMode hardware_round
```

`tb_hw_tcn_csi_top_mc_seq` was then recompiled and re-simulated against the
regenerated vectors; it reported `PASS samples=4`. This satisfies the plan's
second completion criterion that the QAT-derived scales can regenerate
`tb/vectors/hw_tcn_csi/` without breaking RTL bit-exact equivalence.

## Artifacts Produced

Per seed (42, 52, 62) under
`reports/multiseed/ut_har_hw_tcn_csi/seed_<S>/`:

- `qat/checkpoint_best.pt` — QAT-trained checkpoint
  (`model_state_dict` is FP32-clean for downstream PTQ).
- `qat/metrics.json`, `qat/training_log.csv`, `qat/model_summary.txt`,
  `qat/config_used.yaml`.
- `qat_int8/quant_params.json`, `qat_int8/weights_int8.npz`,
  `qat_int8/biases_int32.npz`, `qat_int8/int8_test_metrics.json`,
  `qat_int8/fp32_vs_int8_summary.json`.

`tb/vectors/hw_tcn_csi/` was regenerated from seed-42 QAT artifacts (78
files). A pre-QAT FP32 copy lives at `tb/vectors/_hw_tcn_csi_fp32_backup/`
in case the project wants to keep the FP32-PTQ contract as the canonical
RTL reference; the underscore prefix marks it as a non-committed local
artifact.

## Caveats

- Single-domain accuracy only. Cross-dataset robustness (Stage 9 NTU-Fi)
  and unknown-class FPR (Stage 10) are independent tracks that have not
  been touched by this stage.
- The `_fq_act` boundary for `block1_residual` is applied *before* the
  block1 ReLU, mirroring PTQ's "stem_to_block1_residual" requantization
  scale. This matches how the RTL `residual_add_requant_int8` block emits
  its INT8 output prior to ReLU.
- Logits are deliberately left out of the QAT activation set; argmax is
  invariant to logit scaling and excluding them avoids adding noise to the
  cross-entropy loss path. PTQ still derives a `fc_acc_to_logits` scale at
  export time, which is what the RTL hardware uses.
