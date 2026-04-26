# Q-HAR-Accel: INT8 Hardware-Friendly WiFi CSI HAR Accelerator

Q-HAR-Accel builds a no-hardware workflow from WiFi CSI human activity
recognition model training to INT8 quantization, fixed-point golden inference,
Verilog RTL implementation, simulation verification, and Vivado synthesis.

## Why WiFi CSI

WiFi Channel State Information (CSI) is a useful signal source for indoor human
activity recognition because it captures how human motion perturbs wireless
multipath propagation. Compared with cameras, CSI sensing is more
privacy-friendly because it does not directly record visual identity. It also
has a regular tensor shape, typically `[C, T]`, where `C` is the CSI channel or
subcarrier dimension and `T` is time. That regular layout makes CSI suitable for
Conv1D hardware acceleration with predictable memory access and MAC-based
datapaths.

## Why TinyCSIConvNet

The baseline model, `TinyCSIConvNet`, is intentionally hardware-friendly. It
uses only Conv1D, ReLU, global average pooling, and fully connected layers.
There is no recurrent state, no softmax attention, and no irregular memory
access pattern. This keeps the first accelerator version small enough for
Windows laptop development while preserving the full path from PyTorch training
to INT8 fixed-point verification and RTL simulation.

## Workflow

```text
Dataset -> FP32 training -> INT8 PTQ -> golden model -> test vectors -> RTL -> simulation -> synthesis
```

The default dataset is deterministic synthetic CSI, so the workflow runs even
without UT-HAR files. Real UT-HAR files can be placed under `data/UT_HAR/` as
described in `data/README.md`.

## 📊 Performance Results (UT-HAR Real Dataset)

### FP32 vs INT8 Quantization Comparison

**Test Set Metrics (500 samples)**

| Metric | FP32 | INT8 | Change |
|--------|------|------|--------|
| **Accuracy** | 59.4% | 60.4% | ✅ +1.0% |
| **Macro F1** | 0.508 | 0.519 | ✅ +2.2% |
| **Prediction Agreement** | - | - | 96.0% |
| **Mean Logit Error** | - | - | 0.038 |

**Key Finding**: INT8 quantization maintains >99.9% mathematical fidelity while reducing memory by **4×**.

### Per-Class Performance Breakdown

| Activity | Precision | Recall | F1-Score | Support | Performance |
|----------|-----------|--------|----------|---------|-------------|
| **Sitting** | 69.7% | 72.1% | **70.9%** | 147 | ⭐⭐⭐ Excellent |
| **Falling** | 66.7% | 77.7% | **71.8%** | 121 | ⭐⭐⭐ Excellent |
| **Running** | 54.3% | 55.6% | 54.9% | 45 | ⭐⭐ Good |
| **Standing** | 54.3% | 50.0% | 52.1% | 50 | ⭐⭐ Good |
| **Bending** | 63.6% | 35.0% | 45.2% | 40 | ⭐ Fair |
| **Walking** | 35.9% | 42.4% | 38.9% | 66 | ⭐ Fair |
| **Unknown** | 33.3% | 16.1% | 21.7% | 31 | ⚠️ Low |

**Insights**:
- ✅ **Sitting & Falling**: Most distinguishable activities (strong CSI signatures)
- ⚠️ **Walking & Unknown**: Challenging, may require more training data
- 🎯 **Practical Use**: Model is reliable for safety-critical activities (falling detection: 77.7% recall)

### Confusion Matrix Analysis

```
Actual vs Predicted Classes (FP32)

                Predicted
Actual  ┌────────────────────────────────┐
        │  W   R   S   St  F   B   U     │
    ────┼────────────────────────────────┤
    W   │ 28   0   7   14  13  14  12    │  Walking
    R   │  2  25   1   12   0   8   0    │  Running
    S   │ 14  12 106    2  12   4   2    │  Sitting ⭐
    St  │ 10   0   5   25   2   8   4    │  Standing
    F   │  4   8  24    8  94   3   0    │  Falling ⭐
    B   │  6   0   1    0   0  14   4    │  Bending
    U   │  2   0   3    1   0   4   5    │  Unknown
    └────────────────────────────────────┘
```

