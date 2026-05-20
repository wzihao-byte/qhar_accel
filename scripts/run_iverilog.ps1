param(
    [string]$Iverilog = "iverilog",
    [string]$Vvp = "vvp"
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

$BuildDir = Join-Path $RepoRoot "reports\rtl_compare\iverilog"
New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null
$LogDir = Join-Path $RepoRoot "reports\rtl_compare"
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

function Invoke-Logged {
    param(
        [string]$Exe,
        [string[]]$ArgsList,
        [string]$LogPath
    )

    & $Exe @ArgsList 2>&1 | Tee-Object -FilePath $LogPath
    if ($LASTEXITCODE -ne 0) {
        throw "Command failed with exit code $LASTEXITCODE`: $Exe $($ArgsList -join ' ')"
    }
}

function Invoke-Sim {
    param(
        [string]$Vvp,
        [string]$VvpPath,
        [string]$LogPath
    )

    Invoke-Logged $Vvp @($VvpPath) $LogPath
    $LogText = Get-Content -Raw -Path $LogPath
    if ($LogText -match "(?m)^FAIL\b" -or $LogText -match "\bFAIL errors=") {
        throw "Simulation reported FAIL in $LogPath"
    }
}

Invoke-Logged "python" @("-m", "python.export_test_vectors", "--tiny_rtl_demo", "--out_dir", "tb/vectors") (Join-Path $LogDir "export_tiny_vectors.log")
Invoke-Logged "python" @("-m", "python.export_test_vectors", "--tiny_int8_top", "--out_dir", "tb/vectors/tiny_int8_top") (Join-Path $LogDir "export_tiny_int8_top_vectors.log")
Invoke-Logged "powershell" @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "scripts\run_baseline_golden_check.ps1") (Join-Path $LogDir "baseline_golden_check.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_mac_unit.vvp"), "rtl\mac_unit.v", "tb\verilog\tb_mac_unit.v") (Join-Path $LogDir "tb_mac_unit_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_mac_unit.vvp") (Join-Path $LogDir "tb_mac_unit_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_mac4_int8.vvp"), "rtl\mac4_int8.v", "tb\verilog\tb_mac4_int8.v") (Join-Path $LogDir "tb_mac4_int8_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_mac4_int8.vvp") (Join-Path $LogDir "tb_mac4_int8_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_bram_sp_pack4_i8.vvp"), "rtl\bram_sp_pack4_i8.v", "tb\verilog\tb_bram_sp_pack4_i8.v") (Join-Path $LogDir "tb_bram_sp_pack4_i8_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_bram_sp_pack4_i8.vvp") (Join-Path $LogDir "tb_bram_sp_pack4_i8_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_qhar_axis_tid_injector.vvp"), "rtl\qhar_axis_tid_injector.v", "tb\verilog\tb_qhar_axis_tid_injector.v") (Join-Path $LogDir "tb_qhar_axis_tid_injector_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_qhar_axis_tid_injector.vvp") (Join-Path $LogDir "tb_qhar_axis_tid_injector_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_sat_int8.vvp"), "rtl\sat_int8.v", "tb\verilog\tb_sat_int8.v") (Join-Path $LogDir "tb_sat_int8_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_sat_int8.vvp") (Join-Path $LogDir "tb_sat_int8_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_requantize.vvp"), "rtl\requantize.v", "tb\verilog\tb_requantize.v") (Join-Path $LogDir "tb_requantize_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_requantize.vvp") (Join-Path $LogDir "tb_requantize_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_requantize_pipe.vvp"), "rtl\requantize_pipe.v", "tb\verilog\tb_requantize_pipe.v") (Join-Path $LogDir "tb_requantize_pipe_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_requantize_pipe.vvp") (Join-Path $LogDir "tb_requantize_pipe_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_residual_add_requant_int8.vvp"), "rtl\residual_add_requant_int8.v", "tb\verilog\tb_residual_add_requant_int8.v") (Join-Path $LogDir "tb_residual_add_requant_int8_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_residual_add_requant_int8.vvp") (Join-Path $LogDir "tb_residual_add_requant_int8_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_fc_engine.vvp"), "rtl\fc_engine.v", "tb\verilog\tb_fc_engine.v") (Join-Path $LogDir "tb_fc_engine_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_fc_engine.vvp") (Join-Path $LogDir "tb_fc_engine_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_conv1d_engine.vvp"), "rtl\qhar_top.v", "tb\verilog\tb_conv1d_engine.v") (Join-Path $LogDir "tb_conv1d_engine_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_conv1d_engine.vvp") (Join-Path $LogDir "tb_conv1d_engine_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_conv1d_engine_mc.vvp"), "rtl\bram_sp.v", "rtl\conv1d_engine_mc.v", "tb\verilog\tb_conv1d_engine_mc.v") (Join-Path $LogDir "tb_conv1d_engine_mc_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_conv1d_engine_mc.vvp") (Join-Path $LogDir "tb_conv1d_engine_mc_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_depthwise_conv1d_engine_mc.vvp"), "rtl\bram_sp.v", "rtl\depthwise_conv1d_engine_mc.v", "tb\verilog\tb_depthwise_conv1d_engine_mc.v") (Join-Path $LogDir "tb_depthwise_conv1d_engine_mc_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_depthwise_conv1d_engine_mc.vvp") (Join-Path $LogDir "tb_depthwise_conv1d_engine_mc_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_pointwise_conv1d_engine_mc.vvp"), "rtl\bram_sp.v", "rtl\conv1d_engine_mc.v", "rtl\pointwise_conv1d_engine_mc.v", "tb\verilog\tb_pointwise_conv1d_engine_mc.v") (Join-Path $LogDir "tb_pointwise_conv1d_engine_mc_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_pointwise_conv1d_engine_mc.vvp") (Join-Path $LogDir "tb_pointwise_conv1d_engine_mc_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_hw_tcn_csi_block1.vvp"), "rtl\bram_sp.v", "rtl\conv1d_engine_mc.v", "rtl\depthwise_conv1d_engine_mc.v", "rtl\pointwise_conv1d_engine_mc.v", "rtl\requantize.v", "rtl\residual_add_requant_int8.v", "tb\verilog\tb_hw_tcn_csi_block.v") (Join-Path $LogDir "tb_hw_tcn_csi_block1_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_hw_tcn_csi_block1.vvp") (Join-Path $LogDir "tb_hw_tcn_csi_block1_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-DQHAR_TB_BLOCK2", "-o", (Join-Path $BuildDir "tb_hw_tcn_csi_block2.vvp"), "rtl\bram_sp.v", "rtl\conv1d_engine_mc.v", "rtl\depthwise_conv1d_engine_mc.v", "rtl\pointwise_conv1d_engine_mc.v", "rtl\requantize.v", "rtl\residual_add_requant_int8.v", "tb\verilog\tb_hw_tcn_csi_block.v") (Join-Path $LogDir "tb_hw_tcn_csi_block2_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_hw_tcn_csi_block2.vvp") (Join-Path $LogDir "tb_hw_tcn_csi_block2_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-DQHAR_TB_BLOCK3", "-o", (Join-Path $BuildDir "tb_hw_tcn_csi_block3.vvp"), "rtl\bram_sp.v", "rtl\conv1d_engine_mc.v", "rtl\depthwise_conv1d_engine_mc.v", "rtl\pointwise_conv1d_engine_mc.v", "rtl\requantize.v", "rtl\residual_add_requant_int8.v", "tb\verilog\tb_hw_tcn_csi_block.v") (Join-Path $LogDir "tb_hw_tcn_csi_block3_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_hw_tcn_csi_block3.vvp") (Join-Path $LogDir "tb_hw_tcn_csi_block3_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_hw_tcn_csi_top_mc.vvp"), "rtl\hw_tcn_csi_top_mc.v", "tb\verilog\tb_hw_tcn_csi_top_mc.v") (Join-Path $LogDir "tb_hw_tcn_csi_top_mc_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_hw_tcn_csi_top_mc.vvp") (Join-Path $LogDir "tb_hw_tcn_csi_top_mc_sim.log")

