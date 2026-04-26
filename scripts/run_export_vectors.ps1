param(
    [string]$Config = "configs/tiny_csi_cnn.yaml",
    [string]$Checkpoint = "reports/accuracy/tiny_csi_cnn_fp32/checkpoint_best.pt",
    [string]$QuantDir = "reports/quantization/tiny_csi_cnn_int8",
    [string]$OutDir = "tb/vectors",
    [int]$NumSamples = 8
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

python -m python.export_weights --quant_dir $QuantDir --out_dir $OutDir
python -m python.export_test_vectors --config $Config --checkpoint $Checkpoint --quant_dir $QuantDir --out_dir $OutDir --num_samples $NumSamples
