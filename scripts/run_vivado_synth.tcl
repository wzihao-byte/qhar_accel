# Vivado batch synthesis scaffold for qhar_accel.
#
# Usage:
#   vivado -mode batch -source scripts/run_vivado_synth.tcl
#
# This script is intentionally board-agnostic. Override PART from the Vivado
# Tcl console or edit the default below for your target device.

set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ".."]]
set report_dir [file join $repo_root "reports" "synthesis"]
file mkdir $report_dir

if {![info exists PART]} {
    set PART "xc7a35tcpg236-1"
}

set rtl_dir [file join $repo_root "rtl"]
read_verilog -sv -include_dirs $rtl_dir [list \
    [file join $rtl_dir "mac_unit.v"] \
    [file join $rtl_dir "relu.v"] \
    [file join $rtl_dir "global_avg_pool.v"] \
    [file join $rtl_dir "fc_engine.v"] \
    [file join $rtl_dir "qhar_top.v"] \
]

synth_design -top qhar_top -part $PART

report_utilization -file [file join $report_dir "utilization.rpt"]
report_timing_summary -file [file join $report_dir "timing_summary.rpt"]
write_checkpoint -force [file join $report_dir "qhar_top_synth.dcp"]

puts "qhar_top synthesis complete for part $PART"
puts "Reports written to $report_dir"