Invoke-Logged $Iverilog @(
    "-g2012", "-I", "rtl",
    "-o", (Join-Path $BuildDir "tb_hw_tcn_csi_top_mc_seq.vvp"),
    "rtl\bram_sp.v",
    "rtl\conv1d_engine_mc.v",
    "rtl\depthwise_conv1d_engine_mc.v",
    "rtl\pointwise_conv1d_engine_mc.v",
    "rtl\requantize.v",
    "rtl\residual_add_requant_int8.v",
    "rtl\gap_engine_mc.v",
    "rtl\fc_engine_bram.v",
    "rtl\hw_tcn_csi_top_mc_seq.v",
    "tb\verilog\tb_hw_tcn_csi_top_mc_seq.v"
) (Join-Path $LogDir "tb_hw_tcn_csi_top_mc_seq_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_hw_tcn_csi_top_mc_seq.vvp") (Join-Path $LogDir "tb_hw_tcn_csi_top_mc_seq_sim.log")

Invoke-Logged $Iverilog @(
    "-g2012", "-I", "rtl",
    "-o", (Join-Path $BuildDir "tb_hw_tcn_csi_top_axi.vvp"),
    "rtl\bram_sp.v",
    "rtl\conv1d_engine_mc.v",
    "rtl\depthwise_conv1d_engine_mc.v",
    "rtl\pointwise_conv1d_engine_mc.v",
    "rtl\requantize.v",
    "rtl\residual_add_requant_int8.v",
    "rtl\gap_engine_mc.v",
    "rtl\fc_engine_bram.v",
    "rtl\hw_tcn_csi_top_mc_seq.v",
    "rtl\qhar_axi_lite_regs.v",
    "rtl\qhar_axi_stream_in.v",
    "rtl\qhar_axi_stream_weight.v",
    "rtl\hw_tcn_csi_top_axi.v",
    "tb\verilog\tb_axi_lite_bfm.v",
    "tb\verilog\tb_axi_stream_bfm.v",
    "tb\verilog\tb_hw_tcn_csi_top_axi.v"
) (Join-Path $LogDir "tb_hw_tcn_csi_top_axi_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_hw_tcn_csi_top_axi.vvp") (Join-Path $LogDir "tb_hw_tcn_csi_top_axi_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_conv1d_engine_mc_pack4.vvp"), "rtl\bram_sp.v", "rtl\mac4_int8.v", "rtl\conv1d_engine_mc_pack4.v", "tb\verilog\tb_conv1d_engine_mc_pack4.v") (Join-Path $LogDir "tb_conv1d_engine_mc_pack4_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_conv1d_engine_mc_pack4.vvp") (Join-Path $LogDir "tb_conv1d_engine_mc_pack4_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_conv1d_engine_mc_pack4_lb.vvp"), "rtl\bram_sp.v", "rtl\bram_sp_pack4_i8.v", "rtl\mac4_int8.v", "rtl\conv1d_engine_mc_pack4_lb.v", "tb\verilog\tb_conv1d_engine_mc_pack4_lb.v") (Join-Path $LogDir "tb_conv1d_engine_mc_pack4_lb_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_conv1d_engine_mc_pack4_lb.vvp") (Join-Path $LogDir "tb_conv1d_engine_mc_pack4_lb_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-DQHAR_TB_CONV1_PACK_LANES=2", "-o", (Join-Path $BuildDir "tb_conv1d_engine_mc_pack4_lb_lanes2.vvp"), "rtl\bram_sp.v", "rtl\bram_sp_pack4_i8.v", "rtl\mac4_int8.v", "rtl\conv1d_engine_mc_pack4_lb.v", "tb\verilog\tb_conv1d_engine_mc_pack4_lb.v") (Join-Path $LogDir "tb_conv1d_engine_mc_pack4_lb_lanes2_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_conv1d_engine_mc_pack4_lb_lanes2.vvp") (Join-Path $LogDir "tb_conv1d_engine_mc_pack4_lb_lanes2_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_gap_engine_mc.vvp"), "rtl\bram_sp.v", "rtl\gap_engine_mc.v", "tb\verilog\tb_gap_engine_mc.v") (Join-Path $LogDir "tb_gap_engine_mc_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_gap_engine_mc.vvp") (Join-Path $LogDir "tb_gap_engine_mc_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_depthwise_conv1d.vvp"), "rtl\depthwise_conv1d.v", "tb\verilog\tb_depthwise_conv1d.v") (Join-Path $LogDir "tb_depthwise_conv1d_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_depthwise_conv1d.vvp") (Join-Path $LogDir "tb_depthwise_conv1d_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_pointwise_conv1d.vvp"), "rtl\pointwise_conv1d.v", "tb\verilog\tb_pointwise_conv1d.v") (Join-Path $LogDir "tb_pointwise_conv1d_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_pointwise_conv1d.vvp") (Join-Path $LogDir "tb_pointwise_conv1d_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_qhar_top.vvp"), "rtl\qhar_top.v", "tb\verilog\tb_qhar_top.v") (Join-Path $LogDir "tb_qhar_top_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_qhar_top.vvp") (Join-Path $LogDir "tb_qhar_top_sim.log")

