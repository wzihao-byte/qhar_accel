param(
    [string]$Vivado = "vivado",
    [string]$Top = "qhar_tiny_int8_top_mc_synth",
    [string]$ClockPeriodNs = "10.0",
    [string]$Dcp = ""
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Tcl = Join-Path $PSScriptRoot "run_vivado_impl.tcl"
$ReportDir = Join-Path $RepoRoot "reports\implementation"
New-Item -ItemType Directory -Force -Path $ReportDir | Out-Null

if ($Vivado -eq "vivado") {
    $VivadoCmd = Get-Command vivado -ErrorAction SilentlyContinue
    if ($VivadoCmd) {
        $Vivado = $VivadoCmd.Source
    } else {
        $Fallback = "D:\2025.2\Vivado\bin\vivado.bat"
        if (Test-Path $Fallback) {
            $Vivado = $Fallback
        }
    }
}

$TclArgs = @("TOP=$Top", "CLOCK_PERIOD_NS=$ClockPeriodNs")
if ($Dcp -ne "") {
    $TclArgs += "DCP=$Dcp"
}

$ArgsList = @("-mode", "batch", "-source", $Tcl, "-tclargs") + $TclArgs
$LogPath = Join-Path $ReportDir "vivado_impl.log"

Write-Host "[run_vivado_impl] Running: $Vivado $($ArgsList -join ' ')"
$env:TOP = $Top
$env:CLOCK_PERIOD_NS = "$ClockPeriodNs"
if ($Dcp -ne "") {
    $env:DCP = $Dcp
}
& $Vivado @ArgsList 2>&1 | Tee-Object -FilePath $LogPath
if ($LASTEXITCODE -ne 0) {
    throw "Vivado implementation failed with exit code $LASTEXITCODE. See $LogPath"
}

Write-Host "[run_vivado_impl] Done. Reports under $ReportDir"