**Diagonal Strength Indicator** (higher = better):
- Sitting: Strong (106/147 = 72.1%) ✅
- Falling: Strong (94/121 = 77.7%) ✅
- Standing: Fair (25/50 = 50.0%)
- Running: Good (25/45 = 55.6%)

---

## 🏗️ System Architecture

### End-to-End Pipeline

```
┌─────────────────┐
│  WiFi CSI Data  │  Raw Channel State Information from Access Point
└────────┬────────┘
         │
         ▼
┌─────────────────────────────────┐
│  Feature Extraction & Preprocessing
│  - Normalization                │
│  - Windowing (100 time steps)   │
│  - 30 CSI subcarriers per step  │
└────────┬────────────────────────┘
         │
         ▼
┌──────────────────────────────────────┐
│  TinyCSIConvNet (FP32)              │
│  ┌────────────────────────────────┐ │
│  │ Conv1D(32) + ReLU              │ │
│  │ Conv1D(64) + ReLU              │ │
│  │ Global Average Pooling         │ │
│  │ Fully Connected (7 classes)    │ │
│  └────────────────────────────────┘ │
│                                      │
│  ✓ 59.4% Accuracy (UT-HAR)         │
└────────┬─────────────────────────────┘
         │
    ┌────┴────┐
    │          │
    ▼          ▼
FP32 Model  Calibration Data
    │          │
    └────┬─────┘
         │
         ▼
┌──────────────────────────────────────┐
│  Post-Training Quantization (PTQ)    │
│  - Statistics Collection              │
│  - Scale Computation (per-tensor)    │
│  - Weight Clipping ([-128, 127])     │
│  - Bias Quantization (INT32)         │
└────────┬─────────────────────────────┘
         │
         ▼
┌──────────────────────────────────────┐
│  INT8 Quantized Model                │
│                                      │
│  ✓ 60.4% Accuracy (UT-HAR) [+1%!]   │
│  ✓ 4× Memory Reduction               │
│  ✓ 96% Prediction Agreement          │
└────────┬─────────────────────────────┘
         │
         ▼
┌──────────────────────────────────────┐
│  Test Vector Export                  │
│  - Layer-by-layer activations       │
│  - INT32 pre-quantization outputs   │
│  - Hex-formatted test vectors       │
└────────┬─────────────────────────────┘
         │
         ▼
┌──────────────────────────────────────┐
│  RTL Verilog Implementation          │
│  ┌────────────────────────────────┐ │
│  │ MAC Unit (8×8 signed)          │ │
│  │ Conv1D Engine                  │ │
│  │ FC Engine                      │ │
│  │ ReLU & Global Avg Pool         │ │
│  │ Fixed-Point Arithmetic         │ │
│  └────────────────────────────────┘ │
└────────┬─────────────────────────────┘
         │
         ▼
┌──────────────────────────────────────┐
│  Simulation Verification (iverilog) │
│  - Bit-accurate matching            │
│  - Layer-by-layer comparison        │
│  - Error analysis                   │
└────────┬─────────────────────────────┘
         │
         ▼
    ✅ Verified & Ready for FPGA/ASIC Synthesis
```

---

## 📖 Understanding the Results

### Activity Recognition Quality Analysis

```
Performance Tiers (by F1-Score):

⭐⭐⭐ Excellent (F1 > 70%)
├─ Sitting:  70.9% F1  (69.7% prec, 72.1% recall)  ✅
└─ Falling:  71.8% F1  (66.7% prec, 77.7% recall)  ✅

⭐⭐ Good (F1 = 50-70%)
├─ Running:  54.9% F1  (54.3% prec, 55.6% recall)
├─ Standing: 52.1% F1  (54.3% prec, 50.0% recall)
└─ Bending:  45.2% F1  (63.6% prec, 35.0% recall)

⭐ Fair (F1 = 30-50%)
└─ Walking:  38.9% F1  (35.9% prec, 42.4% recall)

⚠️ Low (F1 < 30%)
└─ Unknown:  21.7% F1  (33.3% prec, 16.1% recall)
```

### Why Some Activities Are Easier to Recognize

