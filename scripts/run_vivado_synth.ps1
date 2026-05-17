param(
    [string]$Part = "",
    [string]$Top = "qhar_tiny_int8_top_mc_synth",
    [double]$ClockPeriodNs = 10.0,
    [ValidateSet("PERF", "COST", "COST_MIN")]
    [string]$Profile = "PERF",
    [string]$Model = "",
    [switch]$SkipParse
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

$ReportDir = Join-Path $RepoRoot "reports\synthesis"
New-Item -ItemType Directory -Force -Path $ReportDir | Out-Null
$LogPath = Join-Path $ReportDir "vivado_synth.log"

$VivadoCmd = Get-Command vivado -ErrorAction SilentlyContinue
$VivadoExe = $null
if ($VivadoCmd) {
    $VivadoExe = $VivadoCmd.Source
} else {
    $VivadoCandidates = @(
        "D:\2025.2\Vivado\bin\vivado.bat",
        "C:\Xilinx\Vivado\2025.2\bin\vivado.bat"
    )
    foreach ($Candidate in $VivadoCandidates) {
        if (Test-Path $Candidate) {
            $VivadoExe = $Candidate
            break
        }
    }
}

function Invoke-Parser {
    param(
        [string]$Top,
        [string]$Model,
        [string]$Profile,
        [string]$Part
    )
    $ParserArgs = @("-m", "python.parse_vivado_reports", "--top", $Top)
    if ($Model -ne "") { $ParserArgs += @("--model", $Model) }
    if ($Profile -ne "") { $ParserArgs += @("--profile", $Profile) }
    if ($Part -ne "") { $ParserArgs += @("--part", $Part) }
    & python @ParserArgs
}

function Invoke-PowerParser {
    param(
        [string]$Top,
        [string]$Model,
        [string]$Profile,
        [string]$Part
    )
    $ParserArgs = @("-m", "python.parse_vivado_power", "--top", $Top)
    if ($Model -ne "") { $ParserArgs += @("--model", $Model) }
    if ($Profile -ne "") { $ParserArgs += @("--profile", $Profile) }
    if ($Part -ne "") { $ParserArgs += @("--part", $Part) }
    & python @ParserArgs
}

if (-not $VivadoExe) {
    Write-Host "[run_vivado_synth] vivado not found on PATH; skipping synthesis."
    @(
        "vivado not found on PATH."
        "Synthesis was not executed."
        "Expected reports remain reports/synthesis/utilization.rpt and reports/synthesis/timing_summary.rpt."
    ) | Set-Content -Path $LogPath -Encoding UTF8
    if (-not $SkipParse) {
        Write-Host "[run_vivado_synth] Running parser to emit a missing-report status..."
        Invoke-Parser -Top $Top -Model $Model -Profile $Profile -Part $Part
        if ($LASTEXITCODE -ne 0) {
            Write-Host "[run_vivado_synth] parse_vivado_reports failed."
            exit 1
        }
        Invoke-PowerParser -Top $Top -Model $Model -Profile $Profile -Part $Part
        if ($LASTEXITCODE -ne 0) {
            Write-Host "[run_vivado_synth] parse_vivado_power failed."
            exit 1
        }
    }
    exit 0
}

$TclPath = Join-Path $RepoRoot "scripts\run_vivado_synth.tcl"
$ExtraArgs = @()
if ($Part -ne "") {
    $ExtraArgs += "PART=$Part"
}
$ExtraArgs += "TOP=$Top"
$ExtraArgs += "CLOCK_PERIOD_NS=$ClockPeriodNs"
$ExtraArgs += "PROFILE=$Profile"

Write-Host "[run_vivado_synth] Running: vivado -mode batch -source $TclPath -tclargs $($ExtraArgs -join ' ')"
$ArgsList = @("-mode", "batch", "-source", $TclPath, "-tclargs") + $ExtraArgs
$env:TOP = $Top
$env:CLOCK_PERIOD_NS = "$ClockPeriodNs"
$env:PROFILE = $Profile
if ($Part -ne "") {
    $env:PART = $Part
}
& $VivadoExe @ArgsList *>&1 | Tee-Object -FilePath $LogPath
$VivadoErrorInLog = Select-String -Path $LogPath -Pattern "ERROR: \[" -Quiet
if (($LASTEXITCODE -ne 0) -or $VivadoErrorInLog) {
    Write-Host "[run_vivado_synth] vivado failed or emitted ERROR; not claiming success."
    if (-not $SkipParse) {
        Invoke-Parser -Top $Top -Model $Model -Profile $Profile -Part $Part
        if ($LASTEXITCODE -eq 0) {
            Invoke-PowerParser -Top $Top -Model $Model -Profile $Profile -Part $Part
        }
    }
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
    exit 1
}

if (-not $SkipParse) {
    Write-Host "[run_vivado_synth] Parsing utilization and timing reports..."
    Invoke-Parser -Top $Top -Model $Model -Profile $Profile -Part $Part
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[run_vivado_synth] parse_vivado_reports failed."
        exit 1
    }
    Write-Host "[run_vivado_synth] Parsing power report..."
    Invoke-PowerParser -Top $Top -Model $Model -Profile $Profile -Part $Part
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[run_vivado_synth] parse_vivado_power failed."
        exit 1
    }
}

Write-Host "[run_vivado_synth] Done. Reports under $ReportDir"
