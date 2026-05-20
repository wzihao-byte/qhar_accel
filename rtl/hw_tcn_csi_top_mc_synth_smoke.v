`timescale 1ns/1ps

// Small-parameter synthesis smoke test for `hw_tcn_csi_top_mc`.
// This is not the commercial HWTcnCSI shape. It exists to catch
// non-synthesizable constructs quickly while the full-size functional top is
// being replaced by a sequenced BRAM-engine controller.

module hw_tcn_csi_top_mc_synth_smoke (
    input  wire clk,
    input  wire rst,
    input  wire start,
    input  wire cfg_we,
    input  wire [4:0] cfg_target,
    input  wire [15:0] cfg_addr,
    input  wire signed [31:0] cfg_wdata,
    output wire done,
    output wire output_valid,
    output wire [2:0] class_out,
    output wire signed [7:0] logit0_out,
    output wire signed [7:0] logit1_out,
    output wire signed [7:0] logit2_out,
    output wire signed [7:0] logit3_out,
    output wire signed [7:0] logit4_out,
    output wire signed [7:0] logit5_out,
    output wire signed [7:0] logit6_out
);

    hw_tcn_csi_top_mc #(
        .C_IN(4),
        .T_LEN(8),
        .STEM_C(4),
        .BLOCK1_C(4),
        .BLOCK2_C(5),
        .BLOCK3_C(8),
        .NUM_CLASSES(7),
        .DATA_WIDTH(8),
        .ACC_WIDTH(32),
        .CFG_ADDR_WIDTH(16)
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
        .logit3_out(logit3_out),
        .logit4_out(logit4_out),
        .logit5_out(logit5_out),
        .logit6_out(logit6_out)
    );

endmodule
