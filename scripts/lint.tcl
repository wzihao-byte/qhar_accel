# Vivado RTL lint pass for qhar_accel.
#
# Strategy: prefer opening an existing synthesis checkpoint (fast, reuses
# whatever the synth flow already produced); otherwise run synth_design from
# RTL so this script can be used standalone. Then emit report_methodology to
# capture Vivado's RTL/synthesis methodology checks (the closest Vivado-side
# equivalent to lint).
#
# Usage:
#   vivado -mode batch -source scripts/lint.tcl
#   vivado -mode batch -source scripts/lint.tcl -tclargs TOP=hw_tcn_csi_top_mc_seq_synth PART=xc7a35tcpg236-1
#
# The RTL filelist mirrors scripts/run_vivado_synth.tcl; keep them in sync if
# new modules are added.

set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ".."]]
set report_dir [file join $repo_root "reports" "lint"]
set synth_dir [file join $repo_root "reports" "synthesis"]
file mkdir $report_dir

foreach arg $argv {
    if {[regexp {^([^=]+)=(.*)$} $arg -> key value]} {
        set $key $value
    }
}
foreach key {PART TOP DCP} {
    if {[info exists env($key)] && $env($key) ne ""} {
        set $key $env($key)
    }
}

if {![info exists PART]} { set PART "xc7a35tcpg236-1" }
if {![info exists TOP]}  { set TOP  "hw_tcn_csi_top_mc_seq_synth" }
if {![info exists DCP]} {
    set DCP [file join $synth_dir "${TOP}.dcp"]
    if {![file exists $DCP]} {
        set alt [file join $synth_dir "${TOP}_synth.dcp"]
        if {[file exists $alt]} { set DCP $alt }
    }
}

if {[file exists $DCP]} {
    puts "\[lint\] Opening existing checkpoint $DCP"
    open_checkpoint $DCP
} else {
    puts "\[lint\] No checkpoint found at $DCP; running synth_design from RTL"
    set rtl_dir [file join $repo_root "rtl"]
    set rtl_files [list \
        [file join $rtl_dir "bram_sp.v"] \
        [file join $rtl_dir "act_buf_pingpong.v"] \
        [file join $rtl_dir "bram_sp_pack4_i8.v"] \
        [file join $rtl_dir "conv1_weight_stream_cache.v"] \
        [file join $rtl_dir "mac_unit.v"] \
        [file join $rtl_dir "mac4_int8.v"] \
        [file join $rtl_dir "relu.v"] \
        [file join $rtl_dir "global_avg_pool.v"] \
        [file join $rtl_dir "fc_engine.v"] \
        [file join $rtl_dir "fc_engine_bram.v"] \
        [file join $rtl_dir "sat_int8.v"] \
        [file join $rtl_dir "requantize.v"] \
        [file join $rtl_dir "requantize_pipe.v"] \
        [file join $rtl_dir "residual_add_requant_int8.v"] \
        [file join $rtl_dir "relu_vec.v"] \
        [file join $rtl_dir "gap_engine_mc.v"] \
        [file join $rtl_dir "conv1d_engine_mc.v"] \
        [file join $rtl_dir "conv1d_engine_mc_pack4.v"] \
        [file join $rtl_dir "conv1d_engine_mc_pack4_lb.v"] \
        [file join $rtl_dir "depthwise_conv1d.v"] \
        [file join $rtl_dir "pointwise_conv1d.v"] \
        [file join $rtl_dir "depthwise_conv1d_engine_mc.v"] \
        [file join $rtl_dir "pointwise_conv1d_engine_mc.v"] \
        [file join $rtl_dir "hw_tcn_csi_top_mc.v"] \
        [file join $rtl_dir "hw_tcn_csi_top_mc_synth.v"] \
        [file join $rtl_dir "hw_tcn_csi_top_mc_synth_smoke.v"] \
        [file join $rtl_dir "hw_tcn_csi_top_mc_seq.v"] \
        [file join $rtl_dir "hw_tcn_csi_top_mc_seq_synth.v"] \
        [file join $rtl_dir "hw_tcn_csi_top_mc_seq_impl.v"] \
        [file join $rtl_dir "qhar_axi_lite_regs.v"] \
        [file join $rtl_dir "qhar_axi_stream_in.v"] \
        [file join $rtl_dir "qhar_axi_stream_weight.v"] \
        [file join $rtl_dir "hw_tcn_csi_top_axi.v"] \
        [file join $rtl_dir "qhar_top.v"] \
        [file join $rtl_dir "qhar_tiny_int8_top.v"] \
        [file join $rtl_dir "qhar_tiny_int8_top_synth.v"] \
        [file join $rtl_dir "qhar_tiny_int8_top_mc.v"] \
        [file join $rtl_dir "qhar_tiny_int8_top_mc_synth.v"] \
        [file join $rtl_dir "qhar_tiny_int8_top_mc_impl.v"] \
    ]
    set old_pwd [pwd]
    cd $rtl_dir
    read_verilog -sv {*}$rtl_files
    cd $old_pwd
    synth_design -top $TOP -part $PART
}

set methodology_rpt [file join $report_dir "lint_methodology.rpt"]
set drc_rpt        [file join $report_dir "lint_drc.rpt"]
report_methodology -file $methodology_rpt
report_drc         -file $drc_rpt

puts "\[lint\] Methodology report: $methodology_rpt"
puts "\[lint\] DRC report: $drc_rpt"
puts "\[lint\] Done"
