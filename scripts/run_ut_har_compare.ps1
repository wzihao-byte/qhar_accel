param(
    [string]$Config = "configs/ut_har_tiny_csi_cnn.yaml",
    [string]$Checkpoint = "reports/accuracy/ut_har_tiny_csi_cnn_fp32/checkpoint_best.pt",
    [string]$QuantDir = "reports/quantization/ut_har_tiny_csi_cnn_int8",
    [int]$NumCalibBatches = 8,
    [int]$MaxLayerDumpSamples = 4
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

Write-Host "Running UT-HAR FP32 training..."
python -m python.train --config $Config

Write-Host "Running UT-HAR FP32 evaluation..."
python -m python.evaluate --config $Config --checkpoint $Checkpoint

Write-Host "Running UT-HAR INT8 post-training quantization..."
python -m python.quantize_ptq `
  --config $Config `
  --checkpoint $Checkpoint `
  --out_dir $QuantDir `
  --num_calib_batches $NumCalibBatches

Write-Host "Running UT-HAR INT8 golden evaluation and FP32/INT8 comparison..."
python -m python.golden_int8 `
  --config $Config `
  --checkpoint $Checkpoint `
  --quant_dir $QuantDir `
  --out_dir $QuantDir `
  --max_layer_dump_samples $MaxLayerDumpSamples

Write-Host "Done. Key outputs:"
Write-Host "  FP32 metrics: $RepoRoot\reports\accuracy\ut_har_tiny_csi_cnn_fp32\test_metrics.json"
Write-Host "  INT8 metrics: $RepoRoot\$QuantDir\int8_test_metrics.json"
Write-Host "  FP32 vs INT8 summary: $RepoRoot\$QuantDir\fp32_vs_int8_summary.json"
