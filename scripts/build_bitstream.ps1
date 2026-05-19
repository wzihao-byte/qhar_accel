param(
    [string]$Vivado = "",
    [string]$Part = "xc7z020clg400-1",
    [string]$BoardPart = "tul.com.tw:pynq-z2:part0:1.0",
    [string]$DesignName = "qhar_pynq_z2",
    [double]$ClockPeriodNs = 20.0,
    [int]$Jobs = 4,
    [string]$Stamp = "",
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

if ($Stamp -eq "") {
    $Stamp = Get-Date -Format "yyyyMMdd_HHmmss"
}

if ($Vivado -eq "") {
    $VivadoCmd = Get-Command vivado -ErrorAction SilentlyContinue
    if ($VivadoCmd) {
        $Vivado = $VivadoCmd.Source
    } else {
        $Candidates = @(
            "D:\2025.2\Vivado\bin\vivado.bat",
            "C:\Xilinx\Vivado\2025.2\bin\vivado.bat"
        )
        foreach ($Candidate in $Candidates) {
            if (Test-Path $Candidate) {
                $Vivado = $Candidate
                break
            }
        }
    }
}

$TclPath = Join-Path $RepoRoot "scripts\build_block_design.tcl"
$BuildRoot = Join-Path $RepoRoot "build\example_design\$Stamp"
$ReportDir = Join-Path $RepoRoot "reports\synthesis\example_design\$Stamp"
$LogPath = Join-Path $ReportDir "build_bitstream.log"

New-Item -ItemType Directory -Force -Path $BuildRoot | Out-Null
New-Item -ItemType Directory -Force -Path $ReportDir | Out-Null

$TclArgs = @(
    "PROJECT_DIR=$BuildRoot",
    "REPORT_DIR=$ReportDir",
    "PART=$Part",
    "BOARD_PART=$BoardPart",
    "DESIGN_NAME=$DesignName",
    "CLOCK_PERIOD_NS=$ClockPeriodNs",
    "JOBS=$Jobs"
)

$BuildMeta = [ordered]@{
    stamp = $Stamp
    design_name = $DesignName
    part = $Part
    board_part = $BoardPart
    clock_period_ns = $ClockPeriodNs
    jobs = $Jobs
    project_dir = $BuildRoot
    report_dir = $ReportDir
    tcl = $TclPath
}
$BuildMeta | ConvertTo-Json -Depth 4 | Set-Content -Path (Join-Path $ReportDir "build_meta.json") -Encoding UTF8

if ($DryRun) {
    Write-Host "[build_bitstream] Dry run."
    Write-Host "[build_bitstream] Vivado: $Vivado"
    Write-Host "[build_bitstream] Command: vivado -mode batch -source $TclPath -tclargs $($TclArgs -join ' ')"
    Write-Host "[build_bitstream] Report dir: $ReportDir"
    exit 0
}

if ($Vivado -eq "") {
    throw "Vivado was not found. Pass -Vivado or install Vivado 2025.2 on PATH."
}

$ArgsList = @("-mode", "batch", "-source", $TclPath, "-tclargs") + $TclArgs
Write-Host "[build_bitstream] Running: $Vivado $($ArgsList -join ' ')"
& $Vivado @ArgsList *>&1 | Tee-Object -FilePath $LogPath
if ($LASTEXITCODE -ne 0) {
    throw "Vivado block-design/bitstream build failed with exit code $LASTEXITCODE. See $LogPath"
}

$Required = @(
    "bd.tcl",
    "wrapper.v",
    "memory_map.json",
    "utilization.rpt",
    "timing_summary.rpt",
    "power.rpt",
    "bitstream.bit"
)
foreach ($Name in $Required) {
    $Path = Join-Path $ReportDir $Name
    if (-not (Test-Path $Path)) {
        throw "Expected output missing: $Path"
    }
}

Write-Host "[build_bitstream] Done. Artifacts under $ReportDir"
