`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// qhar_tiny_int8_top_mc
// ---------------------
// BRAM-friendly multi-cycle Tiny INT8 inference top.
//
// All large activation, weight, and intermediate buffers are now stored in
// bram_sp instances (block RAM by default, distributed RAM for small biases
// and parameter tables). All engines use addr/data ports with 1-cycle
// synchronous read latency. Configuration writes go through the same cfg_we /
// cfg_target / cfg_addr / cfg_wdata interface as before; internally those
// writes are routed to the matching BRAM's write port.
//
// Pipeline:
//   cfg load  -> input_bram, conv1_w_bram, conv1_b_bram, conv2_w_bram,
//                conv2_b_bram, fc_w_bram, fc_b_bram, requant_params (regs)
//   conv1     -> conv1d_engine_mc reads input/conv1_w/conv1_b, writes conv1_acc_bram
//   conv1_pst -> stream conv1_acc_bram -> requantize_pipe -> ReLU -> conv1_relu_bram
//   conv2     -> conv1d_engine_mc reads conv1_relu/conv2_w/conv2_b, writes conv2_acc_bram
//   conv2_pst -> stream conv2_acc_bram -> requantize_pipe -> ReLU -> conv2_relu_bram
//   gap       -> gap_engine_mc reads conv2_relu, writes gap_avg_bram
//   gap_pst   -> stream gap_avg_bram -> sat_int8 -> gap_int8_bram
//   fc        -> fc_engine_bram reads gap_int8/fc_w/fc_b, writes fc_acc_bram
//   argmax    -> stream fc_acc_bram, find max, drive class_out and logits

module qhar_tiny_int8_top_mc #(
    parameter C_IN           = 2,
    parameter T_IN           = 16,
    parameter C1             = 4,
    parameter K1             = 3,
    parameter C2             = 5,
    parameter K2             = 3,
    parameter NUM_CLASSES    = 3,
    parameter DATA_WIDTH     = `INT8_WIDTH,
    parameter ACC_WIDTH      = `INT32_WIDTH,
    parameter PAR_OUT        = 1,
    parameter PAR_MAC        = 1,
    parameter CFG_ADDR_WIDTH = 16
) (
    input  wire                              clk,
    input  wire                              rst,
    input  wire                              start,

    input  wire                              cfg_we,
    input  wire [2:0]                        cfg_target,
    input  wire [CFG_ADDR_WIDTH-1:0]         cfg_addr,
    input  wire signed [ACC_WIDTH-1:0]       cfg_wdata,

    output reg                               done,
    output reg                               output_valid,
    output reg  [2:0]                        class_out,
    output wire signed [ACC_WIDTH-1:0]       logit0_out,
    output wire signed [ACC_WIDTH-1:0]       logit1_out,
    output wire signed [ACC_WIDTH-1:0]       logit2_out
);

    localparam PAD1 = K1 / 2;
    localparam PAD2 = K2 / 2;

    localparam UNUSED_PAR_OUT = PAR_OUT;
    localparam UNUSED_PAR_MAC = PAR_MAC;

    localparam [2:0] CFG_INPUT   = 3'd0;
    localparam [2:0] CFG_CONV1_W = 3'd1;
    localparam [2:0] CFG_CONV1_B = 3'd2;
    localparam [2:0] CFG_CONV2_W = 3'd3;
    localparam [2:0] CFG_CONV2_B = 3'd4;
    localparam [2:0] CFG_FC_W    = 3'd5;
    localparam [2:0] CFG_FC_B    = 3'd6;
    localparam [2:0] CFG_REQUANT = 3'd7;

    localparam INPUT_DEPTH      = C_IN * T_IN;
    localparam CONV1_W_DEPTH    = C1 * C_IN * K1;
    localparam CONV1_B_DEPTH    = C1;
    localparam CONV1_ACC_DEPTH  = C1 * T_IN;
    localparam CONV1_RELU_DEPTH = C1 * T_IN;
    localparam CONV2_W_DEPTH    = C2 * C1 * K2;
    localparam CONV2_B_DEPTH    = C2;
    localparam CONV2_ACC_DEPTH  = C2 * T_IN;
    localparam CONV2_RELU_DEPTH = C2 * T_IN;
    localparam GAP_AVG_DEPTH    = C2;
    localparam GAP_INT8_DEPTH   = C2;
    localparam FC_W_DEPTH       = NUM_CLASSES * C2;
    localparam FC_B_DEPTH       = NUM_CLASSES;
    localparam FC_ACC_DEPTH     = NUM_CLASSES;

    function integer clog2_min1;
        input integer value;
        begin
            clog2_min1 = (value <= 1) ? 1 : $clog2(value);
        end
    endfunction

    localparam INPUT_AW      = clog2_min1(INPUT_DEPTH);
    localparam CONV1_W_AW    = clog2_min1(CONV1_W_DEPTH);
    localparam CONV1_B_AW    = clog2_min1(CONV1_B_DEPTH);
    localparam CONV1_ACC_AW  = clog2_min1(CONV1_ACC_DEPTH);
    localparam CONV1_RELU_AW = clog2_min1(CONV1_RELU_DEPTH);
    localparam CONV2_W_AW    = clog2_min1(CONV2_W_DEPTH);
    localparam CONV2_B_AW    = clog2_min1(CONV2_B_DEPTH);
    localparam CONV2_ACC_AW  = clog2_min1(CONV2_ACC_DEPTH);
    localparam CONV2_RELU_AW = clog2_min1(CONV2_RELU_DEPTH);
    localparam GAP_AVG_AW    = clog2_min1(GAP_AVG_DEPTH);
    localparam GAP_INT8_AW   = clog2_min1(GAP_INT8_DEPTH);
    localparam FC_W_AW       = clog2_min1(FC_W_DEPTH);
    localparam FC_B_AW       = clog2_min1(FC_B_DEPTH);
    localparam FC_ACC_AW     = clog2_min1(FC_ACC_DEPTH);

    localparam S_IDLE         = 5'd0;
    localparam S_CONV1_PREP   = 5'd1;
    localparam S_CONV1_RUN    = 5'd2;
    localparam S_CONV1_POST_R = 5'd3;
    localparam S_CONV1_POST_W = 5'd4;
    localparam S_CONV1_POST_P = 5'd5;
    localparam S_CONV1_POST_O = 5'd6;
    localparam S_CONV1_POST_N = 5'd7;
    localparam S_CONV2_PREP   = 5'd8;
    localparam S_CONV2_RUN    = 5'd9;
    localparam S_CONV2_POST_R = 5'd10;
    localparam S_CONV2_POST_W = 5'd11;
    localparam S_CONV2_POST_P = 5'd12;
    localparam S_CONV2_POST_O = 5'd13;
    localparam S_CONV2_POST_N = 5'd14;
    localparam S_GAP_PREP     = 5'd15;
    localparam S_GAP_RUN      = 5'd16;
    localparam S_GAP_POST_R   = 5'd17;
    localparam S_GAP_POST_W   = 5'd18;
    localparam S_GAP_POST_X   = 5'd19;
    localparam S_FC_PREP      = 5'd20;
    localparam S_FC_RUN       = 5'd21;
    localparam S_ARG_R        = 5'd22;
    localparam S_ARG_W        = 5'd23;
    localparam S_ARG_X        = 5'd24;
    localparam S_DONE         = 5'd25;

    reg [4:0] state;

    // ========================================================================
    // Configuration / requantize parameters (small enough to live in regs)
    // ========================================================================
    reg signed [ACC_WIDTH-1:0]  conv1_requant_m;
    reg [7:0]                   conv1_requant_s;
    reg signed [ACC_WIDTH-1:0]  conv2_requant_m;
    reg [7:0]                   conv2_requant_s;
    reg signed [ACC_WIDTH-1:0]  gap_requant_m;
    reg [7:0]                   gap_requant_s;
    reg signed [ACC_WIDTH-1:0]  fc_requant_m;
    reg [7:0]                   fc_requant_s;

    // Final logits (small reg array); class_out separately
    reg signed [ACC_WIDTH-1:0] output_mem [0:NUM_CLASSES-1];

    assign logit0_out = output_mem[0];
    assign logit1_out = output_mem[1];
    assign logit2_out = output_mem[2];

    // ========================================================================
    // BRAM port wires
    // ========================================================================
    wire                       input_we;
    wire [INPUT_AW-1:0]        input_wa;
    wire signed [DATA_WIDTH-1:0] input_wd;
    wire [INPUT_AW-1:0]        input_ra;
    wire signed [DATA_WIDTH-1:0] input_rd;

    wire                       conv1_w_we;
    wire [CONV1_W_AW-1:0]      conv1_w_wa;
    wire signed [DATA_WIDTH-1:0] conv1_w_wd;
    wire [CONV1_W_AW-1:0]      conv1_w_ra;
    wire signed [DATA_WIDTH-1:0] conv1_w_rd;

    wire                       conv1_b_we;
    wire [CONV1_B_AW-1:0]      conv1_b_wa;
    wire signed [ACC_WIDTH-1:0] conv1_b_wd;
    wire [CONV1_B_AW-1:0]      conv1_b_ra;
    wire signed [ACC_WIDTH-1:0] conv1_b_rd;

    wire                       conv1_acc_we;
    wire [CONV1_ACC_AW-1:0]    conv1_acc_wa;
    wire signed [ACC_WIDTH-1:0] conv1_acc_wd;
    reg  [CONV1_ACC_AW-1:0]    conv1_acc_ra;
    wire signed [ACC_WIDTH-1:0] conv1_acc_rd;

    reg                        conv1_relu_we;
    reg  [CONV1_RELU_AW-1:0]   conv1_relu_wa;
    reg  signed [DATA_WIDTH-1:0] conv1_relu_wd;
    wire [CONV1_RELU_AW-1:0]   conv1_relu_ra;
    wire signed [DATA_WIDTH-1:0] conv1_relu_rd;

    wire                       conv2_w_we;
    wire [CONV2_W_AW-1:0]      conv2_w_wa;
    wire signed [DATA_WIDTH-1:0] conv2_w_wd;
    wire [CONV2_W_AW-1:0]      conv2_w_ra;
    wire signed [DATA_WIDTH-1:0] conv2_w_rd;

    wire                       conv2_b_we;
    wire [CONV2_B_AW-1:0]      conv2_b_wa;
    wire signed [ACC_WIDTH-1:0] conv2_b_wd;
    wire [CONV2_B_AW-1:0]      conv2_b_ra;
    wire signed [ACC_WIDTH-1:0] conv2_b_rd;

    wire                       conv2_acc_we;
    wire [CONV2_ACC_AW-1:0]    conv2_acc_wa;
    wire signed [ACC_WIDTH-1:0] conv2_acc_wd;
    reg  [CONV2_ACC_AW-1:0]    conv2_acc_ra;
    wire signed [ACC_WIDTH-1:0] conv2_acc_rd;

    reg                        conv2_relu_we;
    reg  [CONV2_RELU_AW-1:0]   conv2_relu_wa;
    reg  signed [DATA_WIDTH-1:0] conv2_relu_wd;
    wire [CONV2_RELU_AW-1:0]   conv2_relu_ra;
    wire signed [DATA_WIDTH-1:0] conv2_relu_rd;

    wire                       gap_avg_we;
    wire [GAP_AVG_AW-1:0]      gap_avg_wa;
    wire signed [ACC_WIDTH-1:0] gap_avg_wd;
    reg  [GAP_AVG_AW-1:0]      gap_avg_ra;
    wire signed [ACC_WIDTH-1:0] gap_avg_rd;

    reg                        gap_int8_we;
    reg  [GAP_INT8_AW-1:0]     gap_int8_wa;
    reg  signed [DATA_WIDTH-1:0] gap_int8_wd;
    wire [GAP_INT8_AW-1:0]     gap_int8_ra;
    wire signed [DATA_WIDTH-1:0] gap_int8_rd;

    wire                       fc_w_we;
    wire [FC_W_AW-1:0]         fc_w_wa;
    wire signed [DATA_WIDTH-1:0] fc_w_wd;
    wire [FC_W_AW-1:0]         fc_w_ra;
    wire signed [DATA_WIDTH-1:0] fc_w_rd;

    wire                       fc_b_we;
    wire [FC_B_AW-1:0]         fc_b_wa;
    wire signed [ACC_WIDTH-1:0] fc_b_wd;
    wire [FC_B_AW-1:0]         fc_b_ra;
    wire signed [ACC_WIDTH-1:0] fc_b_rd;

    wire                       fc_acc_we;
    wire [FC_ACC_AW-1:0]       fc_acc_wa;
    wire signed [ACC_WIDTH-1:0] fc_acc_wd;
    reg  [FC_ACC_AW-1:0]       fc_acc_ra;
    wire signed [ACC_WIDTH-1:0] fc_acc_rd;

    // ========================================================================
    // BRAM instances
    // ========================================================================
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(INPUT_DEPTH),      .ADDR_WIDTH(INPUT_AW),      .STYLE("block"))       u_input_bram     (.clk(clk), .wr_en(input_we),     .wr_addr(input_wa),     .wr_data(input_wd),     .rd_addr(input_ra),     .rd_data(input_rd));
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(CONV1_W_DEPTH),    .ADDR_WIDTH(CONV1_W_AW),    .STYLE("block"))       u_conv1_w_bram   (.clk(clk), .wr_en(conv1_w_we),   .wr_addr(conv1_w_wa),   .wr_data(conv1_w_wd),   .rd_addr(conv1_w_ra),   .rd_data(conv1_w_rd));
    bram_sp #(.DATA_WIDTH(ACC_WIDTH),  .DEPTH(CONV1_B_DEPTH),    .ADDR_WIDTH(CONV1_B_AW),    .STYLE("distributed")) u_conv1_b_bram   (.clk(clk), .wr_en(conv1_b_we),   .wr_addr(conv1_b_wa),   .wr_data(conv1_b_wd),   .rd_addr(conv1_b_ra),   .rd_data(conv1_b_rd));
    bram_sp #(.DATA_WIDTH(ACC_WIDTH),  .DEPTH(CONV1_ACC_DEPTH),  .ADDR_WIDTH(CONV1_ACC_AW),  .STYLE("block"))       u_conv1_acc_bram (.clk(clk), .wr_en(conv1_acc_we), .wr_addr(conv1_acc_wa), .wr_data(conv1_acc_wd), .rd_addr(conv1_acc_ra), .rd_data(conv1_acc_rd));
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(CONV1_RELU_DEPTH), .ADDR_WIDTH(CONV1_RELU_AW), .STYLE("block"))       u_conv1_relu_bram(.clk(clk), .wr_en(conv1_relu_we),.wr_addr(conv1_relu_wa),.wr_data(conv1_relu_wd),.rd_addr(conv1_relu_ra),.rd_data(conv1_relu_rd));
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(CONV2_W_DEPTH),    .ADDR_WIDTH(CONV2_W_AW),    .STYLE("block"))       u_conv2_w_bram   (.clk(clk), .wr_en(conv2_w_we),   .wr_addr(conv2_w_wa),   .wr_data(conv2_w_wd),   .rd_addr(conv2_w_ra),   .rd_data(conv2_w_rd));
    bram_sp #(.DATA_WIDTH(ACC_WIDTH),  .DEPTH(CONV2_B_DEPTH),    .ADDR_WIDTH(CONV2_B_AW),    .STYLE("distributed")) u_conv2_b_bram   (.clk(clk), .wr_en(conv2_b_we),   .wr_addr(conv2_b_wa),   .wr_data(conv2_b_wd),   .rd_addr(conv2_b_ra),   .rd_data(conv2_b_rd));
    bram_sp #(.DATA_WIDTH(ACC_WIDTH),  .DEPTH(CONV2_ACC_DEPTH),  .ADDR_WIDTH(CONV2_ACC_AW),  .STYLE("block"))       u_conv2_acc_bram (.clk(clk), .wr_en(conv2_acc_we), .wr_addr(conv2_acc_wa), .wr_data(conv2_acc_wd), .rd_addr(conv2_acc_ra), .rd_data(conv2_acc_rd));
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(CONV2_RELU_DEPTH), .ADDR_WIDTH(CONV2_RELU_AW), .STYLE("block"))       u_conv2_relu_bram(.clk(clk), .wr_en(conv2_relu_we),.wr_addr(conv2_relu_wa),.wr_data(conv2_relu_wd),.rd_addr(conv2_relu_ra),.rd_data(conv2_relu_rd));
    bram_sp #(.DATA_WIDTH(ACC_WIDTH),  .DEPTH(GAP_AVG_DEPTH),    .ADDR_WIDTH(GAP_AVG_AW),    .STYLE("distributed")) u_gap_avg_bram   (.clk(clk), .wr_en(gap_avg_we),   .wr_addr(gap_avg_wa),   .wr_data(gap_avg_wd),   .rd_addr(gap_avg_ra),   .rd_data(gap_avg_rd));
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(GAP_INT8_DEPTH),   .ADDR_WIDTH(GAP_INT8_AW),   .STYLE("distributed")) u_gap_int8_bram  (.clk(clk), .wr_en(gap_int8_we),  .wr_addr(gap_int8_wa),  .wr_data(gap_int8_wd),  .rd_addr(gap_int8_ra),  .rd_data(gap_int8_rd));
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(FC_W_DEPTH),       .ADDR_WIDTH(FC_W_AW),       .STYLE("distributed")) u_fc_w_bram      (.clk(clk), .wr_en(fc_w_we),      .wr_addr(fc_w_wa),      .wr_data(fc_w_wd),      .rd_addr(fc_w_ra),      .rd_data(fc_w_rd));
    bram_sp #(.DATA_WIDTH(ACC_WIDTH),  .DEPTH(FC_B_DEPTH),       .ADDR_WIDTH(FC_B_AW),       .STYLE("distributed")) u_fc_b_bram      (.clk(clk), .wr_en(fc_b_we),      .wr_addr(fc_b_wa),      .wr_data(fc_b_wd),      .rd_addr(fc_b_ra),      .rd_data(fc_b_rd));
    bram_sp #(.DATA_WIDTH(ACC_WIDTH),  .DEPTH(FC_ACC_DEPTH),     .ADDR_WIDTH(FC_ACC_AW),     .STYLE("distributed")) u_fc_acc_bram    (.clk(clk), .wr_en(fc_acc_we),    .wr_addr(fc_acc_wa),    .wr_data(fc_acc_wd),    .rd_addr(fc_acc_ra),    .rd_data(fc_acc_rd));

    // ========================================================================
    // cfg-write routing
    // ========================================================================
    assign input_we   = cfg_we && (cfg_target == CFG_INPUT)   && (cfg_addr < INPUT_DEPTH);
    assign input_wa   = cfg_addr[INPUT_AW-1:0];
    assign input_wd   = cfg_wdata[DATA_WIDTH-1:0];

    assign conv1_w_we = cfg_we && (cfg_target == CFG_CONV1_W) && (cfg_addr < CONV1_W_DEPTH);
    assign conv1_w_wa = cfg_addr[CONV1_W_AW-1:0];
    assign conv1_w_wd = cfg_wdata[DATA_WIDTH-1:0];

    assign conv1_b_we = cfg_we && (cfg_target == CFG_CONV1_B) && (cfg_addr < CONV1_B_DEPTH);
    assign conv1_b_wa = cfg_addr[CONV1_B_AW-1:0];
    assign conv1_b_wd = cfg_wdata;

    assign conv2_w_we = cfg_we && (cfg_target == CFG_CONV2_W) && (cfg_addr < CONV2_W_DEPTH);
    assign conv2_w_wa = cfg_addr[CONV2_W_AW-1:0];
    assign conv2_w_wd = cfg_wdata[DATA_WIDTH-1:0];

    assign conv2_b_we = cfg_we && (cfg_target == CFG_CONV2_B) && (cfg_addr < CONV2_B_DEPTH);
    assign conv2_b_wa = cfg_addr[CONV2_B_AW-1:0];
    assign conv2_b_wd = cfg_wdata;

    assign fc_w_we    = cfg_we && (cfg_target == CFG_FC_W)    && (cfg_addr < FC_W_DEPTH);
    assign fc_w_wa    = cfg_addr[FC_W_AW-1:0];
    assign fc_w_wd    = cfg_wdata[DATA_WIDTH-1:0];

    assign fc_b_we    = cfg_we && (cfg_target == CFG_FC_B)    && (cfg_addr < FC_B_DEPTH);
    assign fc_b_wa    = cfg_addr[FC_B_AW-1:0];
    assign fc_b_wd    = cfg_wdata;

    // ========================================================================
    // Engine instances
    // ========================================================================
    reg  conv1_start;
    wire conv1_busy;
    wire conv1_done;
    reg  conv2_start;
    wire conv2_busy;
    wire conv2_done;
    reg  gap_start;
    wire gap_busy;
    wire gap_done;
    reg  fc_start;
    reg  fc_started;
    wire fc_done;

    conv1d_engine_mc #(
        .C_IN(C_IN),
        .C_OUT(C1),
        .T_LEN(T_IN),
        .K(K1),
        .PAD(PAD1),
        .STRIDE(1),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH)
    ) u_conv1_engine (
        .clk(clk),
        .rst(rst),
        .start(conv1_start),
        .busy(conv1_busy),
        .done(conv1_done),
        .act_rd_addr(input_ra),
        .act_rd_data(input_rd),
        .weight_rd_addr(conv1_w_ra),
        .weight_rd_data(conv1_w_rd),
        .bias_rd_addr(conv1_b_ra),
        .bias_rd_data(conv1_b_rd),
        .out_wr_en(conv1_acc_we),
        .out_wr_addr(conv1_acc_wa),
        .out_wr_data(conv1_acc_wd)
    );

    conv1d_engine_mc #(
        .C_IN(C1),
        .C_OUT(C2),
        .T_LEN(T_IN),
        .K(K2),
        .PAD(PAD2),
        .STRIDE(1),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH)
    ) u_conv2_engine (
        .clk(clk),
        .rst(rst),
        .start(conv2_start),
        .busy(conv2_busy),
        .done(conv2_done),
        .act_rd_addr(conv1_relu_ra),
        .act_rd_data(conv1_relu_rd),
        .weight_rd_addr(conv2_w_ra),
        .weight_rd_data(conv2_w_rd),
        .bias_rd_addr(conv2_b_ra),
        .bias_rd_data(conv2_b_rd),
        .out_wr_en(conv2_acc_we),
        .out_wr_addr(conv2_acc_wa),
        .out_wr_data(conv2_acc_wd)
    );

    gap_engine_mc #(
        .C_IN(C2),
        .T_LEN(T_IN),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH)
    ) u_gap_engine (
        .clk(clk),
        .rst(rst),
        .start(gap_start),
        .busy(gap_busy),
        .done(gap_done),
        .act_rd_addr(conv2_relu_ra),
        .act_rd_data(conv2_relu_rd),
        .out_wr_en(gap_avg_we),
        .out_wr_addr(gap_avg_wa),
        .out_wr_data(gap_avg_wd)
    );

    fc_engine_bram #(
        .IN_FEATURES(C2),
        .OUT_FEATURES(NUM_CLASSES),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH)
    ) u_fc_engine (
        .clk(clk),
        .rst(rst),
        .start(fc_start),
        .done(fc_done),
        .input_rd_addr(gap_int8_ra),
        .input_rd_data(gap_int8_rd),
        .weight_rd_addr(fc_w_ra),
        .weight_rd_data(fc_w_rd),
        .bias_rd_addr(fc_b_ra),
        .bias_rd_data(fc_b_rd),
        .out_wr_en(fc_acc_we),
        .out_wr_addr(fc_acc_wa),
        .out_wr_data(fc_acc_wd)
    );

    // ========================================================================
    // Post-conv requantize+ReLU streaming pipeline
    // ========================================================================
    reg                              req_in_valid;
    wire                             req_in_ready;
    reg signed [ACC_WIDTH-1:0]       req_acc_in;
    reg signed [ACC_WIDTH-1:0]       req_multiplier;
    reg [7:0]                        req_shift;
    wire                             req_out_valid;
    wire signed [DATA_WIDTH-1:0]     req_y_out;

    requantize_pipe #(
        .ACC_WIDTH(ACC_WIDTH),
        .DATA_WIDTH(DATA_WIDTH)
    ) u_requant_pipe (
        .clk(clk),
        .rst(rst),
        .in_valid(req_in_valid),
        .in_ready(req_in_ready),
        .acc_in(req_acc_in),
        .multiplier(req_multiplier),
        .shift(req_shift),
        .out_valid(req_out_valid),
        .out_ready(1'b1),
        .y_out(req_y_out)
    );

    // ========================================================================
    // Sat / ReLU helpers
    // ========================================================================
    function automatic signed [DATA_WIDTH-1:0] sat_int32_to_int8;
        input signed [ACC_WIDTH-1:0] x;
        begin
            if (x > 127) begin
                sat_int32_to_int8 = `INT8_SAT_MAX;
            end else if (x < -128) begin
                sat_int32_to_int8 = `INT8_SAT_MIN;
            end else begin
                sat_int32_to_int8 = x[DATA_WIDTH-1:0];
            end
        end
    endfunction

    function automatic signed [DATA_WIDTH-1:0] relu_int8;
        input signed [DATA_WIDTH-1:0] x;
        begin
            relu_int8 = (x[DATA_WIDTH-1]) ? {DATA_WIDTH{1'b0}} : x;
        end
    endfunction

    // ========================================================================
    // Top FSM state regs
    // ========================================================================
    reg [31:0] post_idx;
    reg [31:0] arg_idx;
    reg signed [ACC_WIDTH-1:0] best_val;
    reg [31:0] best_idx;

    integer clear_idx;

    always @(posedge clk) begin
        if (rst) begin
            state           <= S_IDLE;
            done            <= 1'b0;
            output_valid    <= 1'b0;
            class_out       <= 3'd0;
            conv1_start     <= 1'b0;
            conv2_start     <= 1'b0;
            gap_start       <= 1'b0;
            fc_start        <= 1'b0;
            fc_started      <= 1'b0;
            conv1_acc_ra    <= {CONV1_ACC_AW{1'b0}};
            conv1_relu_we   <= 1'b0;
            conv1_relu_wa   <= {CONV1_RELU_AW{1'b0}};
            conv1_relu_wd   <= {DATA_WIDTH{1'b0}};
            conv2_acc_ra    <= {CONV2_ACC_AW{1'b0}};
            conv2_relu_we   <= 1'b0;
            conv2_relu_wa   <= {CONV2_RELU_AW{1'b0}};
            conv2_relu_wd   <= {DATA_WIDTH{1'b0}};
            gap_avg_ra      <= {GAP_AVG_AW{1'b0}};
            gap_int8_we     <= 1'b0;
            gap_int8_wa     <= {GAP_INT8_AW{1'b0}};
            gap_int8_wd     <= {DATA_WIDTH{1'b0}};
            fc_acc_ra       <= {FC_ACC_AW{1'b0}};
            req_in_valid    <= 1'b0;
            req_acc_in      <= {ACC_WIDTH{1'b0}};
            req_multiplier  <= {ACC_WIDTH{1'b0}};
            req_shift       <= 8'd0;
            post_idx        <= 32'd0;
            arg_idx         <= 32'd0;
            best_val        <= {ACC_WIDTH{1'b0}};
            best_idx        <= 32'd0;
            conv1_requant_m <= {ACC_WIDTH{1'b0}};
            conv1_requant_s <= 8'd0;
            conv2_requant_m <= {ACC_WIDTH{1'b0}};
            conv2_requant_s <= 8'd0;
            gap_requant_m   <= {ACC_WIDTH{1'b0}};
            gap_requant_s   <= 8'd0;
            fc_requant_m    <= {ACC_WIDTH{1'b0}};
            fc_requant_s    <= 8'd0;
            for (clear_idx = 0; clear_idx < NUM_CLASSES; clear_idx = clear_idx + 1) begin
                output_mem[clear_idx] <= {ACC_WIDTH{1'b0}};
            end
        end else begin
            // Default deassertions for one-shot pulse signals
            conv1_start     <= 1'b0;
            conv2_start     <= 1'b0;
            gap_start       <= 1'b0;
            fc_start        <= 1'b0;
            conv1_relu_we   <= 1'b0;
            conv2_relu_we   <= 1'b0;
            gap_int8_we     <= 1'b0;
            req_in_valid    <= 1'b0;

            // CFG_REQUANT writes (small registers, not BRAM)
            if (cfg_we && (cfg_target == CFG_REQUANT)) begin
                case (cfg_addr[2:0])
                    3'd0: conv1_requant_m <= cfg_wdata;
                    3'd1: conv1_requant_s <= cfg_wdata[7:0];
                    3'd2: conv2_requant_m <= cfg_wdata;
                    3'd3: conv2_requant_s <= cfg_wdata[7:0];
                    3'd4: gap_requant_m   <= cfg_wdata;
                    3'd5: gap_requant_s   <= cfg_wdata[7:0];
                    3'd6: fc_requant_m    <= cfg_wdata;
                    3'd7: fc_requant_s    <= cfg_wdata[7:0];
                    default: ;
                endcase
            end

            case (state)
                S_IDLE: begin
                    done         <= 1'b0;
                    output_valid <= 1'b0;
                    if (start) begin
                        state <= S_CONV1_PREP;
                    end
                end

                S_CONV1_PREP: begin
                    conv1_start <= 1'b1;
                    state       <= S_CONV1_RUN;
                end

                S_CONV1_RUN: begin
                    if (conv1_done) begin
                        post_idx <= 32'd0;
                        state    <= S_CONV1_POST_R;
                    end
                end

                S_CONV1_POST_R: begin
                    conv1_acc_ra <= post_idx[CONV1_ACC_AW-1:0];
                    state        <= S_CONV1_POST_W;
                end

                S_CONV1_POST_W: begin
                    state <= S_CONV1_POST_P;
                end

                S_CONV1_POST_P: begin
                    req_in_valid   <= 1'b1;
                    req_acc_in     <= conv1_acc_rd;
                    req_multiplier <= conv1_requant_m;
                    req_shift      <= conv1_requant_s;
                    state          <= S_CONV1_POST_O;
                end

                S_CONV1_POST_O: begin
                    if (req_out_valid) begin
                        conv1_relu_we <= 1'b1;
                        conv1_relu_wa <= post_idx[CONV1_RELU_AW-1:0];
                        conv1_relu_wd <= relu_int8(req_y_out);
                        state         <= S_CONV1_POST_N;
                    end
                end

                S_CONV1_POST_N: begin
                    if (post_idx == CONV1_ACC_DEPTH-1) begin
                        post_idx <= 32'd0;
                        state    <= S_CONV2_PREP;
                    end else begin
                        post_idx <= post_idx + 32'd1;
                        state    <= S_CONV1_POST_R;
                    end
                end

                S_CONV2_PREP: begin
                    conv2_start <= 1'b1;
                    state       <= S_CONV2_RUN;
                end

                S_CONV2_RUN: begin
                    if (conv2_done) begin
                        post_idx <= 32'd0;
                        state    <= S_CONV2_POST_R;
                    end
                end

                S_CONV2_POST_R: begin
                    conv2_acc_ra <= post_idx[CONV2_ACC_AW-1:0];
                    state        <= S_CONV2_POST_W;
                end

                S_CONV2_POST_W: begin
                    state <= S_CONV2_POST_P;
                end

                S_CONV2_POST_P: begin
                    req_in_valid   <= 1'b1;
                    req_acc_in     <= conv2_acc_rd;
                    req_multiplier <= conv2_requant_m;
                    req_shift      <= conv2_requant_s;
                    state          <= S_CONV2_POST_O;
                end

                S_CONV2_POST_O: begin
                    if (req_out_valid) begin
                        conv2_relu_we <= 1'b1;
                        conv2_relu_wa <= post_idx[CONV2_RELU_AW-1:0];
                        conv2_relu_wd <= relu_int8(req_y_out);
                        state         <= S_CONV2_POST_N;
                    end
                end

                S_CONV2_POST_N: begin
                    if (post_idx == CONV2_ACC_DEPTH-1) begin
                        post_idx <= 32'd0;
                        state    <= S_GAP_PREP;
                    end else begin
                        post_idx <= post_idx + 32'd1;
                        state    <= S_CONV2_POST_R;
                    end
                end

                S_GAP_PREP: begin
                    gap_start <= 1'b1;
                    state     <= S_GAP_RUN;
                end

                S_GAP_RUN: begin
                    if (gap_done) begin
                        post_idx <= 32'd0;
                        state    <= S_GAP_POST_R;
                    end
                end

                S_GAP_POST_R: begin
                    gap_avg_ra <= post_idx[GAP_AVG_AW-1:0];
                    state      <= S_GAP_POST_W;
                end

                S_GAP_POST_W: begin
                    state <= S_GAP_POST_X;
                end

                S_GAP_POST_X: begin
                    gap_int8_we <= 1'b1;
                    gap_int8_wa <= post_idx[GAP_INT8_AW-1:0];
                    gap_int8_wd <= sat_int32_to_int8(gap_avg_rd);
                    if (post_idx == GAP_AVG_DEPTH-1) begin
                        state <= S_FC_PREP;
                    end else begin
                        post_idx <= post_idx + 32'd1;
                        state    <= S_GAP_POST_R;
                    end
                end

                S_FC_PREP: begin
                    fc_started <= 1'b0;
                    state      <= S_FC_RUN;
                end

                S_FC_RUN: begin
                    if (!fc_started) begin
                        fc_start   <= 1'b1;
                        fc_started <= 1'b1;
                    end else if (fc_done) begin
                        arg_idx  <= 32'd0;
                        best_val <= 32'sh80000000;  // most-negative INT32
                        best_idx <= 32'd0;
                        state    <= S_ARG_R;
                    end
                end

                S_ARG_R: begin
                    fc_acc_ra <= arg_idx[FC_ACC_AW-1:0];
                    state     <= S_ARG_W;
                end

                S_ARG_W: begin
                    state <= S_ARG_X;
                end

                S_ARG_X: begin
                    if (arg_idx < NUM_CLASSES) begin
                        output_mem[arg_idx[2:0]] <= fc_acc_rd;
                        if (fc_acc_rd > best_val) begin
                            best_val <= fc_acc_rd;
                            best_idx <= arg_idx;
                        end
                    end
                    if (arg_idx == NUM_CLASSES-1) begin
                        class_out    <= ((fc_acc_rd > best_val) ? arg_idx[2:0]
                                                                : best_idx[2:0]);
                        done         <= 1'b1;
                        output_valid <= 1'b1;
                        state        <= S_DONE;
                    end else begin
                        arg_idx <= arg_idx + 32'd1;
                        state   <= S_ARG_R;
                    end
                end

                S_DONE: begin
                    done         <= 1'b1;
                    output_valid <= 1'b1;
                    if (!start) begin
                        done         <= 1'b0;
                        output_valid <= 1'b0;
                        state        <= S_IDLE;
                    end
                end

                default: begin
                    state        <= S_IDLE;
                    done         <= 1'b0;
                    output_valid <= 1'b0;
                end
            endcase
        end
    end

endmodule