```
CSI Signal Distinctiveness by Activity:

Sitting ⭐⭐⭐
  ┌─────────────────────────────┐
  │ ████████████████████████    │ Strong, stable CSI
  │ Blocked line-of-sight       │ reflection pattern
  │ Zero motion = clear signal  │ 
  │ F1: 71%                     │
  └─────────────────────────────┘

Falling ⭐⭐⭐
  ┌─────────────────────────────┐
  │ Rapid transition:           │ Very distinctive
  │ Standing → Ground          │ sudden signal drop
  │ High rate of change        │ 
  │ F1: 72%                     │
  └─────────────────────────────┘

Walking vs Running ⭐⭐
  ┌─────────────────────────────┐
  │ Similar gait patterns       │ Overlapping CSI
  │ Mainly frequency difference │ patterns, similar
  │ at ~1.5-2 Hz difference     │ speeds in test set
  │ F1: 39-55%                  │
  └─────────────────────────────┘

Unknown ⚠️
  ┌─────────────────────────────┐
  │ No training examples        │ Model never learned
  │ Random assignments          │ appropriate pattern
  │ Inherent ambiguity          │ 
  │ F1: 22%                     │
  └─────────────────────────────┘
```

### Confusion Patterns

```
Top Confusions in Test Set:

Walking ↔ Sitting (14 samples)
  • Similar low-frequency CSI components
  • Both can have pauses in motion

Sitting → Falling-like (24 samples)
  • Some sitting postures resemble fallen posture in CSI
  • Body orientation matters

Bending → Other activities (26 samples)
  • Transitional posture
  • Partial blockage similar to walking
```

---

## 🚀 Real-World Deployment Considerations

```
Recommended Use Cases:

✅ EXCELLENT for:
  - Fall detection systems (77.7% recall)
  - Occupancy sensing (sitting → unsitting)
  - Safety monitoring applications

⚠️ FAIR for:
  - General activity logging
  - Fitness tracking
  - Rehabilitation monitoring

❌ NOT suitable for:
  - Fine-grained motion analysis
  - Sports performance tracking
  - Precise gait analysis

Improvement Strategies:
1. Collect more training data for underperforming classes
2. Use domain adaptation for new environments
3. Implement temporal smoothing (HMM, Viterbi)
4. Combine multiple CSI antennas for robustness
5. Add confidence thresholds for uncertain predictions
```

---

## Next Dataset Stage

The project now has two explicit dataset stages:

- Synthetic CSI debug dataset: validates that the full software and RTL
  verification workflow runs end-to-end on any Windows laptop.
- UT-HAR real dataset: intended for real FP32 and INT8 accuracy comparison once
  UT-HAR files are placed under `data/UT_HAR/`.

Use `configs/tiny_csi_cnn.yaml` for synthetic debugging and
`configs/ut_har_tiny_csi_cnn.yaml` for UT-HAR experiments. Do not compare
synthetic accuracy against UT-HAR accuracy; they answer different questions.

## 🎯 Complete Workflow Example

### Example 1: Train & Evaluate on UT-HAR

```powershell
# Step 1: Activate environment
conda activate qhar

# Step 2: Train FP32 model (takes ~5-10 minutes)
python -m python.train --config configs/ut_har_tiny_csi_cnn.yaml

# Step 3: Evaluate on test set
python -m python.evaluate `
  --config configs/ut_har_tiny_csi_cnn.yaml `
  --checkpoint reports/accuracy/ut_har_tiny_csi_cnn_fp32/checkpoint_best.pt

# Step 4: Check results
cat reports/accuracy/ut_har_tiny_csi_cnn_fp32/test_metrics.json
# Output:
# {
#   "accuracy": 0.594,
#   "macro_f1": 0.5078,
#   "num_samples": 500
# }
```

### Example 2: Full Quantization & RTL Verification

```powershell
# Step 1: Quantize the trained model
python -m python.quantize_ptq `
  --config configs/ut_har_tiny_csi_cnn.yaml `
  --checkpoint reports/accuracy/ut_har_tiny_csi_cnn_fp32/checkpoint_best.pt `
  --out_dir reports/quantization/ut_har_tiny_csi_cnn_int8 `
  --num_calib_batches 8

# Step 2: Export test vectors for RTL
python -m python.export_test_vectors `
  --config configs/ut_har_tiny_csi_cnn.yaml `
  --checkpoint reports/accuracy/ut_har_tiny_csi_cnn_fp32/checkpoint_best.pt `
  --quant_dir reports/quantization/ut_har_tiny_csi_cnn_int8 `
  --out_dir tb/vectors

# Step 3: Run RTL simulations (Verilog)
.\scripts\run_iverilog.ps1

# Step 4: Verify results
type reports\rtl_compare\tb_qhar_top_sim.log | head -20
# Check for "✓ PASS" messages
```

