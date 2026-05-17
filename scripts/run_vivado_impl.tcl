set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ".."]]
set synth_dir [file join $repo_root "reports" "synthesis"]
set impl_dir [file join $repo_root "reports" "implementation"]
file mkdir $impl_dir

foreach arg $argv {
    if {[regexp {^([^=]+)=(.*)$} $arg -> key value]} {
        set $key $value
    }
}
foreach key {TOP CLOCK_PERIOD_NS DCP} {
    if {[info exists env($key)] && $env($key) ne ""} {
        set $key $env($key)
    }
}

if {![info exists TOP]} {
    set TOP "qhar_tiny_int8_top_mc_synth"
}
if {![info exists CLOCK_PERIOD_NS]} {
    set CLOCK_PERIOD_NS "10.0"
}
if {![info exists DCP]} {
    set DCP [file join $synth_dir "${TOP}.dcp"]
    if {![file exists $DCP]} {
        set synth_dcp [file join $synth_dir "${TOP}_synth.dcp"]
        if {[file exists $synth_dcp]} {
            set DCP $synth_dcp
        }
    }
}

if {![file exists $DCP]} {
    error "Synthesis checkpoint not found: $DCP. Run scripts/run_vivado_synth.ps1 first."
}

puts "Opening synthesis checkpoint $DCP"
open_checkpoint $DCP

if {[llength [get_clocks -quiet clk]] == 0 && [llength [get_ports -quiet clk]] > 0} {
    create_clock -name clk -period $CLOCK_PERIOD_NS [get_ports clk]
    puts "Applied clk period constraint: $CLOCK_PERIOD_NS ns"
}

puts "Running implementation for $TOP"
opt_design
place_design
route_design

report_utilization -file [file join $impl_dir "utilization_routed.rpt"]
report_timing_summary -file [file join $impl_dir "timing_summary_routed.rpt"]
report_power -file [file join $impl_dir "power_routed.rpt"]
write_checkpoint -force [file join $impl_dir "${TOP}_routed.dcp"]

puts "$TOP implementation complete"
puts "Reports written to $impl_dir"
