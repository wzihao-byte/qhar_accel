# Windows Installation

This package is developed and tested primarily from PowerShell on Windows.

## Python Environment

Use Python 3.10 or later:

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
pip install -r requirements.txt
python scripts/check_env.py
```

If using Conda, create a clean environment and avoid auto-activation issues
from unrelated shell profiles:

```powershell
conda create -n qhar python=3.10
conda activate qhar
pip install -r requirements.txt
python scripts/check_env.py
```

## PowerShell Execution Policy

If scripts are blocked:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_int8_eval.ps1
```

## Optional RTL And PPA Tools

Icarus Verilog is required for RTL simulation:

```powershell
iverilog -V
vvp -V
```

Vivado is required for local synthesis and implementation reproduction. The
committed reports can be reviewed without Vivado.

Known local Vivado paths checked by the scripts:

```text
D:\2025.2\Vivado\bin\vivado.bat
C:\Xilinx\Vivado\2025.2\bin\vivado.bat
C:\Xilinx\Vivado\2024.2\bin\vivado.bat
```

## First Verification Commands

```powershell
python scripts/check_env.py
python scripts/run_qhar_pro_smoke.py
.\scripts\run_int8_eval.ps1
```

Run Icarus and Vivado only after confirming those tools are installed.
