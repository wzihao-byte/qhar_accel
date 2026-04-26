param(
    [string]$Config = "configs/tiny_csi_cnn.yaml",
    [string]$Checkpoint = "reports/accuracy/tiny_csi_cnn_fp32/checkpoint_best.pt",
    [string]$OutDir = "reports/quantization/tiny_csi_cnn_int8",
    [int]$NumCalibBatches = 8
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

python -m python.quantize_ptq --config $Config --checkpoint $Checkpoint --out_dir $OutDir --num_calib_batches $NumCalibBatches
