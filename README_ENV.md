# Windows Environment Setup

This guide fixes the local setup blockers for running Q-HAR-Accel on Windows:

- Missing conda environment `qhar`
- Missing PyTorch in the active Python environment
- Missing Icarus Verilog tools in `PATH`

All commands below are intended for Windows PowerShell from the repository root.

```powershell
cd C:\Users\Howie\Desktop\qhar_accel
```

## 1. Create Conda Environment

Create a clean Python 3.10 environment:

```powershell
conda create -n qhar python=3.10 -y
conda activate qhar
python --version
```

Expected Python version should start with `3.10`.

## 2. Install Python Requirements

Install the project dependencies:

```powershell
python -m pip install --upgrade pip
python -m pip install -r requirements.txt
```

If PyTorch is not installed correctly by `requirements.txt`, install the CPU build explicitly:

```powershell
python -m pip install torch torchvision torchaudio --index-url https://download.pytorch.org/whl/cpu
```

Verify PyTorch:

```powershell
python -c "import torch; print(torch.__version__); print(torch.cuda.is_available())"
```

For this no-hardware workflow, `False` for CUDA is fine.

## 3. Install Icarus Verilog

Install Icarus Verilog for Windows using one of these options:

- Download a Windows installer from the official Icarus Verilog site or a trusted release mirror.
- Or install with a package manager such as Chocolatey, if available:

```powershell
choco install iverilog -y
```

After installation, close and reopen PowerShell so `PATH` updates are visible.

Verify the tools:

```powershell
iverilog -V
vvp -V
```

Both commands should print version information.

## 4. Rerun The Workflow

Activate the environment:

```powershell
conda activate qhar
```

Train:

```powershell
python -m python.train --config configs/tiny_csi_cnn.yaml
```

Evaluate:

```powershell
python -m python.evaluate `
  --config configs/tiny_csi_cnn.yaml `
  --checkpoint reports/accuracy/tiny_csi_cnn_fp32/checkpoint_best.pt
```

Quantize:

```powershell
python -m python.quantize_ptq `
  --config configs/tiny_csi_cnn.yaml `
  --checkpoint reports/accuracy/tiny_csi_cnn_fp32/checkpoint_best.pt `
  --out_dir reports/quantization/tiny_csi_cnn_int8 `
  --num_calib_batches 8
```

Export tiny RTL demo vectors:

```powershell
python -m python.export_test_vectors --tiny_rtl_demo --out_dir tb/vectors
```

Run Icarus Verilog simulations:

```powershell
.\scripts\run_iverilog.ps1
```

Simulation logs are written under:

```powershell
reports\rtl_compare\
```

## 5. Quick Health Check

Use this short checklist before rerunning the full flow:

```powershell
conda activate qhar
python -c "import torch; print(torch.__version__)"
iverilog -V
vvp -V
```

If all three commands work, the local environment is ready.