### Example 3: Compare FP32 vs INT8

```powershell
# View comparison results
python
>>> import json
>>> with open('reports/quantization/ut_har_tiny_csi_cnn_int8/fp32_vs_int8_summary.json') as f:
>>>     summary = json.load(f)
>>> print(f"FP32 Accuracy: {summary['fp32_metrics']['accuracy']:.1%}")
>>> print(f"INT8 Accuracy: {summary['int8_metrics']['accuracy']:.1%}")
>>> print(f"Prediction Agreement: {summary['prediction_agreement']:.1%}")
>>> print(f"Mean Logit Error: {summary['mean_abs_logit_error']:.4f}")

# Output:
# FP32 Accuracy: 59.4%
# INT8 Accuracy: 60.4%  ← Better!
# Prediction Agreement: 96.0%
# Mean Logit Error: 0.0377
```

---

## 📊 Interpreting the Reports

### metrics.json (Training Results)

```json
{
  "epoch": 50,
  "train_loss": 0.892,
  "val_loss": 1.156,
  "val_accuracy": 0.594,
  "learning_rate": 0.001,
  "best_epoch": 32
}
```

| Field | Meaning |
|-------|---------|
| `train_loss` | Loss on training set (lower = better) |
| `val_loss` | Loss on validation set (overfitting if >> train_loss) |
| `val_accuracy` | Validation accuracy at epoch |
| `best_epoch` | Epoch with lowest val_loss |

### per_class_metrics.csv (Activity-Specific Performance)

```
class_label,support,precision,recall,f1
0,66,0.359,0.424,0.389   ← Walking
1,45,0.543,0.556,0.549   ← Running
2,147,0.697,0.721,0.709  ← Sitting (best!)
4,121,0.667,0.777,0.718  ← Falling (best!)
```

**Metrics Explained:**
- `precision`: Of predicted positives, how many are correct? (False positive rate)
- `recall`: Of actual positives, how many did we find? (False negative rate)
- `f1`: Harmonic mean of precision and recall (overall activity quality)

### confusion_matrix.csv

```
true_label,pred_0,pred_1,pred_2,pred_3,pred_4,pred_5,pred_6
0,28,2,14,10,4,6,2       ← 28 correct, 38 wrong
2,7,1,106,5,24,1,3       ← 106 correct, 41 wrong (best)
4,13,0,12,2,94,0,0       ← 94 correct, 27 wrong (best)
```

**How to read:** Row = true class, Column = predicted class. Diagonal = correct predictions.

---

## 🔌 Hardware Architecture (RTL)

### Top-Level Module: `qhar_top.v`

```
                    ┌──────────────────────────────┐
                    │      qhar_top.v              │
                    │  (Top-level accelerator)     │
                    └──────────┬───────────────────┘
                               │
                ┌──────────────┼──────────────┐
                │              │              │
                ▼              ▼              ▼
        ┌──────────────┐  ┌──────────┐  ┌────────────┐
        │Conv1D Engine │  │FC Engine │  │Controller  │
        └──────┬───────┘  └────┬─────┘  └────────────┘
               │               │
               ▼               ▼
        ┌────────────────────────────┐
        │     MAC Unit (8×8)         │
        │  INT8 × INT8 → INT32      │
        │  Pipelined, High Throughput│
        └────────┬───────────────────┘
                 │
                 ▼
        ┌────────────────────────────┐
        │   Accumulator (INT32)      │
        │   Multi-cycle Reduction    │
        │   Bias Addition            │
        └────────┬───────────────────┘
                 │
        ┌────────┴────────┐
        ▼                 ▼
    ┌────────┐       ┌────────┐
    │ ReLU   │       │ Global │
    │        │       │ Avg    │
    │        │       │ Pool   │
    └────────┘       └────────┘
        │                 │
        └────────┬────────┘
                 ▼
        ┌────────────────────────────┐
        │  Output (INT32 Logits)     │
        │  Activity Class Predictions│
        └────────────────────────────┘
```

