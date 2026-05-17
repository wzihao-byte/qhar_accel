param(
    [string]$Top = "hw_tcn_csi_top_mc_seq_synth",
    [string]$Part = "xc7a35tcpg236-1",
    [string]$Verilator = "verilator",
    [switch]$ForceVivado,
    [switch]$StrictMissingTool
)

# RTL lint gate. Prefers Verilator --lint-only; falls back to Vivado
# (scripts/lint.tcl: synth_design + report_methodology + report_drc).
#
# Exit codes:
#   0   lint clean OR soft-skipped because neither tool was available
#   non-zero   lint reported error or tool itself failed
# Pass -StrictMissingTool to convert the soft-skip into a hard failure.

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

$ReportDir = Join-Path $RepoRoot "reports\lint"
New-Item -ItemType Directory -Force -Path $ReportDir | Out-Null
$LogPath = Join-Path $ReportDir "run_lint.log"

$VerilatorCmd = $null
if (-not $ForceVivado) {
    $VerilatorCmd = Get-Command $Verilator -ErrorAction SilentlyContinue
}

$VivadoExe = $null
$VivadoCmd = Get-Command vivado -ErrorAction SilentlyContinue
if ($VivadoCmd) {
    $VivadoExe = $VivadoCmd.Source
} else {
    foreach ($Candidate in @("D:\2025.2\Vivado\bin\vivado.bat", "C:\Xilinx\Vivado\2025.2\bin\vivado.bat")) {
        if (Test-Path $Candidate) { $VivadoExe = $Candidate; break }
    }
}

$RtlDir = Join-Path $RepoRoot "rtl"
$RtlFileNames = @(
    "bram_sp.v", "act_buf_pingpong.v", "bram_sp_pack4_i8.v",
    "conv1_weight_stream_cache.v", "mac_unit.v", "mac4_int8.v",
    "relu.v", "global_avg_pool.v", "fc_engine.v", "fc_engine_bram.v",
    "sat_int8.v", "requantize.v", "requantize_pipe.v",
    "residual_add_requant_int8.v", "relu_vec.v", "gap_engine_mc.v",
    "conv1d_engine_mc.v", "conv1d_engine_mc_pack4.v", "conv1d_engine_mc_pack4_lb.v",
    "depthwise_conv1d.v", "pointwise_conv1d.v",
    "depthwise_conv1d_engine_mc.v", "pointwise_conv1d_engine_mc.v",
    "hw_tcn_csi_top_mc.v", "hw_tcn_csi_top_mc_synth.v",
    "hw_tcn_csi_top_mc_synth_smoke.v", "hw_tcn_csi_top_mc_seq.v",
    "hw_tcn_csi_top_mc_seq_synth.v", "hw_tcn_csi_top_mc_seq_impl.v",
    "qhar_axi_lite_regs.v", "qhar_axi_stream_in.v", "qhar_axi_stream_weight.v",
    "hw_tcn_csi_top_axi.v", "qhar_top.v", "qhar_tiny_int8_top.v",
    "qhar_tiny_int8_top_synth.v", "qhar_tiny_int8_top_mc.v",
    "qhar_tiny_int8_top_mc_synth.v", "qhar_tiny_int8_top_mc_impl.v"
)
$RtlFiles = $RtlFileNames | ForEach-Object { Join-Path $RtlDir $_ }

if ($VerilatorCmd) {
    Write-Host "[run_lint] Using Verilator at $($VerilatorCmd.Source) (top=$Top)"
    $VArgs = @("--lint-only", "--top-module", $Top, "-I", $RtlDir) + $RtlFiles
    & $Verilator @VArgs 2>&1 | Tee-Object -FilePath $LogPath
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[run_lint] Verilator reported errors (exit $LASTEXITCODE). See $LogPath"
        exit $LASTEXITCODE
    }
    Write-Host "[run_lint] Verilator --lint-only PASS"
    exit 0
}

if ($VivadoExe) {
    Write-Host "[run_lint] Verilator not found; falling back to Vivado lint.tcl"
    $TclPath = Join-Path $RepoRoot "scripts\lint.tcl"
    $env:TOP = $Top
    $env:PART = $Part
    $ArgsList = @("-mode", "batch", "-source", $TclPath, "-tclargs", "TOP=$Top", "PART=$Part")
    & $VivadoExe @ArgsList *>&1 | Tee-Object -FilePath $LogPath
    $VivadoErr = Select-String -Path $LogPath -Pattern "ERROR: \[" -Quiet
    if (($LASTEXITCODE -ne 0) -or $VivadoErr) {
        Write-Host "[run_lint] Vivado lint failed (exit=$LASTEXITCODE, errors_in_log=$VivadoErr)"
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        exit 1
    }
    Write-Host "[run_lint] Vivado methodology+DRC PASS; reports under $ReportDir"
    exit 0
}

$Msg = @(
    "Neither verilator nor vivado found on PATH."
    "Lint was not executed."
    "Install Verilator (preferred) or Vivado to enable this gate."
)
$Msg | Set-Content -Path $LogPath -Encoding UTF8
if ($StrictMissingTool) {
    Write-Host "[run_lint] No lint tool available and -StrictMissingTool was set; failing."
    exit 1
}
Write-Host "[run_lint] No lint tool available; soft-skipping (exit 0). See $LogPath"
exit 0
