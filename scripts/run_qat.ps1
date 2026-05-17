param(
    [string]$Seeds = "42,52,62",
    [string]$BaseConfig = "configs/ut_har_hw_tcn_csi_qat.yaml",
    [int]$Epochs = 0,
    [switch]$Force
)

# Stage 11 QAT runner. For each seed:
#   1. Build a per-seed YAML (override seed, init_checkpoint, out_dir).
#   2. Fine-tune HWTcnCSI with symmetric INT8 fake-quant via python.qat_train.
#   3. Run python.quantize_ptq on the QAT checkpoint to derive INT8 scales.
#   4. Run python.golden_int8 to measure INT8 test-set accuracy.
#
# Pass -Epochs to override the YAML epoch count (useful for short runs).
# Pass -Force to rerun seeds whose artifacts already exist.

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

function Parse-List {
    param([string]$Value)
    return ($Value -split "[,\s]+") | Where-Object { $_ -and $_.Trim().Length -gt 0 }
}

$SeedList = Parse-List $Seeds
if ($SeedList.Count -eq 0) { throw "No seeds provided." }
foreach ($s in $SeedList) { [void][int]$s }

$ModelDir = Join-Path $RepoRoot "reports\multiseed\ut_har_hw_tcn_csi"
if (-not (Test-Path $ModelDir)) {
    throw "Expected FP32 multi-seed runs under $ModelDir. Run scripts/run_ut_har_multiseed_compare.ps1 first."
}

$Results = @()

foreach ($seedRaw in $SeedList) {
    $seed       = [int]$seedRaw
    $seedDir    = Join-Path $ModelDir "seed_$seed"
    $fp32Dir    = Join-Path $seedDir "fp32"
    $qatDir     = Join-Path $seedDir "qat"
    $qatInt8Dir = Join-Path $seedDir "qat_int8"

    $fp32Ckpt = Join-Path $fp32Dir "checkpoint_best.pt"
    if (-not (Test-Path $fp32Ckpt)) {
        throw "FP32 init checkpoint missing for seed=${seed}: $fp32Ckpt"
    }

    New-Item -ItemType Directory -Force -Path $qatDir | Out-Null
    New-Item -ItemType Directory -Force -Path $qatInt8Dir | Out-Null

    $qatCkpt        = Join-Path $qatDir "checkpoint_best.pt"
    $qatInt8Metrics = Join-Path $qatInt8Dir "int8_test_metrics.json"
    $needsTrain = -not (Test-Path $qatCkpt) -or $Force
    $needsPtq   = -not (Test-Path (Join-Path $qatInt8Dir "quant_params.json")) -or $Force
    $needsEval  = -not (Test-Path $qatInt8Metrics) -or $Force

    if ($needsTrain) {
        Write-Host ""
        Write-Host "[QAT seed=$seed] fine-tune"
        $qatArgs = @(
            "-m", "python.qat_train",
            "--config", $BaseConfig,
            "--seed", "$seed",
            "--init_checkpoint", (Resolve-Path $fp32Ckpt).Path,
            "--out_dir", $qatDir
        )
        if ($Epochs -gt 0) { $qatArgs += @("--epochs", "$Epochs") }
        & python @qatArgs
        if ($LASTEXITCODE -ne 0) { throw "QAT training failed (seed=$seed)." }
    } else {
        Write-Host "[skip] QAT training for seed=$seed (checkpoint exists; pass -Force to rerun)."
    }

    if ($needsPtq) {
        Write-Host "[QAT seed=$seed] PTQ on QAT checkpoint"
        & python -m python.quantize_ptq `
            --config "configs/ut_har_hw_tcn_csi.yaml" `
            --checkpoint $qatCkpt `
            --out_dir $qatInt8Dir `
            --num_calib_batches 8
        if ($LASTEXITCODE -ne 0) { throw "PTQ on QAT checkpoint failed (seed=$seed)." }
    } else {
        Write-Host "[skip] PTQ for seed=$seed (quant_params exists)."
    }

    if ($needsEval) {
        Write-Host "[QAT seed=$seed] INT8 golden evaluation"
        & python -m python.golden_int8 `
            --config "configs/ut_har_hw_tcn_csi.yaml" `
            --checkpoint $qatCkpt `
            --quant_dir $qatInt8Dir `
            --out_dir $qatInt8Dir `
            --max_layer_dump_samples 0
        if ($LASTEXITCODE -ne 0) { throw "INT8 golden eval failed (seed=$seed)." }
    } else {
        Write-Host "[skip] INT8 golden eval for seed=$seed (int8_test_metrics exists)."
    }

    if (Test-Path $qatInt8Metrics) {
        $m = Get-Content -Raw $qatInt8Metrics | ConvertFrom-Json
        $Results += [pscustomobject]@{
            Seed       = $seed
            Int8Acc    = [double]$m.accuracy
            Int8MacroF1= [double]$m.macro_f1
        }
    }
}

Write-Host ""
Write-Host "==== QAT INT8 summary (vs PTQ baseline mean 0.8493, target >= 0.8820) ===="
$Results | ForEach-Object {
    Write-Host ("  seed={0,-3} int8_acc={1:F4} int8_macro_f1={2:F4}" -f $_.Seed, $_.Int8Acc, $_.Int8MacroF1)
}
if ($Results.Count -gt 0) {
    $accMean = ($Results | Measure-Object -Property Int8Acc -Average).Average
    $accValues = $Results | ForEach-Object { $_.Int8Acc }
    $accStd = if ($Results.Count -gt 1) {
        $mean = $accMean
        [math]::Sqrt((($accValues | ForEach-Object { ($_ - $mean) * ($_ - $mean) }) | Measure-Object -Sum).Sum / ($Results.Count - 1))
    } else { 0.0 }
    Write-Host ""
    Write-Host ("  mean int8_acc = {0:F4} (n={1}, std={2:F4})" -f $accMean, $Results.Count, $accStd)
    if ($accMean -ge 0.8820) {
        Write-Host "  STATUS: PASS (>= 0.8820 target)"
    } else {
        Write-Host "  STATUS: BELOW target 0.8820 (consider more epochs)"
    }
}