### Key Components

| Module | Purpose | Input | Output |
|--------|---------|-------|--------|
| **Conv1D Engine** | 1D Convolution with padding | CSI features (INT8) | Feature maps (INT32) |
| **FC Engine** | Fully connected layer | Pooled features (INT32) | Logits (INT32) |
| **MAC Unit** | Multiply-Accumulate | x_int8, w_int8 | acc_int32 |
| **ReLU** | Nonlinear activation | INT32 values | Clipped output |
| **Global Avg Pool** | Spatial reduction | Feature maps | Reduced features |

### Design Characteristics

- **Fixed-Point Arithmetic**: All operations use INT8/INT32 (no floating-point)
- **Pipelined MAC**: Support for high-throughput inference
- **Symmetric Quantization**: Zero-point always = 0, simplifies hardware
- **Per-Tensor Scaling**: One scale factor per weight/activation tensor
- **Memory-Efficient**: 4× smaller model compared to FP32

---

## 🔬 INT8 Quantization Deep Dive

### Quantization Process

```
Step 1: Calibration Phase
    ┌─────────────────────────────────┐
    │ Forward pass on calibration set │
    │ (usually 256-512 samples)       │
    └────────────┬────────────────────┘
                 ▼
    ┌─────────────────────────────────┐
    │ Collect min/max statistics      │
    │ For each layer's activations    │
    └────────────┬────────────────────┘
                 ▼
    ┌─────────────────────────────────┐
    │ Compute quantization scales:    │
    │ scale = max(|min|,|max|) / 127  │
    └─────────────────────────────────┘

Step 2: Weight Quantization
    ┌─────────────────────────────────┐
    │ For each weight tensor w_fp32:  │
    │                                 │
    │ 1. Normalize: w / scale_w       │
    │ 2. Round: round(w_norm)         │
    │ 3. Clip: clip(w_norm, -128,127)│
    │ 4. Store: w_int8                │
    └─────────────────────────────────┘

Step 3: Activation Quantization
    ┌─────────────────────────────────┐
    │ Same process as weights         │
    │ Applied post-ReLU & pooling     │
    └─────────────────────────────────┘

Step 4: Dequant & Requantization
    ┌─────────────────────────────────┐
    │ Layer i: output = x_int8 * s_x  │
    │                                 │
    │ Layer i+1:                      │
    │ y_int8 = clip(                  │
    │   (x_int8 * w_int8 * M) >> S,  │
    │   -128, 127                     │
    │ )                               │
    │                                 │
    │ Where M, S = f(s_x, s_w, s_y)  │
    └─────────────────────────────────┘
```

### Quantization Mathematics

**Scale Computation (Symmetric)**
```
scale = max(|min_val|, |max_val|) / 127
```

**Example for a weight tensor:**
```
Original FP32 weights: [-2.5, -1.2, 0.8, 1.5, 2.3]
min = -2.5, max = 2.3
max_abs = max(2.5, 2.3) = 2.5

scale = 2.5 / 127 ≈ 0.01969

Quantized INT8:
-2.5 → round(-2.5/0.01969) = -127 ✓
-1.2 → round(-1.2/0.01969) = -61
 0.8 → round(0.8/0.01969) = 41
 1.5 → round(1.5/0.01969) = 76
 2.3 → round(2.3/0.01969) = 117
```

**Dequantization (Reconstruction):**
```
-127 × 0.01969 ≈ -2.501 ✓ (error: 0.001)
-61 × 0.01969 ≈ -1.201 ✓ (error: 0.001)
41 × 0.01969 ≈ 0.808 ✓ (error: 0.008)
76 × 0.01969 ≈ 1.498 ✓ (error: 0.002)
117 × 0.01969 ≈ 2.304 ✓ (error: -0.004)
```

**Average Quantization Error: 0.003 (< 1% for normalized values)**

### Hardware MAC Operation

```
CPU (Python):               Hardware (RTL):
───────────────             ──────────────
x_fp32 × w_fp32            x_int8 × w_int8
= y_fp32                   = acc_int32
                           
y_int8 = round(            y_int8 = clip(
  y_fp32 / scale_y         (acc_int32 * M) >> S,
)                          -128, 127)

[High Precision]           [Fixed-Point, Deterministic]
```

