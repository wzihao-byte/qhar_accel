param(
    [string]$Config = "configs/ut_har_hw_tcn_csi.yaml",
    [string]$Checkpoint = "reports/accuracy/ut_har_hw_tcn_csi_fp32/checkpoint_best.pt",
    [string]$QuantDir = "reports/quantization/ut_har_hw_tcn_csi_int8",
    [string]$OutDir = "",
    [ValidateSet("float", "hardware", "hardware_round")]
    [string]$RequantMode = "hardware_round",
    [int]$MaxLayerDumpSamples = 4,
    [switch]$FullPipeline
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

if ($FullPipeline) {
    Write-Host "[Q-HAR-Accel] Running full UT-HAR HWTcnCSI train/eval/PTQ/golden pipeline..."
    & powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_ut_har_hw_tcn_compare.ps1 `
        -Config $Config `
        -Checkpoint $Checkpoint `
        -QuantDir $QuantDir `
        -RequantMode $RequantMode `
        -MaxLayerDumpSamples $MaxLayerDumpSamples
    if ($LASTEXITCODE -ne 0) { throw "Full INT8 pipeline failed." }
    exit 0
}

if (-not $OutDir) {
    $OutDir = $QuantDir
}

foreach ($Path in @($Config, $Checkpoint, (Join-Path $QuantDir "quant_params.json"))) {
    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Required INT8 evaluation input missing: $Path. Use -FullPipeline to regenerate from training, or point -Checkpoint/-QuantDir at existing artifacts."
    }
}

Write-Host "[Q-HAR-Accel] Running HWTcnCSI INT8 golden evaluation..."
Write-Host "[Q-HAR-Accel] Config: $Config"
Write-Host "[Q-HAR-Accel] Checkpoint: $Checkpoint"
Write-Host "[Q-HAR-Accel] Quant dir: $QuantDir"
Write-Host "[Q-HAR-Accel] Requant mode: $RequantMode"

& python -m python.golden_int8 `
    --config $Config `
    --checkpoint $Checkpoint `
    --quant_dir $QuantDir `
    --out_dir $OutDir `
    --requant_mode $RequantMode `
    --max_layer_dump_samples $MaxLayerDumpSamples
if ($LASTEXITCODE -ne 0) { throw "INT8 golden evaluation failed." }

Write-Host "[PASS] INT8 golden evaluation completed."
Write-Host "[Q-HAR-Accel] Metrics: $OutDir\int8_test_metrics.json"
Write-Host "[Q-HAR-Accel] FP32/INT8 summary: $OutDir\fp32_vs_int8_summary.json"
