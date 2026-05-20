param(
    [int]$Seed = 42,
    [string]$Config = "configs/ntu_fi_hw_tcn_csi.yaml",
    [switch]$ForceTrain
)

# Stage 9 NTU-Fi HAR cross-dataset runner for HWTcnCSI:
#   1. FP32 train (uses the seed inside the YAML; pass -Seed to record only).
#   2. Evaluate on the NTU-Fi test split.
#   3. INT8 PTQ.
#   4. INT8 golden simulation (FP32 vs INT8 agreement).
# The script is deliberately small -- the existing python.train /
# python.evaluate / python.quantize_ptq / python.golden_int8 entry points
# already read num_classes / channels / time_steps from the config, so this
# wrapper just chains them.

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

$Fp32Dir = Join-Path $RepoRoot "reports\accuracy\ntu_fi_hw_tcn_csi_fp32"
$Int8Dir = Join-Path $RepoRoot "reports\quantization\ntu_fi_hw_tcn_csi_int8"
New-Item -ItemType Directory -Force -Path $Fp32Dir | Out-Null
New-Item -ItemType Directory -Force -Path $Int8Dir | Out-Null

$ckptPath = Join-Path $Fp32Dir "checkpoint_best.pt"

$needsTrain = $ForceTrain -or -not (Test-Path $ckptPath)
if ($needsTrain) {
    Write-Host "[ntu_fi] FP32 training (config seed=${Seed})"
    & python -m python.train --config $Config
    if ($LASTEXITCODE -ne 0) { throw "FP32 training failed." }
} else {
    Write-Host "[ntu_fi] FP32 checkpoint exists at $ckptPath; skipping train (pass -ForceTrain to rerun)."
}

Write-Host "[ntu_fi] FP32 test evaluation"
& python -m python.evaluate --config $Config --checkpoint $ckptPath
if ($LASTEXITCODE -ne 0) { throw "FP32 evaluation failed." }

Write-Host "[ntu_fi] PTQ"
& python -m python.quantize_ptq --config $Config --checkpoint $ckptPath --out_dir $Int8Dir --num_calib_batches 8
if ($LASTEXITCODE -ne 0) { throw "PTQ failed." }

Write-Host "[ntu_fi] INT8 golden evaluation"
& python -m python.golden_int8 `
    --config $Config `
    --checkpoint $ckptPath `
    --quant_dir $Int8Dir `
    --out_dir $Int8Dir `
    --max_layer_dump_samples 0
if ($LASTEXITCODE -ne 0) { throw "INT8 golden eval failed." }

# Summary row pulled from the FP32 + INT8 test metrics.
$Fp32MetricsPath = Join-Path $Fp32Dir "test_metrics.json"
$Int8MetricsPath = Join-Path $Int8Dir "int8_test_metrics.json"

if ((Test-Path $Fp32MetricsPath) -and (Test-Path $Int8MetricsPath)) {
    $Fp32 = Get-Content -Raw $Fp32MetricsPath | ConvertFrom-Json
    $Int8 = Get-Content -Raw $Int8MetricsPath | ConvertFrom-Json
    Write-Host ""
    Write-Host "==== NTU-Fi HAR cross-dataset summary (seed=${Seed}) ===="
    Write-Host ("  FP32 test  acc={0:F4}  macro_f1={1:F4}" -f [double]$Fp32.accuracy, [double]$Fp32.macro_f1)
    Write-Host ("  INT8 test  acc={0:F4}  macro_f1={1:F4}" -f [double]$Int8.accuracy, [double]$Int8.macro_f1)
}