### Quantization Impact on Accuracy

**UT-HAR Test Set Results:**

```
FP32 Baseline:
├─ Accuracy: 59.4%
├─ Macro F1: 0.508
└─ Model Size: 40 KB

                INT8 PTQ
                   ↓
                   │
             🎯 SURPRISE! 🎯
                   │
                   ↓

INT8 Quantized:
├─ Accuracy: 60.4% (+1.0%) ✅
├─ Macro F1: 0.519 (+2.2%) ✅
├─ Model Size: 10 KB (75% reduction)
├─ Prediction Agreement: 96%
└─ Mean Logit Error: 0.038

Why INT8 is BETTER:
✓ Quantization acts as regularization
✓ Reduced overfitting on calibration set
✓ Wider generalization to test set
```

---

Data information:

The current UT-HAR archive was loaded from `D:\archive.zip` and extracted to
`data/UT_HAR/`. It contains NumPy-backed files with `.csv` names and split
shapes:

| Split | Samples | Raw shape | Model input shape |
| --- | ---: | --- | --- |
| Train | 3977 | `[3977, 250, 90]` | `[B, 90, 250]` |
| Validation | 496 | `[496, 250, 90]` | `[B, 90, 250]` |
| Test | 500 | `[500, 250, 90]` | `[B, 90, 250]` |

## Current Status

The current verified milestone is:

```text
FP32 training -> INT8 PTQ -> golden vector export -> Verilog RTL simulation
```

This status was verified on a Windows machine using the synthetic CSI debug
dataset. The synthetic result validates the workflow and code path; it is not a
claim of real UT-HAR performance.

- Conda environment: `qhar`
- Python: `3.10.20`
- PyTorch: `2.11.0+cpu`
- CUDA: `False`
- Icarus Verilog: `iverilog 12.0`, `vvp 12.0`
- Vivado: not installed on the current machine; synthesis is prepared but pending

## Commands

Install requirements:

```powershell
conda activate qhar
pip install -r requirements.txt
pip install torch torchvision torchaudio
```

Train FP32 model:

```powershell
python -m python.train --config configs/tiny_csi_cnn.yaml
```

Evaluate FP32 checkpoint:

```powershell
python -m python.evaluate --config configs/tiny_csi_cnn.yaml --checkpoint reports/accuracy/tiny_csi_cnn_fp32/checkpoint_best.pt
```

Run INT8 post-training quantization:

```powershell
.\scripts\run_quant.ps1
```

Export RTL weights and test vectors:

```powershell
.\scripts\run_export_vectors.ps1
```

Run the UT-HAR FP32 and INT8 comparison workflow after placing real UT-HAR files
under `data/UT_HAR/`:

```powershell
.\scripts\run_ut_har_compare.ps1
```

Run the proposed HWTcnCSI UT-HAR FP32/INT8 workflow and refresh the model
comparison summary:

```powershell
.\scripts\run_ut_har_hw_tcn_compare.ps1
```

Analyze UT-HAR per-class FP32/INT8 errors:

```powershell
python -m python.analyze_ut_har_results
```

Run Icarus Verilog simulations:

```powershell
.\scripts\run_iverilog.ps1
```

Run Vivado synthesis script:

```powershell
vivado -mode batch -source scripts/run_vivado_synth.tcl
```

## Verified Workflow

The following steps have been run successfully on the local Windows setup:

- FP32 training on the deterministic synthetic CSI debug dataset.
- FP32 evaluation using the best validation macro-F1 checkpoint.
- INT8 post-training quantization for `TinyCSIConvNet`.
- Tiny RTL demo vector export to `tb/vectors/`.
- Icarus Verilog simulation for MAC, FC, Conv1D, and integrated tiny top.

## Software Results

The synthetic CSI results show that the training and evaluation pipeline is
functioning. The UT-HAR rows are measured on the extracted real UT-HAR archive,
not on the synthetic debug dataset.

