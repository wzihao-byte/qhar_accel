set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ".."]]

foreach arg $argv {
    if {[regexp {^([^=]+)=(.*)$} $arg -> key value]} {
        set $key $value
    }
}
foreach key {DCP OUT CLOCK_PERIOD_NS} {
    if {[info exists env($key)] && $env($key) ne ""} {
        set $key $env($key)
    }
}

if {![info exists DCP]} {
    error "DCP=<checkpoint> is required."
}
if {![info exists OUT]} {
    error "OUT=<power report path> is required."
}
if {![info exists CLOCK_PERIOD_NS]} {
    set CLOCK_PERIOD_NS "10.0"
}

set dcp_path [file normalize $DCP]
if {![file exists $dcp_path]} {
    error "Checkpoint not found: $dcp_path"
}

set out_path [file normalize $OUT]
file mkdir [file dirname $out_path]

puts "Opening checkpoint $dcp_path"
open_checkpoint $dcp_path

if {[llength [get_clocks -quiet clk]] == 0 && [llength [get_ports -quiet clk]] > 0} {
    create_clock -name clk -period $CLOCK_PERIOD_NS [get_ports clk]
    puts "Applied clk period constraint: $CLOCK_PERIOD_NS ns"
}

report_power -file $out_path
puts "Power report written to $out_path"
