# Build a PYNQ-Z2 reference block design for Q-HAR-Accel.
#
# This script is intentionally self-contained so it can be called by
# scripts/build_bitstream.ps1 from a clean checkout.

set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ".."]]

set valid_arg_keys {PROJECT_DIR REPORT_DIR PART BOARD_PART DESIGN_NAME CLOCK_PERIOD_NS JOBS}
for {set idx 0} {$idx < [llength $argv]} {incr idx} {
    set arg [lindex $argv $idx]
    if {[regexp {^([^=]+)=(.*)$} $arg -> key value]} {
        if {[lsearch -exact $valid_arg_keys $key] >= 0} {
            set $key $value
        }
    } elseif {[lsearch -exact $valid_arg_keys $arg] >= 0 && ($idx + 1) < [llength $argv]} {
        incr idx
        set $arg [lindex $argv $idx]
    }
}

foreach key {PROJECT_DIR REPORT_DIR PART BOARD_PART DESIGN_NAME CLOCK_PERIOD_NS JOBS} {
    if {[info exists env($key)] && $env($key) ne ""} {
        set $key $env($key)
    }
}

if {![info exists PROJECT_DIR]} { set PROJECT_DIR [file join $repo_root "build" "example_design"] }
if {![info exists REPORT_DIR]} { set REPORT_DIR [file join $repo_root "reports" "synthesis" "example_design" "latest"] }
if {![info exists PART]} { set PART "xc7z020clg400-1" }
if {![info exists BOARD_PART]} { set BOARD_PART "tul.com.tw:pynq-z2:part0:1.0" }
if {![info exists DESIGN_NAME]} { set DESIGN_NAME "qhar_pynq_z2" }
if {![info exists CLOCK_PERIOD_NS]} { set CLOCK_PERIOD_NS "20.0" }
if {![info exists JOBS]} { set JOBS "4" }

if {[llength [get_parts -quiet $PART]] == 0} {
    error "Requested PART=$PART is not available in this Vivado installation. Install the matching Zynq-7000 device support or pass a supported part."
}

file mkdir $PROJECT_DIR
file mkdir $REPORT_DIR

proc qhar_get_intf_pin {cell candidates} {
    foreach candidate $candidates {
        set pin [get_bd_intf_pins -quiet "${cell}/${candidate}"]
        if {[llength $pin] > 0} {
            return $pin
        }
    }
    set all_pins [get_bd_intf_pins -quiet "${cell}/*"]
    error "Could not find one of $candidates on $cell. Available interface pins: $all_pins"
}

proc qhar_connect_axi {master slave clk rstn} {
    apply_bd_automation -rule xilinx.com:bd_rule:axi4 \
        -config [list Master $master Slave $slave Clk_master $clk Clk_slave $clk Clk_xbar $clk Rst_master $rstn Rst_slave $rstn Rst_xbar $rstn] \
        $slave
}

proc qhar_set_addr {addr_space seg offset range} {
    if {[llength $seg] == 0} {
        error "Address segment not found for offset $offset"
    }
    assign_bd_address -offset $offset -range $range -target_address_space $addr_space $seg
}

create_project -force $DESIGN_NAME $PROJECT_DIR -part $PART
set_property target_language Verilog [current_project]

if {$BOARD_PART ne "" && [llength [get_board_parts -quiet $BOARD_PART]] > 0} {
    set_property board_part $BOARD_PART [current_project]
    puts "Using board_part=$BOARD_PART"
} else {
    puts "WARNING: board_part=$BOARD_PART not installed; continuing with part=$PART."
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
    [file join $rtl_dir "depthwise_conv1d_engine_mc.v"] \
    [file join $rtl_dir "pointwise_conv1d_engine_mc.v"] \
    [file join $rtl_dir "hw_tcn_csi_top_mc_seq.v"] \
    [file join $rtl_dir "qhar_axi_lite_regs.v"] \
    [file join $rtl_dir "qhar_axi_stream_in.v"] \
    [file join $rtl_dir "qhar_axi_stream_weight.v"] \
    [file join $rtl_dir "qhar_axis_tid_injector.v"] \
    [file join $rtl_dir "hw_tcn_csi_top_axi.v"] \
]
read_verilog -sv {*}$rtl_files

create_bd_design $DESIGN_NAME
current_bd_design $DESIGN_NAME

