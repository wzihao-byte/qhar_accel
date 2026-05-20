param(
    [int]$Seed = 42,
    [string]$Config = "configs/ut_har_hw_tcn_csi_unknown.yaml",
    [double]$FprTarget = 0.05,
    [switch]$ForceSynth,
    [switch]$ForceTrain
)

# Stage 10 Unknown-class runner.
#   1. Synthesize the 8th noactivity class under data/UT_HAR_unknown/ (if needed).
#   2. Train HWTcnCSI 8-class FP32.
#   3. Evaluate FP32 test split with per-class FPR/FNR (focus class=7).
#   4. Run PTQ + INT8 golden evaluation.
#   5. Print FPR_class7 against the target (default 0.05).

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

$Fp32Dir = Join-Path $RepoRoot "reports\accuracy\ut_har_hw_tcn_csi_unknown_fp32"
$Int8Dir = Join-Path $RepoRoot "reports\quantization\ut_har_hw_tcn_csi_unknown_int8"
$UnknownDataDir = Join-Path $RepoRoot "data\UT_HAR_unknown"
New-Item -ItemType Directory -Force -Path $Fp32Dir | Out-Null
New-Item -ItemType Directory -Force -Path $Int8Dir | Out-Null

$SynthFlag = if ($ForceSynth) { @("--force") } else { @() }
$needsSynth = $ForceSynth -or -not (Test-Path (Join-Path $UnknownDataDir "train_data.npy"))
if ($needsSynth) {
    Write-Host "[unknown] Synthesizing noactivity class to $UnknownDataDir"
    & python -m python.data_prep.synthesize_noactivity `
        --ut_har_root "data" `
        --out_root $UnknownDataDir `
        --seed $Seed `
        @SynthFlag
    if ($LASTEXITCODE -ne 0) { throw "synthesize_noactivity failed" }
} else {
    Write-Host "[unknown] Synthetic noactivity files exist; skipping synth (pass -ForceSynth to rerun)."
}

$ckptPath = Join-Path $Fp32Dir "checkpoint_best.pt"
$needsTrain = $ForceTrain -or -not (Test-Path $ckptPath)
if ($needsTrain) {
    Write-Host "[unknown] FP32 training (seed=$Seed)"
    & python -m python.train --config $Config
    if ($LASTEXITCODE -ne 0) { throw "training failed" }
} else {
    Write-Host "[unknown] FP32 checkpoint exists at $ckptPath; skipping train (pass -ForceTrain to rerun)."
}

Write-Host "[unknown] FP32 test evaluation with FPR on class 7"
& python -m python.evaluate --config $Config --checkpoint $ckptPath --report_fpr_on_class 7
if ($LASTEXITCODE -ne 0) { throw "FP32 evaluation failed" }

Write-Host "[unknown] PTQ"
& python -m python.quantize_ptq --config $Config --checkpoint $ckptPath --out_dir $Int8Dir --num_calib_batches 8
if ($LASTEXITCODE -ne 0) { throw "PTQ failed" }

Write-Host "[unknown] INT8 golden evaluation"
& python -m python.golden_int8 `
    --config $Config `
    --checkpoint $ckptPath `
    --quant_dir $Int8Dir `
    --out_dir $Int8Dir `
    --max_layer_dump_samples 0
if ($LASTEXITCODE -ne 0) { throw "INT8 golden eval failed" }

# Parse FPR for class 7 out of the FP32 test_metrics.json.
$Fp32MetricsPath = Join-Path $Fp32Dir "test_metrics.json"
$Fp32Metrics = Get-Content -Raw $Fp32MetricsPath | ConvertFrom-Json
$PerClass = $Fp32Metrics.per_class
$Class7 = if ($PerClass.PSObject.Properties.Name -contains "7") { $PerClass."7" } else { $PerClass."7" }
$Fp32Fpr = [double]$Class7.fpr
$Fp32Fnr = [double]$Class7.fnr

Write-Host ""
Write-Host "==== Stage 10 summary (target FPR_class7 <= $FprTarget) ===="
Write-Host ("  FP32 test:  fpr_class7 = {0:F4}  fnr_class7 = {1:F4}" -f $Fp32Fpr, $Fp32Fnr)
if ($Fp32Fpr -le $FprTarget) {
    Write-Host "  FP32 STATUS: PASS"
} else {
    Write-Host "  FP32 STATUS: BELOW target"
}
