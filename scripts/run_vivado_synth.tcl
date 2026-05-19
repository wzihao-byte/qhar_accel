# Vivado batch synthesis flow for qhar_accel.
#
# Usage:
#   vivado -mode batch -source scripts/run_vivado_synth.tcl
#   vivado -mode batch -source scripts/run_vivado_synth.tcl -tclargs TOP=qhar_tiny_int8_top_mc_synth PART=xc7a35tcpg236-1 CLOCK_PERIOD_NS=10.0 PROFILE=COST
#
# This script is intentionally board-agnostic. Override PART/TOP/CLOCK_PERIOD_NS
# with -tclargs or by setting Tcl variables before sourcing the script.

set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ".."]]
set report_dir [file join $repo_root "reports" "synthesis"]
file mkdir $report_dir

# Parse KEY=VALUE tclargs without requiring a board/project file.
foreach arg $argv {
    if {[regexp {^([^=]+)=(.*)$} $arg -> key value]} {
        set $key $value
    }
}
foreach key {PART TOP CLOCK_PERIOD_NS PROFILE} {
    if {[info exists env($key)] && $env($key) ne ""} {
        set $key $env($key)
    }
}

if {![info exists PART]} {
    set PART "xc7a35tcpg236-1"
}
if {![info exists TOP]} {
    set TOP "qhar_tiny_int8_top_mc_synth"
}
if {![info exists CLOCK_PERIOD_NS]} {
    set CLOCK_PERIOD_NS "10.0"
}
if {![info exists PROFILE]} {
    set PROFILE "PERF"
}

set verilog_defines [list]
switch -- $PROFILE {
    "PERF" {
        lappend verilog_defines "QHAR_PROFILE_PERF=1"
    }
    "COST" {
        lappend verilog_defines "QHAR_PROFILE_COST=1"
    }
    "COST_MIN" {
        lappend verilog_defines "QHAR_PROFILE_COST_MIN=1"
    }
    default {
        error "Unsupported PROFILE=$PROFILE. Expected PERF, COST, or COST_MIN."
    }
}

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
    [file join $rtl_dir "qhar_axis_tid_injector.v"] \
    [file join $rtl_dir "hw_tcn_csi_top_axi.v"] \
    [file join $rtl_dir "qhar_top.v"] \
    [file join $rtl_dir "qhar_tiny_int8_top.v"] \
    [file join $rtl_dir "qhar_tiny_int8_top_synth.v"] \
    [file join $rtl_dir "qhar_tiny_int8_top_mc.v"] \
    [file join $rtl_dir "qhar_tiny_int8_top_mc_synth.v"] \
    [file join $rtl_dir "qhar_tiny_int8_top_mc_impl.v"] \
]

puts "Reading RTL from $rtl_dir with PROFILE=$PROFILE"
if {[llength [current_fileset -quiet]] > 0} {
    set_property is_compile_unit_mode true [current_fileset]
}
set old_pwd [pwd]
cd $rtl_dir
read_verilog -sv -define $verilog_defines {*}$rtl_files
cd $old_pwd

puts "Synthesizing top $TOP for part $PART"
synth_design -top $TOP -part $PART

if {[llength [get_ports -quiet clk]] > 0} {
    create_clock -name clk -period $CLOCK_PERIOD_NS [get_ports clk]
    puts "Applied clk period constraint: $CLOCK_PERIOD_NS ns"
} else {
    puts "WARNING: no top-level clk port found; timing report will not have an explicit clock constraint."
}

report_utilization -file [file join $report_dir "utilization.rpt"]
report_utilization -hierarchical -file [file join $report_dir "utilization_hierarchical.rpt"]
report_timing_summary -file [file join $report_dir "timing_summary.rpt"]
report_power -file [file join $report_dir "power.rpt"]
set dcp_base $TOP
if {![string match "*_synth" $dcp_base]} {
    append dcp_base "_synth"
}
write_checkpoint -force [file join $report_dir "${dcp_base}.dcp"]

puts "$TOP synthesis complete for part $PART"
puts "Reports written to $report_dir"
