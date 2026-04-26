# Data

Place real WiFi CSI datasets under this directory. The project can also run
without real data by using the deterministic synthetic CSI dataset.

## UT-HAR Layout

Put UT-HAR files under:

```text
data/UT_HAR/
```

The loader supports either numpy split files:

```text
data/UT_HAR/train_data.npy
data/UT_HAR/train_label.npy
data/UT_HAR/val_data.npy
data/UT_HAR/val_label.npy
data/UT_HAR/test_data.npy
data/UT_HAR/test_label.npy
```

Or CSV folders:

```text
data/UT_HAR/data/*.csv
data/UT_HAR/label/*.csv
```

Some UT-HAR archives use `.csv` filenames for NumPy binary arrays. The loader
detects NumPy file headers automatically, so files such as `data/X_train.csv`
with shape `[3977, 250, 90]` are supported.

The current local archive from `D:\archive.zip` was extracted into this layout:

```text
data/UT_HAR/data/X_train.csv   shape [3977, 250, 90]
data/UT_HAR/data/X_val.csv     shape [496, 250, 90]
data/UT_HAR/data/X_test.csv    shape [500, 250, 90]
data/UT_HAR/label/y_train.csv  shape [3977]
data/UT_HAR/label/y_val.csv    shape [496]
data/UT_HAR/label/y_test.csv   shape [500]
```

The expected CSI tensor layout is either `[B, C, T]` or `[B, T, C]`.
Typical UT-HAR-like arrays shaped `[B, 250, 90]` are converted to
`[B, 90, 250]` for PyTorch Conv1D models.

Labels may be zero-based integer class IDs, one-based integer class IDs, or
one-hot rows. One-based labels are shifted to zero-based IDs automatically.

## Synthetic Data

Use `dataset_name="synthetic"` while developing or debugging without UT-HAR
files. It creates deterministic train/val/test splits with 7 classes,
90 channels, and 250 time steps:

```python
from datasets import get_dataloaders

loaders = get_dataloaders(
    dataset_name="synthetic",
    data_root="data",
    batch_size=32,
    num_workers=0,
    seed=1234,
)
```

If `dataset_name="ut_har"` is selected and files are missing, the loader will
print the expected layout and suggest using the synthetic dataset for debugging.

## Running UT-HAR Experiments

After placing real UT-HAR files under `data/UT_HAR/`, run:

```powershell
.\scripts\run_ut_har_compare.ps1
```

This performs:

```text
UT-HAR FP32 training -> FP32 test evaluation -> INT8 PTQ -> INT8 golden evaluation
```

The key comparison files are:

```text
reports/accuracy/ut_har_tiny_csi_cnn_fp32/test_metrics.json
reports/quantization/ut_har_tiny_csi_cnn_int8/int8_test_metrics.json
reports/quantization/ut_har_tiny_csi_cnn_int8/fp32_vs_int8_summary.json
```

Synthetic CSI results should be treated as workflow validation only. Real
accuracy claims should come from the UT-HAR outputs above.
