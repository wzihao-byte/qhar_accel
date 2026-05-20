param(
    [string]$Iverilog = "iverilog",
    [string]$Vvp = "vvp"
)

# run_cost_profile_check.ps1
# --------------------------
# Compile and run tb_cost_profile_pkg under each supported +define+ setting to
# confirm cost_profile_pkg.vh selects each profile correctly. Also checks that
# conflicting profile defines fail at compile time. Intended to be cheap enough
# to add to CI.

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

$BuildDir = Join-Path $RepoRoot "reports\rtl_compare\iverilog"
New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null
$LogDir = Join-Path $RepoRoot "reports\rtl_compare"
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

function Run-Profile {
    param(
        [string]$Define,
        [string]$Tag,
        [string]$ExpectName,
        [int]$ExpectParMac
    )

    $VvpPath = Join-Path $BuildDir ("tb_cost_profile_pkg_" + $Tag + ".vvp")
    $LogPath = Join-Path $LogDir ("tb_cost_profile_pkg_" + $Tag + ".log")

    $CompileArgs = @("-g2012", "-I", "rtl", "-o", $VvpPath)
    if ($Define -ne "") {
        $CompileArgs += "-D" + $Define
    }
    $CompileArgs += "tb\verilog\tb_cost_profile_pkg.v"

    & $Iverilog @CompileArgs 2>&1 | Tee-Object -FilePath ($LogPath + ".compile")
    if ($LASTEXITCODE -ne 0) { throw "compile failed for profile=$Tag" }

    & $Vvp $VvpPath 2>&1 | Tee-Object -FilePath $LogPath
    if ($LASTEXITCODE -ne 0) { throw "sim failed for profile=$Tag" }

    $LogText = Get-Content -Raw -Path $LogPath
    if ($LogText -match "(?m)^FAIL\b") {
        throw "Simulation reported FAIL for profile=$Tag (see $LogPath)"
    }
    if ($LogText -notmatch "PASS tb_cost_profile_pkg") {
        throw "PASS marker missing for profile=$Tag (see $LogPath)"
    }
    if ($LogText -notmatch "PROFILE_NAME=$ExpectName\b") {
        throw "Expected PROFILE_NAME=$ExpectName not found for profile=$Tag (see $LogPath)"
    }
    if ($LogText -notmatch "PAR_MAC=$ExpectParMac\b") {
        throw "Expected PAR_MAC=$ExpectParMac not found for profile=$Tag (see $LogPath)"
    }

    Write-Host ("OK profile=" + $Tag + " name=" + $ExpectName + " par_mac=" + $ExpectParMac)
}

function Run-Conflict {
    $Tag = "conflict"
    $VvpPath = Join-Path $BuildDir ("tb_cost_profile_pkg_" + $Tag + ".vvp")
    $LogPath = Join-Path $LogDir ("tb_cost_profile_pkg_" + $Tag + ".compile")
    $StdoutPath = $LogPath + ".stdout"
    $StderrPath = $LogPath + ".stderr"

    $CompileArgs = @(
        "-g2012", "-I", "rtl",
        "-DQHAR_PROFILE_PERF",
        "-DQHAR_PROFILE_COST",
        "-o", $VvpPath,
        "tb\verilog\tb_cost_profile_pkg.v"
    )

    $Process = Start-Process -FilePath $Iverilog `
        -ArgumentList $CompileArgs `
        -Wait -NoNewWindow -PassThru `
        -RedirectStandardOutput $StdoutPath `
        -RedirectStandardError $StderrPath
    $CompileExitCode = $Process.ExitCode

    $CombinedOutput = @()
    if (Test-Path -LiteralPath $StdoutPath) {
        $CombinedOutput += Get-Content -Path $StdoutPath
    }
    if (Test-Path -LiteralPath $StderrPath) {
        $CombinedOutput += Get-Content -Path $StderrPath
    }
    Set-Content -Path $LogPath -Value $CombinedOutput
    Remove-Item -LiteralPath $StdoutPath, $StderrPath -ErrorAction SilentlyContinue

    if ($CompileExitCode -eq 0) {
        throw "conflicting QHAR_PROFILE_* defines unexpectedly compiled"
    }

    $LogText = Get-Content -Raw -Path $LogPath
    if ($LogText -notmatch "QHAR_PROFILE_SELECTION_ERROR") {
        throw "conflict compile failed without expected diagnostic (see $LogPath)"
    }

    Write-Host "OK conflicting QHAR_PROFILE_* defines are rejected"
}

Run-Profile ""                       "perf"     "PERF"     4
Run-Profile "QHAR_PROFILE_PERF"      "perf_x"   "PERF"     4
Run-Profile "QHAR_PROFILE_COST"      "cost"     "COST"     2
Run-Profile "QHAR_PROFILE_COST_MIN"  "cost_min" "COST_MIN" 1
Run-Conflict

Write-Host "All COST_PROFILE checks passed."