create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 ps7
if {$BOARD_PART ne "" && [llength [get_board_parts -quiet $BOARD_PART]] > 0} {
    apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 \
        -config {make_external "FIXED_IO, DDR" apply_board_preset "1"} \
        [get_bd_cells ps7]
}
set_property -dict [list \
    CONFIG.PCW_USE_M_AXI_GP0 {1} \
    CONFIG.PCW_USE_S_AXI_HP0 {1} \
    CONFIG.PCW_USE_FABRIC_INTERRUPT {1} \
    CONFIG.PCW_IRQ_F2P_INTR {1} \
    CONFIG.PCW_EN_CLK0_PORT {1} \
    CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {50.0} \
] [get_bd_cells ps7]

create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 rst_ps7_0
create_bd_cell -type ip -vlnv xilinx.com:ip:xlconcat:2.1 irq_concat
set_property -dict [list CONFIG.NUM_PORTS {1}] [get_bd_cells irq_concat]

create_bd_cell -type ip -vlnv xilinx.com:ip:axi_dma:7.1 dma_input
set_property -dict [list \
    CONFIG.c_include_sg {0} \
    CONFIG.c_include_mm2s {1} \
    CONFIG.c_include_s2mm {0} \
    CONFIG.c_m_axis_mm2s_tdata_width {32} \
] [get_bd_cells dma_input]

create_bd_cell -type ip -vlnv xilinx.com:ip:axi_dma:7.1 dma_weight
set_property -dict [list \
    CONFIG.c_include_sg {0} \
    CONFIG.c_include_mm2s {1} \
    CONFIG.c_include_s2mm {0} \
    CONFIG.c_m_axis_mm2s_tdata_width {32} \
] [get_bd_cells dma_weight]

create_bd_cell -type ip -vlnv xilinx.com:ip:axi_gpio:2.0 gpio_weight_tid
set_property -dict [list CONFIG.C_GPIO_WIDTH {5} CONFIG.C_ALL_OUTPUTS {1} CONFIG.C_IS_DUAL {0}] [get_bd_cells gpio_weight_tid]

create_bd_cell -type module -reference qhar_axis_tid_injector weight_tid_injector
create_bd_cell -type module -reference hw_tcn_csi_top_axi qhar_accel_0

set fclk [get_bd_pins ps7/FCLK_CLK0]
set resetn [get_bd_pins rst_ps7_0/peripheral_aresetn]
set reset [get_bd_pins rst_ps7_0/peripheral_reset]

connect_bd_net $fclk [get_bd_pins rst_ps7_0/slowest_sync_clk]
connect_bd_net [get_bd_pins ps7/FCLK_RESET0_N] [get_bd_pins rst_ps7_0/ext_reset_in]

foreach pin [list \
    [get_bd_pins qhar_accel_0/clk] \
    [get_bd_pins weight_tid_injector/clk] \
    [get_bd_pins dma_input/s_axi_lite_aclk] \
    [get_bd_pins dma_input/m_axi_mm2s_aclk] \
    [get_bd_pins dma_weight/s_axi_lite_aclk] \
    [get_bd_pins dma_weight/m_axi_mm2s_aclk] \
    [get_bd_pins gpio_weight_tid/s_axi_aclk] \
] {
    connect_bd_net $fclk $pin
}

foreach pin [list \
    [get_bd_pins qhar_accel_0/rst] \
    [get_bd_pins weight_tid_injector/rst] \
] {
    connect_bd_net $reset $pin
}
foreach pin [list \
    [get_bd_pins dma_input/axi_resetn] \
    [get_bd_pins dma_weight/axi_resetn] \
    [get_bd_pins gpio_weight_tid/s_axi_aresetn] \
] {
    connect_bd_net $resetn $pin
}

connect_bd_net [get_bd_pins gpio_weight_tid/gpio_io_o] [get_bd_pins weight_tid_injector/tid_value]
connect_bd_net [get_bd_pins qhar_accel_0/irq] [get_bd_pins irq_concat/In0]
connect_bd_net [get_bd_pins irq_concat/dout] [get_bd_pins ps7/IRQ_F2P]

set qhar_ctrl [qhar_get_intf_pin qhar_accel_0 {S_AXI s_axi}]
set qhar_input [qhar_get_intf_pin qhar_accel_0 {S_AXIS_INPUT s_axis_input}]
set qhar_weight [qhar_get_intf_pin qhar_accel_0 {S_AXIS_WEIGHT s_axis_weight}]
set inj_s_axis [qhar_get_intf_pin weight_tid_injector {S_AXIS s_axis}]
set inj_m_axis [qhar_get_intf_pin weight_tid_injector {M_AXIS m_axis}]

