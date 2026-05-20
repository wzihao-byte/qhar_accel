param(
    [switch]$FailFast,
    [switch]$StrictMissingTool,
    [string]$Top = "hw_tcn_csi_top_mc_seq_synth",
    [string]$Part = "xc7a35tcpg236-1",
    [double]$ClockPeriodNs = 10.0
)

# CI gate orchestrator. Runs in order:
#   1. scripts/run_iverilog.ps1   (RTL simulation: FAIL detection -> non-zero)
#   2. scripts/run_lint.ps1       (Verilator preferred, Vivado fallback)
#   3. scripts/run_cdc.ps1        (Vivado report_cdc)
#
# Final exit code: 0 only if every stage exited 0; otherwise the first
# non-zero exit code observed.
#
# By default this script runs all three stages even if an earlier one fails,
# so the developer sees every problem at once. Pass -FailFast to stop at the
# first failure. Pass -StrictMissingTool to make the lint/CDC gates fail
# when their tools are unavailable (default is soft-skip).

$ErrorActionPreference = "Continue"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

$Stages = @(
    @{ Name = "sim";  Script = "scripts\run_iverilog.ps1"; Args = @() }
    @{ Name = "lint"; Script = "scripts\run_lint.ps1";     Args = @("-Top", $Top, "-Part", $Part) }
    @{ Name = "cdc";  Script = "scripts\run_cdc.ps1";      Args = @("-Top", $Top, "-Part", $Part, "-ClockPeriodNs", $ClockPeriodNs) }
)

$Results = @()
$FirstFailure = 0

foreach ($Stage in $Stages) {
    $Name = $Stage.Name
    $Script = Join-Path $RepoRoot $Stage.Script
    $StageArgs = $Stage.Args
    if ($StrictMissingTool -and ($Name -in @("lint", "cdc"))) {
        $StageArgs = @($StageArgs) + @("-StrictMissingTool")
    }

    Write-Host ""
    Write-Host "==== [run_ci] stage=$Name ===="
    Write-Host "[run_ci] powershell -NoProfile -ExecutionPolicy Bypass -File $Script $($StageArgs -join ' ')"

    & powershell -NoProfile -ExecutionPolicy Bypass -File $Script @StageArgs
    $StageExit = $LASTEXITCODE

    $Results += [pscustomobject]@{
        Stage    = $Name
        ExitCode = $StageExit
        Status   = if ($StageExit -eq 0) { "PASS" } else { "FAIL" }
    }

    if ($StageExit -ne 0 -and $FirstFailure -eq 0) {
        $FirstFailure = $StageExit
    }
    if ($StageExit -ne 0 -and $FailFast) {
        Write-Host "[run_ci] -FailFast set; aborting after stage=$Name (exit=$StageExit)"
        break
    }
}

Write-Host ""
Write-Host "==== [run_ci] summary ===="
$Results | ForEach-Object {
    Write-Host ("  {0,-6} {1,-4} (exit={2})" -f $_.Stage, $_.Status, $_.ExitCode)
}

if ($FirstFailure -ne 0) {
    Write-Host "[run_ci] CI gate FAILED (first non-zero exit=$FirstFailure)"
    exit $FirstFailure
}
Write-Host "[run_ci] CI gate PASS"
exit 0