Invoke-Logged $Iverilog @("-g2012", "-I", "rtl", "-o", (Join-Path $BuildDir "tb_qhar_tiny_int8_top.vvp"), "rtl\qhar_tiny_int8_top.v", "tb\verilog\tb_qhar_tiny_int8_top.v") (Join-Path $LogDir "tb_qhar_tiny_int8_top_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_qhar_tiny_int8_top.vvp") (Join-Path $LogDir "tb_qhar_tiny_int8_top_sim.log")

Invoke-Logged $Iverilog @(
    "-g2012", "-I", "rtl",
    "-o", (Join-Path $BuildDir "tb_qhar_tiny_int8_top_mc.vvp"),
    "rtl\bram_sp.v",
    "rtl\act_buf_pingpong.v",
    "rtl\bram_sp_pack4_i8.v",
    "rtl\conv1_weight_stream_cache.v",
    "rtl\mac4_int8.v",
    "rtl\conv1d_engine_mc.v",
    "rtl\conv1d_engine_mc_pack4_lb.v",
    "rtl\requantize_pipe.v",
    "rtl\relu_vec.v",
    "rtl\gap_engine_mc.v",
    "rtl\fc_engine.v",
    "rtl\fc_engine_bram.v",
    "rtl\qhar_tiny_int8_top_mc.v",
    "tb\verilog\tb_qhar_tiny_int8_top_mc.v"
) (Join-Path $LogDir "tb_qhar_tiny_int8_top_mc_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_qhar_tiny_int8_top_mc.vvp") (Join-Path $LogDir "tb_qhar_tiny_int8_top_mc_sim.log")