connect_bd_intf_net [get_bd_intf_pins dma_input/M_AXIS_MM2S] $qhar_input
connect_bd_intf_net [get_bd_intf_pins dma_weight/M_AXIS_MM2S] $inj_s_axis
connect_bd_intf_net $inj_m_axis $qhar_weight

qhar_connect_axi [get_bd_intf_pins ps7/M_AXI_GP0] $qhar_ctrl $fclk $resetn
qhar_connect_axi [get_bd_intf_pins ps7/M_AXI_GP0] [get_bd_intf_pins dma_input/S_AXI_LITE] $fclk $resetn
qhar_connect_axi [get_bd_intf_pins ps7/M_AXI_GP0] [get_bd_intf_pins dma_weight/S_AXI_LITE] $fclk $resetn
qhar_connect_axi [get_bd_intf_pins ps7/M_AXI_GP0] [get_bd_intf_pins gpio_weight_tid/S_AXI] $fclk $resetn

qhar_connect_axi [get_bd_intf_pins dma_input/M_AXI_MM2S] [get_bd_intf_pins ps7/S_AXI_HP0] $fclk $resetn
qhar_connect_axi [get_bd_intf_pins dma_weight/M_AXI_MM2S] [get_bd_intf_pins ps7/S_AXI_HP0] $fclk $resetn

set ps_data [get_bd_addr_spaces ps7/Data]
qhar_set_addr $ps_data [get_bd_addr_segs -quiet qhar_accel_0/*/Reg] 0x40000000 64K
qhar_set_addr $ps_data [get_bd_addr_segs -quiet dma_input/S_AXI_LITE/Reg] 0x40400000 64K
qhar_set_addr $ps_data [get_bd_addr_segs -quiet dma_weight/S_AXI_LITE/Reg] 0x40410000 64K
qhar_set_addr $ps_data [get_bd_addr_segs -quiet gpio_weight_tid/S_AXI/Reg] 0x41200000 64K
assign_bd_address

validate_bd_design
save_bd_design

set bd_file [get_files "${DESIGN_NAME}.bd"]
write_bd_tcl -force [file join $REPORT_DIR "bd.tcl"]
generate_target all $bd_file
set wrapper_files [make_wrapper -files $bd_file -top]
add_files -norecurse $wrapper_files
update_compile_order -fileset sources_1
set wrapper_top "${DESIGN_NAME}_wrapper"
set_property top $wrapper_top [current_fileset]

launch_runs synth_1 -jobs $JOBS
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {
    error "synth_1 did not complete"
}

launch_runs impl_1 -to_step write_bitstream -jobs $JOBS
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
    error "impl_1 did not complete"
}

open_run impl_1
report_utilization -file [file join $REPORT_DIR "utilization.rpt"]
report_timing_summary -file [file join $REPORT_DIR "timing_summary.rpt"]
report_power -file [file join $REPORT_DIR "power.rpt"]

set bit_file [lindex [glob -nocomplain [file join $PROJECT_DIR "${DESIGN_NAME}.runs" "impl_1" "*.bit"]] 0]
if {$bit_file ne ""} {
    file copy -force $bit_file [file join $REPORT_DIR "bitstream.bit"]
}

set hwh_file [lindex [glob -nocomplain [file join $PROJECT_DIR "${DESIGN_NAME}.gen" "sources_1" "bd" $DESIGN_NAME "hw_handoff" "*.hwh"]] 0]
if {$hwh_file ne ""} {
    file copy -force $hwh_file [file join $REPORT_DIR "hardware.hwh"]
}

set wrapper_v [lindex [glob -nocomplain [file join $PROJECT_DIR "${DESIGN_NAME}.gen" "sources_1" "bd" $DESIGN_NAME "hdl" "*_wrapper.v"]] 0]
if {$wrapper_v ne ""} {
    file copy -force $wrapper_v [file join $REPORT_DIR "wrapper.v"]
}

set mem_json [open [file join $REPORT_DIR "memory_map.json"] "w"]
puts $mem_json "{"
puts $mem_json "  \"qhar_ctrl\": {\"base\": \"0x40000000\", \"range\": \"64K\"},"
puts $mem_json "  \"input_dma\": {\"base\": \"0x40400000\", \"range\": \"64K\"},"
puts $mem_json "  \"weight_dma\": {\"base\": \"0x40410000\", \"range\": \"64K\"},"
puts $mem_json "  \"weight_tid_gpio\": {\"base\": \"0x41200000\", \"range\": \"64K\"}"
puts $mem_json "}"
close $mem_json

puts "Q-HAR PYNQ-Z2 block design build complete."
puts "Artifacts written to $REPORT_DIR"
