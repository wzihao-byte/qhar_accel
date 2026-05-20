`timescale 1ns/1ps

// hw_tcn_csi_top_mc_seq_impl
// --------------------------
// Implementation-oriented wrapper for the sequenced HWTcnCSI top. Mirrors
// the cfg-serialise + result-hash pattern used by qhar_tiny_int8_top_mc_impl
// so place_design can fit the IO budget on small parts like xc7a35tcpg236-1.
//
//   {cfg_addr[15:0], cfg_wdata[31:0]}  — shifted in MSB-first while
//                                         cfg_shift=1; cfg_commit=1 writes
//                                         the captured word to cfg_target.
//   result_hash = XOR of all seven INT8 logits with {5'b0, class_out},
//                 preventing synthesis from dead-stripping logit outputs
//                 while keeping the external port count well under the
//                 35t IO budget.

module hw_tcn_csi_top_mc_seq_impl #(
    parameter C_IN        = 90,
    parameter T_LEN       = 250,
    parameter STEM_C      = 32,
    parameter BLOCK1_C    = 32,
    parameter BLOCK2_C    = 48,
    parameter BLOCK3_C    = 64,
    parameter NUM_CLASSES = 7,
    parameter DATA_WIDTH  = 8,
    parameter ACC_WIDTH   = 32,
    parameter CFG_ADDR_WIDTH = 16
) (
    input  wire                              clk,
    input  wire                              rst,
    input  wire                              start,
    input  wire                              cfg_shift,
    input  wire                              cfg_bit,
    input  wire                              cfg_commit,
    input  wire [4:0]                        cfg_target,
    output wire                              done,
    output wire                              output_valid,
    output wire [2:0]                        class_out,
    output wire [DATA_WIDTH-1:0]             result_hash
);

    reg [47:0] cfg_shift_reg;

    wire [CFG_ADDR_WIDTH-1:0]         cfg_addr;
    wire signed [ACC_WIDTH-1:0]       cfg_wdata;
    wire signed [DATA_WIDTH-1:0]      logit0_out;
    wire signed [DATA_WIDTH-1:0]      logit1_out;
    wire signed [DATA_WIDTH-1:0]      logit2_out;
    wire signed [DATA_WIDTH-1:0]      logit3_out;
    wire signed [DATA_WIDTH-1:0]      logit4_out;
    wire signed [DATA_WIDTH-1:0]      logit5_out;
    wire signed [DATA_WIDTH-1:0]      logit6_out;

    assign cfg_addr    = cfg_shift_reg[47:32];
    assign cfg_wdata   = cfg_shift_reg[31:0];
    assign result_hash = logit0_out ^ logit1_out ^ logit2_out ^ logit3_out ^
                         logit4_out ^ logit5_out ^ logit6_out ^
                         {5'b0, class_out};

    always @(posedge clk) begin
        if (rst) begin
            cfg_shift_reg <= 48'd0;
        end else if (cfg_shift) begin
            cfg_shift_reg <= {cfg_shift_reg[46:0], cfg_bit};
        end
    end

    hw_tcn_csi_top_mc_seq #(
        .C_IN(C_IN),
        .T_LEN(T_LEN),
        .STEM_C(STEM_C),
        .BLOCK1_C(BLOCK1_C),
        .BLOCK2_C(BLOCK2_C),
        .BLOCK3_C(BLOCK3_C),
        .NUM_CLASSES(NUM_CLASSES),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH),
        .CFG_ADDR_WIDTH(CFG_ADDR_WIDTH)
    ) core (
        .clk(clk),
        .rst(rst),
        .start(start),
        .cfg_we(cfg_commit),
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
