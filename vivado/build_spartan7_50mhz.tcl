# Convenience Vivado entry for the Spartan-7 S25 50 MHz COST run.
# Canonical Windows wrapper: scripts/run_vivado_spartan7_50mhz.ps1

set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ".."]]
set argv [list \
    "TOP=hw_tcn_csi_top_mc_seq_impl" \
    "PART=xc7s25csga225-1" \
    "CLOCK_PERIOD_NS=20.0" \
    "PROFILE=COST" \
]
source [file join $repo_root "scripts" "run_vivado_synth.tcl"]
