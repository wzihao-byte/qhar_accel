param(
    [string]$Iverilog = "iverilog",
    [string]$Vvp = "vvp",
    [string]$LogPath = "",
    [switch]$Full
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

if (-not (Get-Command $Iverilog -ErrorAction SilentlyContinue)) {
    throw "Icarus Verilog not found: $Iverilog"
}
if (-not (Get-Command $Vvp -ErrorAction SilentlyContinue)) {
    throw "Icarus vvp runtime not found: $Vvp"
}

$ReportDir = Join-Path $RepoRoot "reports\rtl_compare"
New-Item -ItemType Directory -Force -Path $ReportDir | Out-Null
if (-not $LogPath) {
    $Timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
    $LogPath = Join-Path $ReportDir "icarus_regression_${Timestamp}.log"
}

Write-Host "[Q-HAR-Accel] Running Icarus regression..."
Write-Host "[Q-HAR-Accel] Log: $LogPath"

function Invoke-Logged {
    param(
        [string]$Exe,
        [string[]]$ArgsList,
        [string]$StageLogPath
    )

    & $Exe @ArgsList 2>&1 | Tee-Object -FilePath $StageLogPath
    if ($LASTEXITCODE -ne 0) {
        throw "Command failed with exit code $LASTEXITCODE`: $Exe $($ArgsList -join ' ')"
    }
}

function Invoke-Sim {
    param(
        [string]$VvpExe,
        [string]$VvpPath,
        [string]$StageLogPath
    )

    Invoke-Logged $VvpExe @($VvpPath) $StageLogPath
    $Text = Get-Content -Raw -LiteralPath $StageLogPath
    if ($Text -match "(?m)^FAIL\b" -or $Text -match "\bFAIL errors=") {
        throw "Simulation reported FAIL in $StageLogPath"
    }
}

if ($Full) {
    & powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_iverilog.ps1 `
        -Iverilog $Iverilog `
        -Vvp $Vvp *>&1 | Tee-Object -FilePath $LogPath
    $ExitCode = $LASTEXITCODE
    if ($ExitCode -ne 0) {
        throw "Full Icarus regression failed with exit code $ExitCode. See $LogPath"
    }

    $LogText = Get-Content -Raw -LiteralPath $LogPath
    if ($LogText -match "(?m)^FAIL\b" -or $LogText -match "\bFAIL errors=") {
        throw "Full Icarus regression log contains FAIL. See $LogPath"
    }

    Write-Host "[OK] Compiled RTL testbenches"
    Write-Host "[OK] Loaded golden vectors"
    Write-Host "[OK] No FAIL markers found in Icarus logs"
    Write-Host "[PASS] Full Icarus regression completed"
    exit 0
}

$BuildDir = Join-Path $RepoRoot "reports\rtl_compare\iverilog"
New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null

Start-Transcript -Path $LogPath -Force | Out-Null
try {
    Write-Host "[Q-HAR-Accel] Running fast Icarus smoke suite. Use -Full for scripts\run_iverilog.ps1."

    Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_qhar_axis_tid_injector_smoke.vvp"), "rtl\qhar_axis_tid_injector.v", "tb\verilog\tb_qhar_axis_tid_injector.v") (Join-Path $ReportDir "tb_qhar_axis_tid_injector_smoke_compile.log")
    Invoke-Sim $Vvp (Join-Path $BuildDir "tb_qhar_axis_tid_injector_smoke.vvp") (Join-Path $ReportDir "tb_qhar_axis_tid_injector_smoke_sim.log")

    Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_sat_int8_smoke.vvp"), "rtl\sat_int8.v", "tb\verilog\tb_sat_int8.v") (Join-Path $ReportDir "tb_sat_int8_smoke_compile.log")
    Invoke-Sim $Vvp (Join-Path $BuildDir "tb_sat_int8_smoke.vvp") (Join-Path $ReportDir "tb_sat_int8_smoke_sim.log")

    Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_requantize_smoke.vvp"), "rtl\requantize.v", "tb\verilog\tb_requantize.v") (Join-Path $ReportDir "tb_requantize_smoke_compile.log")
    Invoke-Sim $Vvp (Join-Path $BuildDir "tb_requantize_smoke.vvp") (Join-Path $ReportDir "tb_requantize_smoke_sim.log")

    Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_residual_add_requant_int8_smoke.vvp"), "rtl\residual_add_requant_int8.v", "tb\verilog\tb_residual_add_requant_int8.v") (Join-Path $ReportDir "tb_residual_add_requant_int8_smoke_compile.log")
    Invoke-Sim $Vvp (Join-Path $BuildDir "tb_residual_add_requant_int8_smoke.vvp") (Join-Path $ReportDir "tb_residual_add_requant_int8_smoke_sim.log")

    Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_hw_tcn_csi_block1_smoke.vvp"), "rtl\bram_sp.v", "rtl\conv1d_engine_mc.v", "rtl\depthwise_conv1d_engine_mc.v", "rtl\pointwise_conv1d_engine_mc.v", "rtl\requantize.v", "rtl\residual_add_requant_int8.v", "tb\verilog\tb_hw_tcn_csi_block.v") (Join-Path $ReportDir "tb_hw_tcn_csi_block1_smoke_compile.log")
    Invoke-Sim $Vvp (Join-Path $BuildDir "tb_hw_tcn_csi_block1_smoke.vvp") (Join-Path $ReportDir "tb_hw_tcn_csi_block1_smoke_sim.log")

    Write-Host "[OK] Compiled RTL smoke testbenches"
    Write-Host "[OK] Loaded golden vectors for HWTcnCSI block smoke"
    Write-Host "[OK] No FAIL markers found in smoke logs"
    Write-Host "[PASS] Icarus smoke regression completed"
}
finally {
    Stop-Transcript | Out-Null
}
