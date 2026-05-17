param(
    [string]$Top = "hw_tcn_csi_top_mc_seq_synth",
    [string]$Part = "xc7a35tcpg236-1",
    [double]$ClockPeriodNs = 10.0,
    [switch]$StrictMissingTool
)

# CDC gate. Runs scripts/cdc.tcl in Vivado batch mode:
# opens an existing synthesis checkpoint when available, otherwise runs
# synth_design from RTL, then emits report_cdc and report_clock_interaction.
#
# Exit codes:
#   0   CDC pass OR soft-skipped because vivado is unavailable
#   non-zero   Vivado returned non-zero or its log contains "ERROR: ["
# Pass -StrictMissingTool to convert soft-skip into a hard failure.

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

$ReportDir = Join-Path $RepoRoot "reports\cdc"
New-Item -ItemType Directory -Force -Path $ReportDir | Out-Null
$LogPath = Join-Path $ReportDir "run_cdc.log"

$VivadoExe = $null
$VivadoCmd = Get-Command vivado -ErrorAction SilentlyContinue
if ($VivadoCmd) {
    $VivadoExe = $VivadoCmd.Source
} else {
    foreach ($Candidate in @("D:\2025.2\Vivado\bin\vivado.bat", "C:\Xilinx\Vivado\2025.2\bin\vivado.bat")) {
        if (Test-Path $Candidate) { $VivadoExe = $Candidate; break }
    }
}

if (-not $VivadoExe) {
    $Msg = @(
        "vivado not found on PATH."
        "CDC was not executed."
        "Install Vivado to enable this gate."
    )
    $Msg | Set-Content -Path $LogPath -Encoding UTF8
    if ($StrictMissingTool) {
        Write-Host "[run_cdc] Vivado not available and -StrictMissingTool was set; failing."
        exit 1
    }
    Write-Host "[run_cdc] Vivado not available; soft-skipping (exit 0). See $LogPath"
    exit 0
}

$TclPath = Join-Path $RepoRoot "scripts\cdc.tcl"
$env:TOP = $Top
$env:PART = $Part
$env:CLOCK_PERIOD_NS = "$ClockPeriodNs"

$ArgsList = @(
    "-mode", "batch",
    "-source", $TclPath,
    "-tclargs", "TOP=$Top", "PART=$Part", "CLOCK_PERIOD_NS=$ClockPeriodNs"
)
Write-Host "[run_cdc] Running: $VivadoExe $($ArgsList -join ' ')"
& $VivadoExe @ArgsList *>&1 | Tee-Object -FilePath $LogPath
$VivadoErr = Select-String -Path $LogPath -Pattern "ERROR: \[" -Quiet
if (($LASTEXITCODE -ne 0) -or $VivadoErr) {
    Write-Host "[run_cdc] Vivado CDC failed (exit=$LASTEXITCODE, errors_in_log=$VivadoErr)"
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    exit 1
}

$CdcRpt = Join-Path $ReportDir "cdc.rpt"
if (-not (Test-Path $CdcRpt)) {
    Write-Host "[run_cdc] cdc.rpt was not produced; failing."
    exit 1
}

Write-Host "[run_cdc] Vivado CDC PASS; reports under $ReportDir"
exit 0
