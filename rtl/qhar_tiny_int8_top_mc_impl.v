`timescale 1ns/1ps
`include "cost_profile_pkg.vh"

// qhar_tiny_int8_top_mc_impl
// --------------------------
// Implementation-oriented wrapper with serial cfg plus COST external input and
// Conv1 scalar weight stream/cache interfaces.
// It keeps runtime configuration loadable through a serial 48-bit shift path:
//   {cfg_addr[15:0], cfg_wdata[31:0]}
// A one-cycle cfg_commit pulse writes the shifted word to cfg_target.

module qhar_tiny_int8_top_mc_impl #(
    parameter C_IN           = 90,
    parameter T_IN           = 250,
    parameter C1             = 16,
    parameter K1             = 5,
    parameter C2             = 32,
    parameter K2             = 3,
    parameter NUM_CLASSES    = 7,
    parameter DATA_WIDTH     = 8,
    parameter ACC_WIDTH      = 32,
    parameter CONV1_ACC_WIDTH = `QHAR_DEFAULT_CONV1_ACC_WIDTH,
    parameter CONV2_ACC_WIDTH = `QHAR_DEFAULT_CONV2_ACC_WIDTH,
    parameter FC_ACC_WIDTH    = `QHAR_DEFAULT_FC_ACC_WIDTH,
    parameter GAP_ACC_WIDTH   = `QHAR_DEFAULT_GAP_ACC_WIDTH,
    parameter PAR_OUT        = 1,
    parameter PAR_MAC        = `QHAR_DEFAULT_PAR_MAC,
    parameter INPUT_ACT_LOCAL_SOURCE = `QHAR_DEFAULT_INPUT_ACT_LOCAL_SOURCE,
    parameter CONV1_WEIGHT_CACHE = `QHAR_DEFAULT_CONV1_WEIGHT_CACHE,
    parameter CONV1_WEIGHT_LOCAL_SOURCE = `QHAR_DEFAULT_CONV1_WEIGHT_LOCAL_SOURCE,
    parameter CONV2_WEIGHT_STYLE = `QHAR_DEFAULT_CONV2_WEIGHT_STYLE,
    parameter CFG_ADDR_WIDTH = 16,
    parameter REQUANT_ROUND = 0
) (
    input  wire clk,
    input  wire rst,
    input  wire start,
    input  wire cfg_shift,
    input  wire cfg_bit,
    input  wire cfg_commit,
    input  wire [2:0] cfg_target,
    output wire input_act_rd_valid,
    output wire [CFG_ADDR_WIDTH-1:0] input_act_rd_addr,
    input  wire signed [DATA_WIDTH-1:0] input_act_rd_data,
    output wire conv1_w_stream_req_valid,
    output wire [CFG_ADDR_WIDTH-1:0] conv1_w_stream_req_addr,
    input  wire conv1_w_stream_req_ready,
    input  wire signed [DATA_WIDTH-1:0] conv1_w_stream_rsp_data,
    input  wire conv1_w_stream_rsp_valid,
    output wire done,
    output wire output_valid,
    output wire [2:0] class_out,
    output wire [7:0] result_hash
);

    reg [47:0] cfg_shift_reg;

    wire [CFG_ADDR_WIDTH-1:0] cfg_addr;
    wire signed [ACC_WIDTH-1:0] cfg_wdata;
    wire signed [ACC_WIDTH-1:0] logit0_out;
    wire signed [ACC_WIDTH-1:0] logit1_out;
    wire signed [ACC_WIDTH-1:0] logit2_out;

    assign cfg_addr  = cfg_shift_reg[47:32];
    assign cfg_wdata = cfg_shift_reg[31:0];
    assign result_hash = logit0_out[7:0] ^ logit1_out[15:8] ^ logit2_out[23:16] ^
                         {5'b0, class_out};

    always @(posedge clk) begin
        if (rst) begin
            cfg_shift_reg <= 48'd0;
        end else if (cfg_shift) begin
            cfg_shift_reg <= {cfg_shift_reg[46:0], cfg_bit};
        end
    end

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
        .CONV1_ACC_WIDTH(CONV1_ACC_WIDTH),
        .CONV2_ACC_WIDTH(CONV2_ACC_WIDTH),
        .FC_ACC_WIDTH(FC_ACC_WIDTH),
        .GAP_ACC_WIDTH(GAP_ACC_WIDTH),
        .PAR_OUT(PAR_OUT),
        .PAR_MAC(PAR_MAC),
        .INPUT_ACT_LOCAL_SOURCE(INPUT_ACT_LOCAL_SOURCE),
        .CONV1_WEIGHT_CACHE(CONV1_WEIGHT_CACHE),
        .CONV1_WEIGHT_LOCAL_SOURCE(CONV1_WEIGHT_LOCAL_SOURCE),
        .CONV2_WEIGHT_STYLE(CONV2_WEIGHT_STYLE),
        .CFG_ADDR_WIDTH(CFG_ADDR_WIDTH),
        .REQUANT_ROUND(REQUANT_ROUND)
    ) core (
        .clk(clk),
        .rst(rst),
        .start(start),
        .cfg_we(cfg_commit),
        .cfg_target(cfg_target),
        .cfg_addr(cfg_addr),
        .cfg_wdata(cfg_wdata),
        .input_act_rd_valid(input_act_rd_valid),
        .input_act_rd_addr(input_act_rd_addr),
        .input_act_rd_data(input_act_rd_data),
        .conv1_w_stream_req_valid(conv1_w_stream_req_valid),
        .conv1_w_stream_req_addr(conv1_w_stream_req_addr),
        .conv1_w_stream_req_ready(conv1_w_stream_req_ready),
        .conv1_w_stream_rsp_data(conv1_w_stream_rsp_data),
        .conv1_w_stream_rsp_valid(conv1_w_stream_rsp_valid),
        .done(done),
        .output_valid(output_valid),
        .class_out(class_out),
        .logit0_out(logit0_out),
        .logit1_out(logit1_out),
        .logit2_out(logit2_out)
    );

endmodule
