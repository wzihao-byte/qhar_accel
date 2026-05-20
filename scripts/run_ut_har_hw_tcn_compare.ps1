param(
    [string]$Config = "configs/ut_har_hw_tcn_csi.yaml",
    [string]$Checkpoint = "reports/accuracy/ut_har_hw_tcn_csi_fp32/checkpoint_best.pt",
    [string]$QuantDir = "reports/quantization/ut_har_hw_tcn_csi_int8",
    [int]$NumCalibBatches = 8,
    [int]$MaxLayerDumpSamples = 4,
    [ValidateSet("float", "hardware", "hardware_round")]
    [string]$RequantMode = "float"
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

Write-Host "Running UT-HAR HWTcnCSI FP32 training..."
python -m python.train --config $Config

Write-Host "Running UT-HAR HWTcnCSI FP32 evaluation..."
python -m python.evaluate `
  --config $Config `
  --checkpoint $Checkpoint

Write-Host "Running UT-HAR HWTcnCSI INT8 post-training quantization..."
python -m python.quantize_ptq `
  --config $Config `
  --checkpoint $Checkpoint `
  --out_dir $QuantDir `
  --num_calib_batches $NumCalibBatches

Write-Host "Running UT-HAR HWTcnCSI INT8 golden evaluation and FP32/INT8 comparison..."
python -m python.golden_int8 `
  --config $Config `
  --checkpoint $Checkpoint `
  --quant_dir $QuantDir `
  --out_dir $QuantDir `
  --requant_mode $RequantMode `
  --max_layer_dump_samples $MaxLayerDumpSamples

Write-Host "Summarizing TinyCSIConvNet vs HWTcnCSI comparison..."
python -m python.summarize_model_comparison

Write-Host "Done. Key outputs:"
Write-Host "  HWTcnCSI FP32 metrics: $RepoRoot\reports\accuracy\ut_har_hw_tcn_csi_fp32\test_metrics.json"
Write-Host "  HWTcnCSI INT8 metrics: $RepoRoot\$QuantDir\int8_test_metrics.json"
Write-Host "  HWTcnCSI FP32 vs INT8 summary: $RepoRoot\$QuantDir\fp32_vs_int8_summary.json"
Write-Host "  Model comparison CSV: $RepoRoot\reports\comparison\ut_har_model_comparison.csv"
Write-Host "  Model comparison Markdown: $RepoRoot\reports\comparison\ut_har_model_comparison.md"