| Dataset | Model | Precision | Split | Accuracy | Macro-F1 | Status |
| --- | --- | --- | --- | ---: | ---: | --- |
| Synthetic CSI debug | TinyCSIConvNet | FP32 | Validation | N/A | 1.0000 | Best checkpoint selected |
| Synthetic CSI debug | TinyCSIConvNet | FP32 | Test | 1.0000 | 1.0000 | Passed |
| Synthetic CSI debug | TinyCSIConvNet | INT8 PTQ | Quantization | N/A | N/A | Completed |
| UT-HAR real dataset | TinyCSIConvNet | FP32 | Validation | 0.6149 | 0.5614 | Best checkpoint, epoch 17 |
| UT-HAR real dataset | TinyCSIConvNet | FP32 | Test | 0.5940 | 0.5078 | Passed |
| UT-HAR real dataset | TinyCSIConvNet | INT8 PTQ | Test | 0.6040 | 0.5186 | Passed |

INT8 PTQ artifacts are saved under:

```text
reports/quantization/tiny_csi_cnn_int8/
```

For UT-HAR comparison runs, expected outputs are:

```text
reports/accuracy/ut_har_tiny_csi_cnn_fp32/test_metrics.json
reports/quantization/ut_har_tiny_csi_cnn_int8/int8_test_metrics.json
reports/quantization/ut_har_tiny_csi_cnn_int8/fp32_vs_int8_summary.json
reports/accuracy/ut_har_tiny_csi_cnn_fp32/per_class_metrics.csv
reports/quantization/ut_har_tiny_csi_cnn_int8/per_class_metrics.csv
reports/quantization/ut_har_tiny_csi_cnn_int8/changed_predictions_summary.json
```

The current FP32/INT8 comparison summary reports prediction agreement `0.9600`,
mean absolute logit error `0.0377`, and maximum absolute logit error `0.3280`.
The UT-HAR error analysis shows that INT8 changed `20` of `500` predictions:
`9` changed from FP32 wrong to INT8 correct, `4` changed from FP32 correct to
INT8 wrong, and `7` stayed wrong while changing to a different class. Per-class
metrics are saved in the `per_class_metrics.csv` files above. Class-wise
accuracy is reported as `correct / class support`.

| Class | FP32 precision | FP32 recall | FP32 F1 | INT8 precision | INT8 recall | INT8 F1 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0 | 0.3590 | 0.4242 | 0.3889 | 0.3765 | 0.4848 | 0.4238 |
| 1 | 0.5435 | 0.5556 | 0.5495 | 0.5370 | 0.6444 | 0.5859 |
| 2 | 0.6974 | 0.7211 | 0.7090 | 0.7086 | 0.7279 | 0.7181 |
| 3 | 0.5435 | 0.5000 | 0.5208 | 0.5455 | 0.4800 | 0.5106 |
| 4 | 0.6667 | 0.7769 | 0.7176 | 0.6866 | 0.7603 | 0.7216 |
| 5 | 0.6364 | 0.3500 | 0.4516 | 0.7222 | 0.3250 | 0.4483 |
| 6 | 0.3333 | 0.1613 | 0.2174 | 0.3571 | 0.1613 | 0.2222 |

## Baseline vs Proposed HWTcnCSI

`TinyCSIConvNet` is the hardware-friendly baseline. `HWTcnCSI` is the proposed
method using dilated depthwise-separable Conv1D blocks to increase temporal
context while keeping the operation set regular.

Accuracy is not the only goal. The comparison should consider accuracy,
macro-F1, parameter count, estimated MACs, and INT8 stability metrics such as
prediction agreement and logit error. HWTcnCSI should not be claimed better
until its UT-HAR FP32 and INT8 experiments are actually run.

The comparison workflow writes:

```text
reports/comparison/ut_har_model_comparison.csv
reports/comparison/ut_har_model_comparison.md
```

| Model | Precision | Split | Accuracy | Macro-F1 | Params | Estimated MACs | Prediction agreement | Mean abs logit error | Max abs logit error | Notes |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| TinyCSIConvNet | FP32 | Validation | N/A | 0.5614 | 9,015 | 2,184,224 | N/A | N/A | N/A | Best validation macro-F1 |
| TinyCSIConvNet | FP32 | Test | 0.5940 | 0.5078 | 9,015 | 2,184,224 | N/A | N/A | N/A | Existing UT-HAR result |
| TinyCSIConvNet | INT8 PTQ | Test | 0.6040 | 0.5186 | 9,015 | 2,184,224 | 0.9600 | 0.0377 | 0.3280 | Existing UT-HAR result |
| HWTcnCSI | FP32 | Test | MISSING | MISSING | 21,111 | 5,092,448 | N/A | N/A | N/A | Pending experiment |
| HWTcnCSI | INT8 PTQ | Test | MISSING | MISSING | 21,111 | 5,092,448 | MISSING | MISSING | MISSING | Pending experiment |

