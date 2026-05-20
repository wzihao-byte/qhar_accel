param(
    [string[]]$Config = @(
        "configs\synth\hw_tcn_csi_cost.yaml",
        "configs\synth\hw_tcn_csi_perf.yaml",
        "configs\synth\hw_tcn_csi_cost_s25.yaml",
        "configs\synth\hw_tcn_csi_perf_s25.yaml"
    ),
    [string]$OutRoot = "reports\ppa_matrix",
    [switch]$SkipImplementation
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

$OutRootPath = Join-Path $RepoRoot $OutRoot
New-Item -ItemType Directory -Force -Path $OutRootPath | Out-Null

function Read-RunConfig {
    param([string]$Path)
    $Resolved = Resolve-Path -LiteralPath $Path
    $ConfigData = @{}
    foreach ($Line in Get-Content -Path $Resolved -Encoding UTF8) {
        if ($Line -match '^\s*#' -or $Line -match '^\s*$') { continue }
        if ($Line -match '^([A-Za-z_][A-Za-z0-9_]*)\s*:\s*(.+?)\s*$') {
            $ConfigData[$Matches[1]] = $Matches[2].Trim('"').Trim("'")
        }
    }
    foreach ($Key in @("top", "part", "clock_period_ns", "profile")) {
        if (-not $ConfigData.ContainsKey($Key)) {
            throw "Missing '$Key' in $Path"
        }
    }
    return $ConfigData
}

function Get-PartAlias {
    param([string]$Part)
    if ($Part -match "xc7a35t") { return "35t" }
    if ($Part -match "xc7s25") { return "s25" }
    return ($Part -replace "[^A-Za-z0-9_.-]", "_")
}

function Copy-IfExists {
    param([string]$Source, [string]$Destination)
    if (Test-Path -LiteralPath $Source) {
        Copy-Item -LiteralPath $Source -Destination $Destination -Force
    }
}

function Remove-IfExists {
    param([string[]]$Paths)
    foreach ($Path in $Paths) {
        if (Test-Path -LiteralPath $Path) {
            Remove-Item -LiteralPath $Path -Force
        }
    }
}

function Invoke-MatrixCommand {
    param(
        [string]$Name,
        [string[]]$ArgsList,
        [string]$LogPath
    )
    Write-Host "[ppa_matrix] $Name"
    & powershell @ArgsList *>&1 | Tee-Object -FilePath $LogPath | Out-Host
    $ExitCode = $LASTEXITCODE
    return $ExitCode
}

$LiveFiles = @(
    "reports\synthesis\utilization.rpt",
    "reports\synthesis\utilization_hierarchical.rpt",
    "reports\synthesis\timing_summary.rpt",
    "reports\synthesis\power.rpt",
    "reports\implementation\utilization_routed.rpt",
    "reports\implementation\timing_summary_routed.rpt",
    "reports\implementation\power_routed.rpt"
)
$BackupDir = Join-Path $OutRootPath "_live_backup"
if (Test-Path -LiteralPath $BackupDir) {
    Remove-Item -LiteralPath $BackupDir -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
foreach ($File in $LiveFiles) {
    if (Test-Path -LiteralPath $File) {
        $BackupPath = Join-Path $BackupDir ($File -replace "[\\/]", "__")
        Copy-Item -LiteralPath $File -Destination $BackupPath -Force
    }
}

try {
    foreach ($ConfigPath in $Config) {
        $Run = Read-RunConfig -Path $ConfigPath
        $Top = [string]$Run["top"]
        $Part = [string]$Run["part"]
        $Profile = [string]$Run["profile"]
        $ClockPeriodNs = [string]$Run["clock_period_ns"]
        $Tag = "stage4_{0}_{1}" -f $Profile.ToLowerInvariant(), (Get-PartAlias -Part $Part)
        $OutDir = Join-Path $OutRootPath $Tag
        New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

        Remove-IfExists @(
            "reports\synthesis\utilization.rpt",
            "reports\synthesis\utilization_hierarchical.rpt",
            "reports\synthesis\timing_summary.rpt",
            "reports\synthesis\power.rpt",
            "reports\synthesis\vivado_synth.log",
            "reports\synthesis\$Top`_synth.dcp"
        )

        $SynthArgs = @(
            "-NoProfile", "-ExecutionPolicy", "Bypass",
            "-File", "scripts\run_vivado_synth.ps1",
            "-Top", $Top,
            "-Part", $Part,
            "-ClockPeriodNs", $ClockPeriodNs,
            "-Profile", $Profile,
            "-SkipParse"
        )
        $SynthExit = Invoke-MatrixCommand `
            -Name "synth tag=$Tag top=$Top profile=$Profile part=$Part clock=${ClockPeriodNs}ns" `
            -ArgsList $SynthArgs `
            -LogPath (Join-Path $OutDir "synth_stdout.log")

        Copy-IfExists "reports\synthesis\utilization.rpt" (Join-Path $OutDir "utilization.rpt")
        Copy-IfExists "reports\synthesis\utilization_hierarchical.rpt" (Join-Path $OutDir "utilization_hierarchical.rpt")
        Copy-IfExists "reports\synthesis\timing_summary.rpt" (Join-Path $OutDir "timing_summary.rpt")
        Copy-IfExists "reports\synthesis\power.rpt" (Join-Path $OutDir "power.rpt")
        Copy-IfExists "reports\synthesis\vivado_synth.log" (Join-Path $OutDir "vivado_synth.log")
        Copy-IfExists "reports\synthesis\$Top`_synth.dcp" (Join-Path $OutDir "$Top`_synth.dcp")

        $ImplExit = $null
        if (-not $SkipImplementation) {
            Remove-IfExists @(
                "reports\implementation\utilization_routed.rpt",
                "reports\implementation\timing_summary_routed.rpt",
                "reports\implementation\power_routed.rpt",
                "reports\implementation\vivado_impl.log",
                "reports\implementation\$Top`_routed.dcp"
            )
            $Dcp = Join-Path $OutDir "$Top`_synth.dcp"
            if (Test-Path -LiteralPath $Dcp) {
                $ImplArgs = @(
                    "-NoProfile", "-ExecutionPolicy", "Bypass",
                    "-File", "scripts\run_vivado_impl.ps1",
                    "-Top", $Top,
                    "-ClockPeriodNs", $ClockPeriodNs,
                    "-Dcp", $Dcp
                )
                $ImplExit = Invoke-MatrixCommand `
                    -Name "impl tag=$Tag top=$Top profile=$Profile part=$Part clock=${ClockPeriodNs}ns" `
                    -ArgsList $ImplArgs `
                    -LogPath (Join-Path $OutDir "impl_stdout.log")
            } else {
                Write-Warning "[ppa_matrix] Missing DCP for $Tag; skipping implementation."
                $ImplExit = -1
            }

            Copy-IfExists "reports\implementation\utilization_routed.rpt" (Join-Path $OutDir "utilization_routed.rpt")
            Copy-IfExists "reports\implementation\timing_summary_routed.rpt" (Join-Path $OutDir "timing_summary_routed.rpt")
            Copy-IfExists "reports\implementation\power_routed.rpt" (Join-Path $OutDir "power_routed.rpt")
            Copy-IfExists "reports\implementation\vivado_impl.log" (Join-Path $OutDir "vivado_impl.log")
            Copy-IfExists "reports\implementation\$Top`_routed.dcp" (Join-Path $OutDir "$Top`_routed.dcp")
        }

        [ordered]@{
            tag = $Tag
            config = $ConfigPath
            top = $Top
            profile = $Profile
            part = $Part
            clock_period_ns = [double]$ClockPeriodNs
            synth_exit_code = $SynthExit
            impl_exit_code = $ImplExit
            implementation_skipped = [bool]$SkipImplementation
            generated_at = (Get-Date).ToString("s")
        } | ConvertTo-Json | Set-Content -Path (Join-Path $OutDir "run_meta.json") -Encoding UTF8
    }
}
finally {
    foreach ($File in $LiveFiles) {
        $BackupPath = Join-Path $BackupDir ($File -replace "[\\/]", "__")
        if (Test-Path -LiteralPath $BackupPath) {
            Copy-Item -LiteralPath $BackupPath -Destination $File -Force
        }
    }
    Remove-Item -LiteralPath $BackupDir -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "[ppa_matrix] Done. Run python -m python.aggregate_ppa_matrix next."
