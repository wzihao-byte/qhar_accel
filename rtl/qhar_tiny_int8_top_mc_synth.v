`timescale 1ns/1ps

// qhar_tiny_int8_top_mc_synth
// ---------------------------
// Synthesis-only wrapper for the multi-cycle TinyCSIConvNet INT8 datapath.
// The defaults match the project TinyCSIConvNet shape:
//
//   Conv1d(90->16, k=5, pad=2) -> ReLU
//   Conv1d(16->32, k=3, pad=1) -> ReLU
//   GAP over time -> FC(32->7)
//
// The cfg_* write port keeps model memories externally loadable, while final
// logits and class output keep the inference result observable.

module qhar_tiny_int8_top_mc_synth #(
    parameter C_IN           = 90,
    parameter T_IN           = 250,
    parameter C1             = 16,
    parameter K1             = 5,
    parameter C2             = 32,
    parameter K2             = 3,
    parameter NUM_CLASSES    = 7,
    parameter DATA_WIDTH     = 8,
    parameter ACC_WIDTH      = 32,
    parameter PAR_OUT        = 1,
    parameter PAR_MAC        = 4,
    parameter CFG_ADDR_WIDTH = 16
) (
    input  wire clk,
    input  wire rst,
    input  wire start,
    input  wire cfg_we,
    input  wire [2:0] cfg_target,
    input  wire [CFG_ADDR_WIDTH-1:0] cfg_addr,
    input  wire signed [ACC_WIDTH-1:0] cfg_wdata,
    output wire done,
    output wire output_valid,
    output wire [2:0] class_out,
    output wire signed [ACC_WIDTH-1:0] logit0_out,
    output wire signed [ACC_WIDTH-1:0] logit1_out,
    output wire signed [ACC_WIDTH-1:0] logit2_out
);

    wire [31:0] total_cycle_count_unused;
    wire [31:0] conv1_cycle_count_unused;
    wire [31:0] conv2_cycle_count_unused;
    wire [31:0] gap_cycle_count_unused;
    wire [31:0] fc_cycle_count_unused;

    qhar_tiny_int8_top_mc #(
        .C_IN(C_IN),
        .T_IN(T_IN),
        .C1(C1),
        .K1(K1),
        .C2(C2),
        .K2(K2),
        .NUM_CLASSES(NUM_CLASSES),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH),
        .PAR_OUT(PAR_OUT),
        .PAR_MAC(PAR_MAC),
        .CFG_ADDR_WIDTH(CFG_ADDR_WIDTH)
    ) core (
        .clk(clk),
        .rst(rst),
        .start(start),
        .cfg_we(cfg_we),
        .cfg_target(cfg_target),
        .cfg_addr(cfg_addr),
        .cfg_wdata(cfg_wdata),
        .done(done),
        .output_valid(output_valid),
        .class_out(class_out),
        .logit0_out(logit0_out),
        .logit1_out(logit1_out),
        .logit2_out(logit2_out),
        .total_cycle_count(total_cycle_count_unused),
        .conv1_cycle_count(conv1_cycle_count_unused),
        .conv2_cycle_count(conv2_cycle_count_unused),
        .gap_cycle_count(gap_cycle_count_unused),
        .fc_cycle_count(fc_cycle_count_unused)
    );

endmodule