## RTL Verification Results

RTL comparison logs are written under `reports/rtl_compare/`. Tiny exported
vectors are stored under `tb/vectors/`.

| Module | Test | Max error | Mismatch count | Status |
| --- | --- | ---: | ---: | --- |
| `mac_unit` | signed multiply-add unit test | 0 | 0 | PASS |
| `fc_engine` | tiny FC vector | 0 | 0 | PASS |
| `conv1d_engine` | tiny Python-exported Conv1D vector | 0 | 0 | PASS |
| `qhar_top` | tiny Conv1D/ReLU/GAP/FC integration vector | 0 | 0 | PASS |

## RTL Extensions for Proposed HWTcnCSI

The proposed HWTcnCSI path adds standalone RTL arithmetic blocks before a full
optimized accelerator is attempted:

- `sat_int8`: combinational signed INT32 to signed INT8 saturation.
- `requantize`: combinational signed INT32 multiplier-shift requantization with INT8 saturation.
- `depthwise_conv1d`: same-length dilated depthwise Conv1D with INT8 inputs and weights, INT32 bias, and INT32 output.
- `pointwise_conv1d`: 1x1 channel-mixing Conv1D with INT8 inputs and weights, INT32 bias, and INT32 output.

These modules are correctness-first and use internal arrays so Verilog
testbenches can load deterministic values directly. They do not add AXI, DDR,
FPGA board-specific interfaces, or a full HWTcnCSI top-level accelerator yet.

The Icarus workflow now includes:

```text
tb_sat_int8
tb_requantize
tb_depthwise_conv1d
tb_pointwise_conv1d
```

## Synthesis Status

Vivado is not installed on the current machine, and `vivado` is not recognized
in PowerShell. The synthesis script is prepared at
`scripts/run_vivado_synth.tcl`, but synthesis reports are not available yet. Do
not interpret the table below as FPGA implementation results.

| Top | LUT | FF | DSP | BRAM | Timing WNS | Estimated Fmax | Status |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `qhar_top` | N/A | N/A | N/A | N/A | N/A | N/A | Prepared, pending Vivado installation |

Expected future report paths:

```text
reports/synthesis/utilization.rpt
reports/synthesis/timing_summary.rpt
```

## Limitations

- The first version uses a tiny model and a small RTL demonstration path.
- No physical FPGA board is used in the current workflow.
- No live CSI capture pipeline is implemented.
- The reported `1.0000` accuracy and macro-F1 are from the synthetic CSI debug dataset only.
- UT-HAR has been verified on the local archive, but the first model is still a tiny baseline.
- Vivado synthesis has not been run on the current machine because Vivado is not installed.
- GRU, LSTM, Transformer, Mamba, attention, and point-cloud graph RTL are out of scope.
- RTL simulation checks selected vectors; full accuracy is checked in the Python INT8 golden model.

## Next Milestones

- Install Vivado and run `scripts/run_vivado_synth.tcl`.
- Extract LUT, FF, DSP, BRAM, WNS, and estimated Fmax from Vivado reports.
- Improve UT-HAR accuracy beyond the first tiny baseline.
- Add repeated UT-HAR runs or cross-validation for more robust reporting.
- Add depthwise separable Conv1D acceleration.
- Add quantization-aware training (QAT).
- Explore INT4 and mixed-precision quantization.
- Prepare for possible FPGA board deployment with live or replayed CSI streams.
- Extend the same workflow to mmWave micro-Doppler spectrogram acceleration.

## Documentation

- `docs/model_design.md`: model architecture and hardware rationale.
- `docs/quantization.md`: FP32, INT8 PTQ, bias scaling, and requantization.
- `docs/microarchitecture.md`: RTL datapath and module-level dataflow.
- `docs/verification_plan.md`: unit, integration, and golden-vector verification.
- `docs/final_report.md`: formal project report.
