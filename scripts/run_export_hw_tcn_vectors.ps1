param(
    [string]$Config = "configs/ut_har_hw_tcn_csi.yaml",
    [string]$Checkpoint = "reports/accuracy/ut_har_hw_tcn_csi_fp32/checkpoint_best.pt",
    [string]$QuantDir = "reports/quantization/ut_har_hw_tcn_csi_int8",
    [string]$OutDir = "tb/vectors/hw_tcn_csi",
    [int]$NumSamples = 4,
    [ValidateSet("float", "hardware", "hardware_round")]
    [string]$RequantMode = "hardware_round"
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

python -m python.export_weights --quant_dir $QuantDir --out_dir $OutDir
python -m python.export_test_vectors --config $Config --checkpoint $Checkpoint --quant_dir $QuantDir --out_dir $OutDir --num_samples $NumSamples --requant_mode $RequantMode
