param(
    [string]$Config = "configs/ut_har_hw_tcn_csi.yaml",
    [string]$Checkpoint = "reports/multiseed/ut_har_hw_tcn_csi/seed_42/qat/checkpoint_best.pt",
    [string]$QuantDir = "reports/multiseed/ut_har_hw_tcn_csi/seed_42/qat_int8",
    [string]$CsiFile = "",
    [int]$NumSamples = 12,
    [int]$Stride = 50,
    [string]$RequantMode = "hardware_round",
    [string]$Output = ""
)

# Stage 13 replay demo runner. Default uses the seed-42 QAT checkpoint + INT8
# quant params (the same set Stage 11 used to regenerate tb/vectors). Pass
# -CsiFile to point at a real captured CSV once Stage 12 produces one.

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

$DemoDir = Join-Path $RepoRoot "reports\demo"
New-Item -ItemType Directory -Force -Path $DemoDir | Out-Null

if (-not $Output) {
    $ts = Get-Date -Format "yyyyMMdd_HHmmss"
    $Output = Join-Path $DemoDir "replay_${ts}.gif"
}

$argsList = @(
    "-m", "python.demo.replay_demo",
    "--config", $Config,
    "--checkpoint", $Checkpoint,
    "--quant_dir", $QuantDir,
    "--num_samples", "$NumSamples",
    "--stride", "$Stride",
    "--requant_mode", $RequantMode,
    "--output", $Output
)
if ($CsiFile) {
    $argsList += @("--csi_file", $CsiFile)
}

Write-Host "[replay_demo] python $($argsList -join ' ')"
& python @argsList
if ($LASTEXITCODE -ne 0) { throw "replay_demo failed" }
Write-Host "[replay_demo] Output: $Output"
