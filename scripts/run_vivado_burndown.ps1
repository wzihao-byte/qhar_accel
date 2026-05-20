param(
    [string]$Stage = "B4-current",
    [string]$Top = "qhar_tiny_int8_top_mc_impl",
    [string[]]$Profiles = @("PERF", "COST"),
    [string[]]$Parts = @("xc7a35tcpg236-1", "xc7s25csga225-1"),
    [double]$PerfClockPeriodNs = 10.0,
    [double]$CostClockPeriodNs = 12.5,
    [switch]$RunImplementation
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

$ArchiveRoot = Join-Path $RepoRoot "reports\vivado_matrix"
New-Item -ItemType Directory -Force -Path $ArchiveRoot | Out-Null

function Get-ClockPeriodNs {
    param([string]$Profile)
    if ($Profile -eq "PERF") {
        return $PerfClockPeriodNs
    }
    return $CostClockPeriodNs
}

function Copy-IfExists {
    param(
        [string]$Source,
        [string]$Destination
    )
    if (Test-Path -LiteralPath $Source) {
        Copy-Item -LiteralPath $Source -Destination $Destination -Force
    }
}

foreach ($Profile in $Profiles) {
    foreach ($Part in $Parts) {
        $ClockPeriodNs = Get-ClockPeriodNs $Profile
        $Tag = "$Stage`_$Profile`_$Part" -replace "[^A-Za-z0-9_.-]", "_"
        $OutDir = Join-Path $ArchiveRoot $Tag
        New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

        Write-Host "[burndown] synth stage=$Stage profile=$Profile part=$Part clock=${ClockPeriodNs}ns"
        powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_vivado_synth.ps1 `
            -Part $Part `
            -Top $Top `
            -ClockPeriodNs $ClockPeriodNs `
            -Profile $Profile `
            -SkipParse

        Copy-IfExists "reports\synthesis\utilization.rpt" (Join-Path $OutDir "utilization.rpt")
        Copy-IfExists "reports\synthesis\utilization_hierarchical.rpt" (Join-Path $OutDir "utilization_hierarchical.rpt")
        Copy-IfExists "reports\synthesis\timing_summary.rpt" (Join-Path $OutDir "timing_summary.rpt")
        Copy-IfExists "reports\synthesis\vivado_synth.log" (Join-Path $OutDir "vivado_synth.log")
        Copy-IfExists "reports\synthesis\$Top`_synth.dcp" (Join-Path $OutDir "$Top`_synth.dcp")

        python -m python.append_vivado_burndown `
            --stage $Stage `
            --flow synth `
            --profile $Profile `
            --part $Part `
            --top $Top `
            --report_dir ("reports/vivado_matrix/" + $Tag)

        if ($RunImplementation) {
            $Dcp = Join-Path $OutDir "$Top`_synth.dcp"
            Write-Host "[burndown] impl stage=$Stage profile=$Profile part=$Part clock=${ClockPeriodNs}ns"
            powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_vivado_impl.ps1 `
                -Top $Top `
                -ClockPeriodNs "$ClockPeriodNs" `
                -Dcp $Dcp

            Copy-IfExists "reports\implementation\utilization_routed.rpt" (Join-Path $OutDir "utilization_routed.rpt")
            Copy-IfExists "reports\implementation\timing_summary_routed.rpt" (Join-Path $OutDir "timing_summary_routed.rpt")
            Copy-IfExists "reports\implementation\vivado_impl.log" (Join-Path $OutDir "vivado_impl.log")
            Copy-IfExists "reports\implementation\$Top`_routed.dcp" (Join-Path $OutDir "$Top`_routed.dcp")

            python -m python.append_vivado_burndown `
                --stage $Stage `
                --flow impl `
                --profile $Profile `
                --part $Part `
                --top $Top `
                --report_dir ("reports/vivado_matrix/" + $Tag)
        }
    }
}

Write-Host "[burndown] Done. See reports\util_history.csv and reports\util_history.md"
