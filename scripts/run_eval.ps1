param(
    [string]$Config = "configs/tiny_csi_cnn.yaml",
    [string]$Checkpoint = "reports/accuracy/tiny_csi_cnn_fp32/checkpoint_best.pt"
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

python -m python.evaluate --config $Config --checkpoint $Checkpoint