Invoke-Logged $Iverilog @(
    "-g2012", "-I", "rtl", "-DQHAR_PROFILE_PERF",
    "-o", (Join-Path $BuildDir "tb_qhar_tiny_int8_top_mc_golden.vvp"),
    "rtl\bram_sp.v",
    "rtl\act_buf_pingpong.v",
    "rtl\bram_sp_pack4_i8.v",
    "rtl\conv1_weight_stream_cache.v",
    "rtl\mac4_int8.v",
    "rtl\conv1d_engine_mc.v",
    "rtl\conv1d_engine_mc_pack4_lb.v",
    "rtl\requantize_pipe.v",
    "rtl\relu_vec.v",
    "rtl\gap_engine_mc.v",
    "rtl\fc_engine.v",
    "rtl\fc_engine_bram.v",
    "rtl\qhar_tiny_int8_top_mc.v",
    "tb\verilog\tb_qhar_tiny_int8_top_mc_golden.v"
) (Join-Path $LogDir "tb_qhar_tiny_int8_top_mc_golden_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_qhar_tiny_int8_top_mc_golden.vvp") (Join-Path $LogDir "tb_qhar_tiny_int8_top_mc_golden_sim.log")

Invoke-Logged $Iverilog @(
    "-g2012", "-I", "rtl", "-DQHAR_PROFILE_COST",
    "-o", (Join-Path $BuildDir "tb_qhar_tiny_int8_top_mc_cost.vvp"),
    "rtl\bram_sp.v",
    "rtl\act_buf_pingpong.v",
    "rtl\bram_sp_pack4_i8.v",
    "rtl\conv1_weight_stream_cache.v",
    "rtl\mac4_int8.v",
    "rtl\conv1d_engine_mc.v",
    "rtl\conv1d_engine_mc_pack4_lb.v",
    "rtl\requantize_pipe.v",
    "rtl\relu_vec.v",
    "rtl\gap_engine_mc.v",
    "rtl\fc_engine.v",
    "rtl\fc_engine_bram.v",
    "rtl\qhar_tiny_int8_top_mc.v",
    "tb\verilog\tb_qhar_tiny_int8_top_mc.v"
) (Join-Path $LogDir "tb_qhar_tiny_int8_top_mc_cost_compile.log")
Invoke-Sim $Vvp (Join-Path $BuildDir "tb_qhar_tiny_int8_top_mc_cost.vvp") (Join-Path $LogDir "tb_qhar_tiny_int8_top_mc_cost_sim.log")
