`timescale 1ns/1ps

// qhar_axis_tid_injector
// ----------------------
// Pass-through AXI4-Stream helper that adds a software-selected TID field.
// The PYNQ-Z2 example design uses AXI DMA for weight packets; AXI DMA does
// not generate dynamic TID values, so software writes tid_value through an
// AXI GPIO before launching each target packet.

module qhar_axis_tid_injector #(
    parameter TDATA_WIDTH = 32,
    parameter TID_WIDTH = 5
) (
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF S_AXIS:M_AXIS, ASSOCIATED_RESET rst" *)
    input  wire                         clk,
    input  wire                         rst,

    input  wire [TID_WIDTH-1:0]         tid_value,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS TDATA" *)
    input  wire [TDATA_WIDTH-1:0]       s_axis_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS TVALID" *)
    input  wire                         s_axis_tvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS TREADY" *)
    output wire                         s_axis_tready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS TLAST" *)
    input  wire                         s_axis_tlast,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS TDATA" *)
    output wire [TDATA_WIDTH-1:0]       m_axis_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS TID" *)
    output wire [TID_WIDTH-1:0]         m_axis_tid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS TVALID" *)
    output wire                         m_axis_tvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS TREADY" *)
    input  wire                         m_axis_tready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS TLAST" *)
    output wire                         m_axis_tlast
);

    assign s_axis_tready = m_axis_tready;
    assign m_axis_tdata = s_axis_tdata;
    assign m_axis_tvalid = s_axis_tvalid;
    assign m_axis_tlast = s_axis_tlast;
    assign m_axis_tid = tid_value;

endmodule
