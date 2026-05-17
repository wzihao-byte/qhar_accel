# Vivado CDC pass for qhar_accel.
#
# Strategy: prefer opening an existing synthesis checkpoint; otherwise run
# synth_design from RTL. report_cdc requires a synthesized netlist with
# clocks defined.
#
# Usage:
#   vivado -mode batch -source scripts/cdc.tcl
#   vivado -mode batch -source scripts/cdc.tcl -tclargs TOP=hw_tcn_csi_top_mc_seq_synth PART=xc7a35tcpg236-1 CLOCK_PERIOD_NS=10.0
#
# The RTL filelist mirrors scripts/run_vivado_synth.tcl; keep them in sync.

set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ".."]]
set report_dir [file join $repo_root "reports" "cdc"]
set synth_dir [file join $repo_root "reports" "synthesis"]
file mkdir $report_dir

foreach arg $argv {
    if {[regexp {^([^=]+)=(.*)$} $arg -> key value]} {
        set $key $value
    }
}
foreach key {PART TOP CLOCK_PERIOD_NS DCP} {
    if {[info exists env($key)] && $env($key) ne ""} {
        set $key $env($key)
    }
}

if {![info exists PART]}            { set PART            "xc7a35tcpg236-1" }
if {![info exists TOP]}             { set TOP             "hw_tcn_csi_top_mc_seq_synth" }
if {![info exists CLOCK_PERIOD_NS]} { set CLOCK_PERIOD_NS "10.0" }
if {![info exists DCP]} {
    set DCP [file join $synth_dir "${TOP}.dcp"]
    if {![file exists $DCP]} {
        set alt [file join $synth_dir "${TOP}_synth.dcp"]
        if {[file exists $alt]} { set DCP $alt }
    }
}

if {[file exists $DCP]} {
    puts "\[cdc\] Opening existing checkpoint $DCP"
    open_checkpoint $DCP
} else {
    puts "\[cdc\] No checkpoint found at $DCP; running synth_design from RTL"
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

if {[llength [get_clocks -quiet clk]] == 0 && [llength [get_ports -quiet clk]] > 0} {
    create_clock -name clk -period $CLOCK_PERIOD_NS [get_ports clk]
    puts "\[cdc\] Applied clk period constraint: $CLOCK_PERIOD_NS ns"
}

set cdc_rpt         [file join $report_dir "cdc.rpt"]
set cdc_summary_rpt [file join $report_dir "cdc_summary.rpt"]
report_cdc                -file $cdc_rpt
report_clock_interaction  -file $cdc_summary_rpt

puts "\[cdc\] CDC report: $cdc_rpt"
puts "\[cdc\] Clock interaction report: $cdc_summary_rpt"
puts "\[cdc\] Done"
