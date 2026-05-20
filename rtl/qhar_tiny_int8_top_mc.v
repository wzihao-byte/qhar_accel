`timescale 1ns/1ps
`include "fixed_point_pkg.vh"
`include "cost_profile_pkg.vh"

// qhar_tiny_int8_top_mc
// ---------------------
// BRAM-friendly multi-cycle Tiny INT8 inference top.
//
// The top keeps runtime-loadable model memories, but the main datapath is now
// stream fused:
//   cfg load  -> act_buf bank0, conv1_b_bram, conv2_w_bram, conv2_b_bram,
//                fc_w_bram, fc_b_bram, requant_params (regs)
//                PERF keeps resident input/Conv1 weights; COST reads input
//                through an external sync port and streams Conv1 weights into
//                a one-output-channel cache.
//   conv1     -> packed4 window-buffer Conv1 -> requantize_pipe -> ReLU -> act_buf bank1
//   conv2     -> read act_buf bank1 -> conv1d_engine_mc -> requantize_pipe
//                -> ReLU -> streaming GAP sums
//   gap_pst   -> write averaged/saturated INT8 gap vector
//   fc        -> fc_engine_bram reads gap_int8/fc_w/fc_b, writes fc_acc_bram
//   argmax    -> stream fc_acc_bram, find max, drive class_out and logits
//
// Compared with the previous BRAM-port top, the INT32 conv accumulator BRAM
// readback passes are removed, and Conv2 no longer writes a full activation
// map before GAP.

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
    input  wire                              clk,
    input  wire                              rst,
    input  wire                              start,

    input  wire                              cfg_we,
    input  wire [2:0]                        cfg_target,
    input  wire [CFG_ADDR_WIDTH-1:0]         cfg_addr,
    input  wire signed [ACC_WIDTH-1:0]       cfg_wdata,

    output wire                              input_act_rd_valid,
    output wire [CFG_ADDR_WIDTH-1:0]         input_act_rd_addr,
    input  wire signed [DATA_WIDTH-1:0]      input_act_rd_data,

    output wire                              conv1_w_stream_req_valid,
    output wire [CFG_ADDR_WIDTH-1:0]         conv1_w_stream_req_addr,
    input  wire                              conv1_w_stream_req_ready,
    input  wire signed [DATA_WIDTH-1:0]      conv1_w_stream_rsp_data,
    input  wire                              conv1_w_stream_rsp_valid,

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
    localparam CONV1_TOTAL_TAPS = C_IN * K1;
    localparam CONV1_TAP_GROUPS = (CONV1_TOTAL_TAPS + PAR_MAC - 1) / PAR_MAC;
    localparam CONV1_W_PACK_DEPTH = C1 * CONV1_TAP_GROUPS;
    localparam CONV1_W_CACHE_DEPTH = CONV1_TAP_GROUPS;
    localparam CONV1_B_DEPTH    = C1;
    localparam CONV1_ACC_DEPTH  = C1 * T_IN;
    localparam CONV1_RELU_DEPTH = C1 * T_IN;
    localparam ACT_BUF_DEPTH    = (INPUT_DEPTH > CONV1_RELU_DEPTH) ? INPUT_DEPTH : CONV1_RELU_DEPTH;
    localparam CONV2_W_DEPTH    = C2 * C1 * K2;
    localparam CONV2_B_DEPTH    = C2;
    localparam CONV2_ACC_DEPTH  = C2 * T_IN;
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
    localparam ACT_BUF_AW    = clog2_min1(ACT_BUF_DEPTH);
    localparam CONV1_W_AW    = clog2_min1(CONV1_W_DEPTH);
    localparam CONV1_W_PACK_AW = clog2_min1(CONV1_W_PACK_DEPTH);
    localparam CONV1_W_CACHE_AW = clog2_min1(CONV1_W_CACHE_DEPTH);
    localparam CONV1_B_AW    = clog2_min1(CONV1_B_DEPTH);
    localparam CONV1_ACC_AW  = clog2_min1(CONV1_ACC_DEPTH);
    localparam CONV1_OCH_AW  = clog2_min1(T_IN);
    localparam CONV1_RELU_AW = clog2_min1(CONV1_RELU_DEPTH);
    localparam CONV2_W_AW    = clog2_min1(CONV2_W_DEPTH);
    localparam CONV2_B_AW    = clog2_min1(CONV2_B_DEPTH);
    localparam CONV2_ACC_AW  = clog2_min1(CONV2_ACC_DEPTH);
    localparam GAP_INT8_AW   = clog2_min1(GAP_INT8_DEPTH);
    localparam FC_W_AW       = clog2_min1(FC_W_DEPTH);
    localparam FC_B_AW       = clog2_min1(FC_B_DEPTH);
    localparam FC_ACC_AW     = clog2_min1(FC_ACC_DEPTH);

    localparam S_IDLE         = 5'd0;
    localparam S_CONV1_LOAD   = 5'd1;
    localparam S_CONV1_LOAD_WAIT = 5'd2;
    localparam S_CONV1_PREP   = 5'd3;
    localparam S_CONV1_RUN    = 5'd4;
    localparam S_CONV1_DRAIN  = 5'd5;
    localparam S_CONV2_PREP   = 5'd6;
    localparam S_CONV2_RUN    = 5'd7;
    localparam S_CONV2_DRAIN  = 5'd8;
    localparam S_GAP_DIV_INIT = 5'd9;
    localparam S_GAP_DIV_STEP = 5'd10;
    localparam S_GAP_WRITE    = 5'd11;
    localparam S_FC_PREP      = 5'd12;
    localparam S_FC_RUN       = 5'd13;
    localparam S_ARG_R        = 5'd14;
    localparam S_ARG_W        = 5'd15;
    localparam S_ARG_X        = 5'd16;
    localparam S_DONE         = 5'd17;

    reg [4:0] state;

    // ========================================================================
    // Configuration / requantize parameters
    // ========================================================================
    reg signed [ACC_WIDTH-1:0]  conv1_requant_m;
    reg [7:0]                   conv1_requant_s;
    reg signed [ACC_WIDTH-1:0]  conv2_requant_m;
    reg [7:0]                   conv2_requant_s;
    reg signed [ACC_WIDTH-1:0]  gap_requant_m;
    reg [7:0]                   gap_requant_s;
    reg signed [ACC_WIDTH-1:0]  fc_requant_m;
    reg [7:0]                   fc_requant_s;

    reg signed [ACC_WIDTH-1:0]     output_mem [0:NUM_CLASSES-1];
    reg signed [GAP_ACC_WIDTH-1:0] gap_sum_mem [0:C2-1];

    assign logit0_out = output_mem[0];
    assign logit1_out = output_mem[1];
    assign logit2_out = output_mem[2];

    localparam signed [CONV1_ACC_WIDTH-1:0] CONV1_ACC_MAX_N = {1'b0, {(CONV1_ACC_WIDTH-1){1'b1}}};
    localparam signed [CONV1_ACC_WIDTH-1:0] CONV1_ACC_MIN_N = {1'b1, {(CONV1_ACC_WIDTH-1){1'b0}}};
    localparam signed [CONV2_ACC_WIDTH-1:0] CONV2_ACC_MAX_N = {1'b0, {(CONV2_ACC_WIDTH-1){1'b1}}};
    localparam signed [CONV2_ACC_WIDTH-1:0] CONV2_ACC_MIN_N = {1'b1, {(CONV2_ACC_WIDTH-1){1'b0}}};
    localparam signed [FC_ACC_WIDTH-1:0] FC_ACC_MAX_N = {1'b0, {(FC_ACC_WIDTH-1){1'b1}}};
    localparam signed [FC_ACC_WIDTH-1:0] FC_ACC_MIN_N = {1'b1, {(FC_ACC_WIDTH-1){1'b0}}};

    wire signed [ACC_WIDTH-1:0] conv1_acc_max_ext = CONV1_ACC_MAX_N;
    wire signed [ACC_WIDTH-1:0] conv1_acc_min_ext = CONV1_ACC_MIN_N;
    wire signed [ACC_WIDTH-1:0] conv2_acc_max_ext = CONV2_ACC_MAX_N;
    wire signed [ACC_WIDTH-1:0] conv2_acc_min_ext = CONV2_ACC_MIN_N;
    wire signed [ACC_WIDTH-1:0] fc_acc_max_ext    = FC_ACC_MAX_N;
    wire signed [ACC_WIDTH-1:0] fc_acc_min_ext    = FC_ACC_MIN_N;

    function automatic signed [CONV1_ACC_WIDTH-1:0] sat_to_conv1_acc;
        input signed [ACC_WIDTH-1:0] x;
        begin
            if (x > conv1_acc_max_ext) begin
                sat_to_conv1_acc = CONV1_ACC_MAX_N;
            end else if (x < conv1_acc_min_ext) begin
                sat_to_conv1_acc = CONV1_ACC_MIN_N;
            end else begin
                sat_to_conv1_acc = x[CONV1_ACC_WIDTH-1:0];
            end
        end
    endfunction

    function automatic signed [CONV2_ACC_WIDTH-1:0] sat_to_conv2_acc;
        input signed [ACC_WIDTH-1:0] x;
        begin
            if (x > conv2_acc_max_ext) begin
                sat_to_conv2_acc = CONV2_ACC_MAX_N;
            end else if (x < conv2_acc_min_ext) begin
                sat_to_conv2_acc = CONV2_ACC_MIN_N;
            end else begin
                sat_to_conv2_acc = x[CONV2_ACC_WIDTH-1:0];
            end
        end
    endfunction

    function automatic signed [FC_ACC_WIDTH-1:0] sat_to_fc_acc;
        input signed [ACC_WIDTH-1:0] x;
        begin
            if (x > fc_acc_max_ext) begin
                sat_to_fc_acc = FC_ACC_MAX_N;
            end else if (x < fc_acc_min_ext) begin
                sat_to_fc_acc = FC_ACC_MIN_N;
            end else begin
                sat_to_fc_acc = x[FC_ACC_WIDTH-1:0];
            end
        end
    endfunction

    // ========================================================================
    // BRAM port wires
    // ========================================================================
    wire                         input_we;
    wire [INPUT_AW-1:0]          input_wa;
    wire signed [DATA_WIDTH-1:0] input_wd;
    wire [INPUT_AW-1:0]          input_ra;
    wire signed [DATA_WIDTH-1:0] input_rd;

    wire                         conv1_w_we;
    wire [CONV1_W_AW-1:0]        conv1_w_wa;
    wire signed [DATA_WIDTH-1:0] conv1_w_wd;
    wire [CONV1_W_PACK_AW-1:0]   conv1_w_pack_ra_full;
    wire [CONV1_W_CACHE_AW-1:0]  conv1_w_pack_ra_cache;
    wire [PAR_MAC*DATA_WIDTH-1:0] conv1_w_pack_rd_full;
    wire [PAR_MAC*DATA_WIDTH-1:0] conv1_w_pack_rd_cache;
    wire [CONV1_W_AW-1:0]        conv1_w_stream_req_addr_local;
    reg                          conv1_w_cache_load_start;
    wire                         conv1_w_cache_load_busy;
    wire                         conv1_w_cache_load_done;
    reg  [31:0]                  conv1_cache_ch;

    wire                         conv1_b_we;
    wire [CONV1_B_AW-1:0]        conv1_b_wa;
    wire signed [CONV1_ACC_WIDTH-1:0] conv1_b_wd;
    wire [CONV1_B_AW-1:0]        conv1_b_ra_full;
    wire [CONV1_B_AW-1:0]        conv1_b_ra_cache;
    wire                         conv1_b_ra_cache_unused;
    wire [CONV1_B_AW-1:0]        conv1_b_ra;
    wire signed [CONV1_ACC_WIDTH-1:0] conv1_b_rd;

    wire                         conv1_acc_we_full;
    wire [CONV1_ACC_AW-1:0]      conv1_acc_wa_full;
    wire signed [CONV1_ACC_WIDTH-1:0] conv1_acc_wd_full;
    wire                         conv1_acc_we_cache;
    wire [CONV1_OCH_AW-1:0]      conv1_acc_wa_cache;
    wire signed [CONV1_ACC_WIDTH-1:0] conv1_acc_wd_cache;
    wire                         conv1_acc_we;
    wire [CONV1_ACC_AW-1:0]      conv1_acc_wa;
    wire signed [CONV1_ACC_WIDTH-1:0] conv1_acc_wd;
    wire [31:0]                  conv1_acc_wa_cache_abs;
    wire signed [ACC_WIDTH-1:0]  conv1_acc_wd_ext;

    reg                          conv1_relu_we;
    reg  [CONV1_RELU_AW-1:0]     conv1_relu_wa;
    reg  signed [DATA_WIDTH-1:0] conv1_relu_wd;
    wire [CONV1_RELU_AW-1:0]     conv1_relu_ra;
    wire signed [DATA_WIDTH-1:0] conv1_relu_rd;
    wire                         act_buf_phase;
    wire [ACT_BUF_AW-1:0]        act_buf_seed_wa;
    wire [ACT_BUF_AW-1:0]        act_buf_wr_addr;
    wire [ACT_BUF_AW-1:0]        act_buf_rd_addr;
    wire signed [DATA_WIDTH-1:0] act_buf_rd_data;
    wire signed [DATA_WIDTH-1:0] conv1_relu_bank_rd_data;

    wire                         conv2_w_we;
    wire [CONV2_W_AW-1:0]        conv2_w_wa;
    wire signed [DATA_WIDTH-1:0] conv2_w_wd;
    wire [CONV2_W_AW-1:0]        conv2_w_ra;
    wire signed [DATA_WIDTH-1:0] conv2_w_rd;

    wire                         conv2_b_we;
    wire [CONV2_B_AW-1:0]        conv2_b_wa;
    wire signed [CONV2_ACC_WIDTH-1:0] conv2_b_wd;
    wire [CONV2_B_AW-1:0]        conv2_b_ra;
    wire signed [CONV2_ACC_WIDTH-1:0] conv2_b_rd;

    wire                         conv2_acc_we;
    wire [CONV2_ACC_AW-1:0]      conv2_acc_wa;
    wire signed [CONV2_ACC_WIDTH-1:0] conv2_acc_wd;
    wire signed [ACC_WIDTH-1:0]  conv2_acc_wd_ext;

    reg                          gap_int8_we;
    reg  [GAP_INT8_AW-1:0]       gap_int8_wa;
    reg  signed [DATA_WIDTH-1:0] gap_int8_wd;
    wire [GAP_INT8_AW-1:0]       gap_int8_ra;
    wire signed [DATA_WIDTH-1:0] gap_int8_rd;

    wire                         fc_w_we;
    wire [FC_W_AW-1:0]           fc_w_wa;
    wire signed [DATA_WIDTH-1:0] fc_w_wd;
    wire [FC_W_AW-1:0]           fc_w_ra;
    wire signed [DATA_WIDTH-1:0] fc_w_rd;

    wire                         fc_b_we;
    wire [FC_B_AW-1:0]           fc_b_wa;
    wire signed [FC_ACC_WIDTH-1:0] fc_b_wd;
    wire [FC_B_AW-1:0]           fc_b_ra;
    wire signed [FC_ACC_WIDTH-1:0] fc_b_rd;

    wire                         fc_acc_we;
    wire [FC_ACC_AW-1:0]         fc_acc_wa;
    wire signed [FC_ACC_WIDTH-1:0] fc_acc_wd;
    wire signed [ACC_WIDTH-1:0]  fc_acc_wd_ext;
    reg  [FC_ACC_AW-1:0]         fc_acc_ra;
    wire signed [ACC_WIDTH-1:0]  fc_acc_rd;

    // ========================================================================
    // BRAM instances
    // ========================================================================
    // conv1_relu_we is registered one cycle before the BRAM write observes it,
    // so keep the buffer in Conv1 write phase until the last ReLU write drains.
    assign act_buf_phase = !conv1_relu_we &&
                            ((state == S_CONV2_PREP) ||
                            (state == S_CONV2_RUN) ||
                            (state == S_CONV2_DRAIN));
    assign act_buf_seed_wa = input_wa;
    assign act_buf_wr_addr = conv1_relu_wa;
    assign act_buf_rd_addr = act_buf_phase ? conv1_relu_ra : input_ra;

    generate
        if (INPUT_ACT_LOCAL_SOURCE) begin : g_act_local
            assign input_act_rd_valid = 1'b0;
            assign input_act_rd_addr = {CFG_ADDR_WIDTH{1'b0}};
            assign input_rd = act_buf_rd_data;
            assign conv1_relu_rd = act_buf_rd_data;

            act_buf_pingpong #(
                .DATA_WIDTH(DATA_WIDTH),
                .DEPTH(ACT_BUF_DEPTH),
                .BANK0_DEPTH(INPUT_DEPTH),
                .BANK1_DEPTH(CONV1_RELU_DEPTH),
                .ADDR_WIDTH(ACT_BUF_AW),
                .STYLE("block")
            ) u_act_buf (
                .clk(clk),
                .rst(rst),
                .phase(act_buf_phase),
                .seed_wr_en(input_we),
                .seed_wr_addr(act_buf_seed_wa),
                .seed_wr_data(input_wd),
                .wr_en(conv1_relu_we),
                .wr_addr(act_buf_wr_addr),
                .wr_data(conv1_relu_wd),
                .rd_addr(act_buf_rd_addr),
                .rd_data(act_buf_rd_data)
            );
        end else begin : g_act_external
            assign input_act_rd_valid = (state == S_CONV1_RUN) || (state == S_CONV1_DRAIN);
            assign input_act_rd_addr = {{(CFG_ADDR_WIDTH-INPUT_AW){1'b0}}, input_ra};
            assign input_rd = input_act_rd_data;
            assign conv1_relu_rd = conv1_relu_bank_rd_data;

            bram_sp #(
                .DATA_WIDTH(DATA_WIDTH),
                .DEPTH(CONV1_RELU_DEPTH),
                .ADDR_WIDTH(CONV1_RELU_AW),
                .STYLE("block")
            ) u_conv1_relu_bram (
                .clk(clk),
                .wr_en(conv1_relu_we),
                .wr_addr(conv1_relu_wa),
                .wr_data(conv1_relu_wd),
                .rd_addr(conv1_relu_ra),
                .rd_data(conv1_relu_bank_rd_data)
            );
        end
    endgenerate

    generate
        if (CONV1_WEIGHT_CACHE) begin : g_conv1_w_cache
            conv1_weight_stream_cache #(
                .C_OUT(C1),
                .TOTAL_TAPS(CONV1_TOTAL_TAPS),
                .LANES(PAR_MAC),
                .DATA_WIDTH(DATA_WIDTH),
                .SCALAR_DEPTH(CONV1_W_DEPTH),
                .CACHE_DEPTH(CONV1_W_CACHE_DEPTH),
                .SCALAR_ADDR_W(CONV1_W_AW),
                .CH_ADDR_W(CONV1_B_AW),
                .CACHE_ADDR_W(CONV1_W_CACHE_AW),
                .LOCAL_SOURCE(CONV1_WEIGHT_LOCAL_SOURCE),
                .STYLE("distributed")
            ) u_conv1_w_stream_cache (
                .clk(clk),
                .rst(rst),
                .cfg_we(conv1_w_we),
                .cfg_addr(conv1_w_wa),
                .cfg_wdata(conv1_w_wd),
                .load_start(conv1_w_cache_load_start),
                .load_out_ch(conv1_cache_ch[CONV1_B_AW-1:0]),
                .load_busy(conv1_w_cache_load_busy),
                .load_done(conv1_w_cache_load_done),
                .rd_pack_addr(conv1_w_pack_ra_cache),
                .rd_pack_data(conv1_w_pack_rd_cache),
                .src_req_valid(conv1_w_stream_req_valid),
                .src_req_addr(conv1_w_stream_req_addr_local),
                .src_req_ready(conv1_w_stream_req_ready),
                .src_rsp_data(conv1_w_stream_rsp_data),
                .src_rsp_valid(conv1_w_stream_rsp_valid)
            );
            assign conv1_w_pack_rd_full = {(PAR_MAC*DATA_WIDTH){1'b0}};
        end else begin : g_conv1_w_resident
            bram_sp_pack4_i8 #(
                .SCALAR_DEPTH(CONV1_W_DEPTH),
                .SCALAR_ADDR_W(CONV1_W_AW),
                .GROUP_SIZE(CONV1_TOTAL_TAPS),
                .PACK_LANES(PAR_MAC),
                .PACK_DEPTH(CONV1_W_PACK_DEPTH),
                .PACK_ADDR_W(CONV1_W_PACK_AW),
                .STYLE("block")
            ) u_conv1_w_bram (
                .clk(clk),
                .wr_en(conv1_w_we),
                .wr_addr(conv1_w_wa),
                .wr_data(conv1_w_wd),
                .rd_pack_addr(conv1_w_pack_ra_full),
                .rd_pack_data(conv1_w_pack_rd_full)
            );
            assign conv1_w_pack_rd_cache = {(PAR_MAC*DATA_WIDTH){1'b0}};
            assign conv1_w_cache_load_busy = 1'b0;
            assign conv1_w_cache_load_done = 1'b0;
            assign conv1_w_stream_req_valid = 1'b0;
            assign conv1_w_stream_req_addr_local = {CONV1_W_AW{1'b0}};
        end
    endgenerate
    bram_sp #(.DATA_WIDTH(CONV1_ACC_WIDTH), .DEPTH(CONV1_B_DEPTH),    .ADDR_WIDTH(CONV1_B_AW),    .STYLE("distributed")) u_conv1_b_bram   (.clk(clk), .wr_en(conv1_b_we),   .wr_addr(conv1_b_wa),   .wr_data(conv1_b_wd),   .rd_addr(conv1_b_ra),    .rd_data(conv1_b_rd));
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(CONV2_W_DEPTH),    .ADDR_WIDTH(CONV2_W_AW),    .STYLE(CONV2_WEIGHT_STYLE)) u_conv2_w_bram   (.clk(clk), .wr_en(conv2_w_we),   .wr_addr(conv2_w_wa),   .wr_data(conv2_w_wd),   .rd_addr(conv2_w_ra),    .rd_data(conv2_w_rd));
    bram_sp #(.DATA_WIDTH(CONV2_ACC_WIDTH), .DEPTH(CONV2_B_DEPTH),    .ADDR_WIDTH(CONV2_B_AW),    .STYLE("distributed")) u_conv2_b_bram   (.clk(clk), .wr_en(conv2_b_we),   .wr_addr(conv2_b_wa),   .wr_data(conv2_b_wd),   .rd_addr(conv2_b_ra),    .rd_data(conv2_b_rd));
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(GAP_INT8_DEPTH),   .ADDR_WIDTH(GAP_INT8_AW),   .STYLE("distributed")) u_gap_int8_bram  (.clk(clk), .wr_en(gap_int8_we),  .wr_addr(gap_int8_wa),  .wr_data(gap_int8_wd),  .rd_addr(gap_int8_ra),   .rd_data(gap_int8_rd));
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(FC_W_DEPTH),       .ADDR_WIDTH(FC_W_AW),       .STYLE("distributed")) u_fc_w_bram      (.clk(clk), .wr_en(fc_w_we),      .wr_addr(fc_w_wa),      .wr_data(fc_w_wd),      .rd_addr(fc_w_ra),       .rd_data(fc_w_rd));
    bram_sp #(.DATA_WIDTH(FC_ACC_WIDTH), .DEPTH(FC_B_DEPTH),       .ADDR_WIDTH(FC_B_AW),       .STYLE("distributed")) u_fc_b_bram      (.clk(clk), .wr_en(fc_b_we),      .wr_addr(fc_b_wa),      .wr_data(fc_b_wd),      .rd_addr(fc_b_ra),       .rd_data(fc_b_rd));
    bram_sp #(.DATA_WIDTH(ACC_WIDTH),    .DEPTH(FC_ACC_DEPTH),     .ADDR_WIDTH(FC_ACC_AW),     .STYLE("distributed")) u_fc_acc_bram    (.clk(clk), .wr_en(fc_acc_we),    .wr_addr(fc_acc_wa),    .wr_data(fc_acc_wd_ext),.rd_addr(fc_acc_ra),     .rd_data(fc_acc_rd));

    // ========================================================================
    // cfg-write routing
    // ========================================================================
    assign input_we   = cfg_we && (cfg_target == CFG_INPUT)   && (cfg_addr < INPUT_DEPTH);
    assign input_wa   = cfg_addr[INPUT_AW-1:0];
    assign input_wd   = cfg_wdata[DATA_WIDTH-1:0];

    assign conv1_w_we = cfg_we && (cfg_target == CFG_CONV1_W) && (cfg_addr < CONV1_W_DEPTH);
    assign conv1_w_wa = cfg_addr[CONV1_W_AW-1:0];
    assign conv1_w_wd = cfg_wdata[DATA_WIDTH-1:0];
    assign conv1_w_stream_req_addr = conv1_w_stream_req_addr_local;

    assign conv1_b_we = cfg_we && (cfg_target == CFG_CONV1_B) && (cfg_addr < CONV1_B_DEPTH);
    assign conv1_b_wa = cfg_addr[CONV1_B_AW-1:0];
    assign conv1_b_wd = sat_to_conv1_acc(cfg_wdata);
    assign conv1_acc_wd_ext = conv1_acc_wd;

    assign conv2_w_we = cfg_we && (cfg_target == CFG_CONV2_W) && (cfg_addr < CONV2_W_DEPTH);
    assign conv2_w_wa = cfg_addr[CONV2_W_AW-1:0];
    assign conv2_w_wd = cfg_wdata[DATA_WIDTH-1:0];

    assign conv2_b_we = cfg_we && (cfg_target == CFG_CONV2_B) && (cfg_addr < CONV2_B_DEPTH);
    assign conv2_b_wa = cfg_addr[CONV2_B_AW-1:0];
    assign conv2_b_wd = sat_to_conv2_acc(cfg_wdata);
    assign conv2_acc_wd_ext = conv2_acc_wd;

    assign fc_w_we    = cfg_we && (cfg_target == CFG_FC_W)    && (cfg_addr < FC_W_DEPTH);
    assign fc_w_wa    = cfg_addr[FC_W_AW-1:0];
    assign fc_w_wd    = cfg_wdata[DATA_WIDTH-1:0];

    assign fc_b_we    = cfg_we && (cfg_target == CFG_FC_B)    && (cfg_addr < FC_B_DEPTH);
    assign fc_b_wa    = cfg_addr[FC_B_AW-1:0];
    assign fc_b_wd    = sat_to_fc_acc(cfg_wdata);
    assign fc_acc_wd_ext = fc_acc_wd;

    // ========================================================================
    // Engine instances
    // ========================================================================
    reg  conv1_start;
    wire conv1_busy;
    wire conv1_done;
    wire conv1_busy_full;
    wire conv1_done_full;
    wire conv1_busy_cache;
    wire conv1_done_cache;
    reg  conv2_start;
    wire conv2_busy;
    wire conv2_done;
    reg  fc_start;
    reg  fc_started;
    wire fc_done;

    assign conv1_busy = CONV1_WEIGHT_CACHE ? conv1_busy_cache : conv1_busy_full;
    assign conv1_done = CONV1_WEIGHT_CACHE ? conv1_done_cache : conv1_done_full;
    assign conv1_b_ra_cache = conv1_cache_ch[CONV1_B_AW-1:0];
    assign conv1_b_ra = CONV1_WEIGHT_CACHE ? conv1_b_ra_cache : conv1_b_ra_full;
    assign conv1_acc_wa_cache_abs = (conv1_cache_ch * T_IN) + conv1_acc_wa_cache;
    assign conv1_acc_we = CONV1_WEIGHT_CACHE ? conv1_acc_we_cache : conv1_acc_we_full;
    assign conv1_acc_wa = CONV1_WEIGHT_CACHE ? conv1_acc_wa_cache_abs[CONV1_ACC_AW-1:0] : conv1_acc_wa_full;
    assign conv1_acc_wd = CONV1_WEIGHT_CACHE ? conv1_acc_wd_cache : conv1_acc_wd_full;

    generate
        if (CONV1_WEIGHT_CACHE) begin : g_conv1_engine_cache
            conv1d_engine_mc_pack4_lb #(
                .C_IN(C_IN),
                .C_OUT(1),
                .T_LEN(T_IN),
                .K(K1),
                .PAD(PAD1),
                .STRIDE(1),
                .LANES(PAR_MAC),
                .DATA_WIDTH(DATA_WIDTH),
                .ACC_WIDTH(CONV1_ACC_WIDTH)
            ) u_conv1_engine (
                .clk(clk),
                .rst(rst),
                .start(conv1_start),
                .busy(conv1_busy_cache),
                .done(conv1_done_cache),
                .act_rd_addr(input_ra),
                .act_rd_data(input_rd),
                .weight_pack_rd_addr(conv1_w_pack_ra_cache),
                .weight_pack_rd_data(conv1_w_pack_rd_cache),
                .bias_rd_addr(conv1_b_ra_cache_unused),
                .bias_rd_data(conv1_b_rd),
                .out_wr_en(conv1_acc_we_cache),
                .out_wr_addr(conv1_acc_wa_cache),
                .out_wr_data(conv1_acc_wd_cache)
            );
            assign conv1_busy_full = 1'b0;
            assign conv1_done_full = 1'b0;
            assign conv1_w_pack_ra_full = {CONV1_W_PACK_AW{1'b0}};
            assign conv1_b_ra_full = {CONV1_B_AW{1'b0}};
            assign conv1_acc_we_full = 1'b0;
            assign conv1_acc_wa_full = {CONV1_ACC_AW{1'b0}};
            assign conv1_acc_wd_full = {CONV1_ACC_WIDTH{1'b0}};
        end else begin : g_conv1_engine_resident
            conv1d_engine_mc_pack4_lb #(
                .C_IN(C_IN),
                .C_OUT(C1),
                .T_LEN(T_IN),
                .K(K1),
                .PAD(PAD1),
                .STRIDE(1),
                .LANES(PAR_MAC),
                .DATA_WIDTH(DATA_WIDTH),
                .ACC_WIDTH(CONV1_ACC_WIDTH)
            ) u_conv1_engine (
                .clk(clk),
                .rst(rst),
                .start(conv1_start),
                .busy(conv1_busy_full),
                .done(conv1_done_full),
                .act_rd_addr(input_ra),
                .act_rd_data(input_rd),
                .weight_pack_rd_addr(conv1_w_pack_ra_full),
                .weight_pack_rd_data(conv1_w_pack_rd_full),
                .bias_rd_addr(conv1_b_ra_full),
                .bias_rd_data(conv1_b_rd),
                .out_wr_en(conv1_acc_we_full),
                .out_wr_addr(conv1_acc_wa_full),
                .out_wr_data(conv1_acc_wd_full)
            );
            assign conv1_busy_cache = 1'b0;
            assign conv1_done_cache = 1'b0;
            assign conv1_w_pack_ra_cache = {CONV1_W_CACHE_AW{1'b0}};
            assign conv1_acc_we_cache = 1'b0;
            assign conv1_acc_wa_cache = {CONV1_OCH_AW{1'b0}};
            assign conv1_acc_wd_cache = {CONV1_ACC_WIDTH{1'b0}};
        end
    endgenerate

    conv1d_engine_mc #(
        .C_IN(C1),
        .C_OUT(C2),
        .T_LEN(T_IN),
        .K(K2),
        .PAD(PAD2),
        .STRIDE(1),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(CONV2_ACC_WIDTH)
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

    fc_engine_bram #(
        .IN_FEATURES(C2),
        .OUT_FEATURES(NUM_CLASSES),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(FC_ACC_WIDTH)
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
    // Stream capture and shared requantize+ReLU pipeline
    // ========================================================================
    reg                         conv1_stream_valid;
    reg [CONV1_ACC_AW-1:0]      conv1_stream_addr;
    reg signed [ACC_WIDTH-1:0]  conv1_stream_acc;
    reg                         conv2_stream_valid;
    reg [CONV2_ACC_AW-1:0]      conv2_stream_addr;
    reg signed [ACC_WIDTH-1:0]  conv2_stream_acc;

    wire                        req_src_conv1;
    wire                        req_src_conv2;
    wire                        req_src_is_conv2;
    wire                        req_in_valid;
    wire                        req_in_ready;
    wire signed [ACC_WIDTH-1:0] req_acc_in;
    wire signed [ACC_WIDTH-1:0] req_multiplier;
    wire [7:0]                  req_shift;
    wire [31:0]                 req_src_addr;
    wire                        req_out_valid;
    wire signed [DATA_WIDTH-1:0] req_y_out;

    reg                         req_tag_valid_s0;
    reg                         req_tag_valid_s1;
    reg                         req_tag_valid_s2;
    reg                         req_tag_valid_s3;
    reg                         req_tag_is_conv2_s0;
    reg                         req_tag_is_conv2_s1;
    reg                         req_tag_is_conv2_s2;
    reg                         req_tag_is_conv2_s3;
    reg [31:0]                  req_tag_addr_s0;
    reg [31:0]                  req_tag_addr_s1;
    reg [31:0]                  req_tag_addr_s2;
    reg [31:0]                  req_tag_addr_s3;

    assign req_src_conv1   = ((state == S_CONV1_RUN) || (state == S_CONV1_DRAIN)) && conv1_stream_valid;
    assign req_src_conv2   = ((state == S_CONV2_RUN) || (state == S_CONV2_DRAIN)) && conv2_stream_valid;
    assign req_src_is_conv2 = req_src_conv2;
    assign req_in_valid    = req_src_conv1 || req_src_conv2;
    assign req_acc_in      = req_src_conv1 ? conv1_stream_acc : conv2_stream_acc;
    assign req_multiplier  = req_src_conv1 ? conv1_requant_m  : conv2_requant_m;
    assign req_shift       = req_src_conv1 ? conv1_requant_s  : conv2_requant_s;
    assign req_src_addr    = req_src_conv1 ? {{(32-CONV1_ACC_AW){1'b0}}, conv1_stream_addr}
                                           : {{(32-CONV2_ACC_AW){1'b0}}, conv2_stream_addr};

    requantize_pipe #(
        .ACC_WIDTH(ACC_WIDTH),
        .DATA_WIDTH(DATA_WIDTH),
        .ROUND(REQUANT_ROUND)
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

    wire req_out_fire;
    wire req_out_conv1_fire;
    wire req_out_conv2_fire;
    wire signed [DATA_WIDTH-1:0] req_relu_y;
    wire signed [GAP_ACC_WIDTH-1:0] req_relu_gap_ext;

    assign req_out_fire       = req_out_valid && req_tag_valid_s3;
    assign req_out_conv1_fire = req_out_fire && !req_tag_is_conv2_s3;
    assign req_out_conv2_fire = req_out_fire &&  req_tag_is_conv2_s3;
    assign req_relu_y          = relu_int8(req_y_out);
    assign req_relu_gap_ext    = req_relu_y;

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
    reg [31:0] conv1_req_in_count;
    reg [31:0] conv1_req_out_count;
    reg [31:0] conv2_req_in_count;
    reg [31:0] conv2_req_out_count;
    reg [31:0] conv2_gap_ch;
    reg [31:0] conv2_gap_t;
    reg [GAP_ACC_WIDTH-1:0] gap_div_dividend;
    reg [GAP_ACC_WIDTH-1:0] gap_div_quotient;
    reg [GAP_ACC_WIDTH:0]   gap_div_remainder;
    reg [31:0]          gap_div_count;

    wire conv1_out_last_fire;
    wire conv2_out_last_fire;
    wire conv1_count_reset;
    wire [GAP_ACC_WIDTH:0] gap_div_divisor;
    wire [GAP_ACC_WIDTH:0] gap_div_trial;

    assign conv1_out_last_fire = req_out_conv1_fire && (conv1_req_out_count == CONV1_ACC_DEPTH-1);
    assign conv2_out_last_fire = req_out_conv2_fire && (conv2_req_out_count == CONV2_ACC_DEPTH-1);
    assign conv1_count_reset = CONV1_WEIGHT_CACHE ?
                               ((state == S_CONV1_LOAD) && (conv1_cache_ch == 32'd0)) :
                               (state == S_CONV1_PREP);
    assign gap_div_divisor = T_IN;
    assign gap_div_trial = {gap_div_remainder[GAP_ACC_WIDTH-1:0], gap_div_dividend[GAP_ACC_WIDTH-1]};

    integer clear_idx;

    always @(posedge clk) begin
        if (rst) begin
            state           <= S_IDLE;
            done            <= 1'b0;
            output_valid    <= 1'b0;
            class_out       <= 3'd0;
            conv1_start     <= 1'b0;
            conv1_w_cache_load_start <= 1'b0;
            conv1_cache_ch  <= 32'd0;
            conv2_start     <= 1'b0;
            fc_start        <= 1'b0;
            fc_started      <= 1'b0;
            conv1_relu_we   <= 1'b0;
            conv1_relu_wa   <= {CONV1_RELU_AW{1'b0}};
            conv1_relu_wd   <= {DATA_WIDTH{1'b0}};
            gap_int8_we     <= 1'b0;
            gap_int8_wa     <= {GAP_INT8_AW{1'b0}};
            gap_int8_wd     <= {DATA_WIDTH{1'b0}};
            fc_acc_ra       <= {FC_ACC_AW{1'b0}};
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
            conv1_stream_valid <= 1'b0;
            conv1_stream_addr  <= {CONV1_ACC_AW{1'b0}};
            conv1_stream_acc   <= {ACC_WIDTH{1'b0}};
            conv2_stream_valid <= 1'b0;
            conv2_stream_addr  <= {CONV2_ACC_AW{1'b0}};
            conv2_stream_acc   <= {ACC_WIDTH{1'b0}};
            req_tag_valid_s0 <= 1'b0;
            req_tag_valid_s1 <= 1'b0;
            req_tag_valid_s2 <= 1'b0;
            req_tag_valid_s3 <= 1'b0;
            req_tag_is_conv2_s0 <= 1'b0;
            req_tag_is_conv2_s1 <= 1'b0;
            req_tag_is_conv2_s2 <= 1'b0;
            req_tag_is_conv2_s3 <= 1'b0;
            req_tag_addr_s0 <= 32'd0;
            req_tag_addr_s1 <= 32'd0;
            req_tag_addr_s2 <= 32'd0;
            req_tag_addr_s3 <= 32'd0;
            conv1_req_in_count  <= 32'd0;
            conv1_req_out_count <= 32'd0;
            conv2_req_in_count  <= 32'd0;
            conv2_req_out_count <= 32'd0;
            conv2_gap_ch        <= 32'd0;
            conv2_gap_t         <= 32'd0;
            gap_div_dividend    <= {GAP_ACC_WIDTH{1'b0}};
            gap_div_quotient    <= {GAP_ACC_WIDTH{1'b0}};
            gap_div_remainder   <= {(GAP_ACC_WIDTH+1){1'b0}};
            gap_div_count       <= 32'd0;
            for (clear_idx = 0; clear_idx < NUM_CLASSES; clear_idx = clear_idx + 1) begin
                output_mem[clear_idx] <= {ACC_WIDTH{1'b0}};
            end
            for (clear_idx = 0; clear_idx < C2; clear_idx = clear_idx + 1) begin
                gap_sum_mem[clear_idx] <= {GAP_ACC_WIDTH{1'b0}};
            end
        end else begin
            conv1_start   <= 1'b0;
            conv1_w_cache_load_start <= 1'b0;
            conv2_start   <= 1'b0;
            fc_start      <= 1'b0;
            conv1_relu_we <= 1'b0;
            gap_int8_we   <= 1'b0;

            conv1_stream_valid <= conv1_acc_we;
            conv1_stream_addr  <= conv1_acc_wa;
            conv1_stream_acc   <= conv1_acc_wd_ext;
            conv2_stream_valid <= conv2_acc_we;
            conv2_stream_addr  <= conv2_acc_wa;
            conv2_stream_acc   <= conv2_acc_wd_ext;

            req_tag_valid_s3 <= req_tag_valid_s2;
            req_tag_valid_s2 <= req_tag_valid_s1;
            req_tag_valid_s1 <= req_tag_valid_s0;
            req_tag_valid_s0 <= req_in_valid;
            req_tag_is_conv2_s3 <= req_tag_is_conv2_s2;
            req_tag_is_conv2_s2 <= req_tag_is_conv2_s1;
            req_tag_is_conv2_s1 <= req_tag_is_conv2_s0;
            req_tag_is_conv2_s0 <= req_src_is_conv2;
            req_tag_addr_s3 <= req_tag_addr_s2;
            req_tag_addr_s2 <= req_tag_addr_s1;
            req_tag_addr_s1 <= req_tag_addr_s0;
            req_tag_addr_s0 <= req_src_addr;

            if (req_in_valid && !req_src_is_conv2) begin
                conv1_req_in_count <= conv1_req_in_count + 32'd1;
            end else if (conv1_count_reset) begin
                conv1_req_in_count <= 32'd0;
            end
            if (req_in_valid && req_src_is_conv2) begin
                conv2_req_in_count <= conv2_req_in_count + 32'd1;
            end else if (state == S_CONV2_PREP) begin
                conv2_req_in_count <= 32'd0;
            end

            if (req_out_conv1_fire) begin
                conv1_relu_we <= 1'b1;
                conv1_relu_wa <= req_tag_addr_s3[CONV1_RELU_AW-1:0];
                conv1_relu_wd <= req_relu_y;
                conv1_req_out_count <= conv1_req_out_count + 32'd1;
            end else if (conv1_count_reset) begin
                conv1_req_out_count <= 32'd0;
            end

            if (req_out_conv2_fire) begin
                gap_sum_mem[conv2_gap_ch] <= gap_sum_mem[conv2_gap_ch] + req_relu_gap_ext;
                conv2_req_out_count <= conv2_req_out_count + 32'd1;
                if (conv2_gap_t == T_IN-1) begin
                    conv2_gap_t  <= 32'd0;
                    conv2_gap_ch <= conv2_gap_ch + 32'd1;
                end else begin
                    conv2_gap_t <= conv2_gap_t + 32'd1;
                end
            end else if (state == S_CONV2_PREP) begin
                conv2_req_out_count <= 32'd0;
                conv2_gap_ch        <= 32'd0;
                conv2_gap_t         <= 32'd0;
            end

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
                        conv1_cache_ch <= 32'd0;
                        if (CONV1_WEIGHT_CACHE) begin
                            state <= S_CONV1_LOAD;
                        end else begin
                            state <= S_CONV1_PREP;
                        end
                    end
                end

                S_CONV1_LOAD: begin
                    conv1_w_cache_load_start <= 1'b1;
                    state <= S_CONV1_LOAD_WAIT;
                end

                S_CONV1_LOAD_WAIT: begin
                    if (conv1_w_cache_load_done) begin
                        state <= S_CONV1_PREP;
                    end
                end

                S_CONV1_PREP: begin
                    conv1_start <= 1'b1;
                    state       <= S_CONV1_RUN;
                end

                S_CONV1_RUN: begin
                    if (conv1_done) begin
                        state <= S_CONV1_DRAIN;
                    end
                end

                S_CONV1_DRAIN: begin
                    if (CONV1_WEIGHT_CACHE && (conv1_cache_ch != C1-1)) begin
                        if (req_out_conv1_fire) begin
                            conv1_cache_ch <= conv1_cache_ch + 32'd1;
                            state <= S_CONV1_LOAD;
                        end
                    end else if (conv1_out_last_fire) begin
                        state <= S_CONV2_PREP;
                    end
                end

                S_CONV2_PREP: begin
                    conv2_start <= 1'b1;
                    for (clear_idx = 0; clear_idx < C2; clear_idx = clear_idx + 1) begin
                        gap_sum_mem[clear_idx] <= {GAP_ACC_WIDTH{1'b0}};
                    end
                    state <= S_CONV2_RUN;
                end

                S_CONV2_RUN: begin
                    if (conv2_done) begin
                        state <= S_CONV2_DRAIN;
                    end
                end

                S_CONV2_DRAIN: begin
                    if (conv2_out_last_fire) begin
                        post_idx <= 32'd0;
                        state    <= S_GAP_DIV_INIT;
                    end
                end

                S_GAP_DIV_INIT: begin
                    gap_div_dividend  <= gap_sum_mem[post_idx][GAP_ACC_WIDTH-1:0];
                    gap_div_quotient  <= {GAP_ACC_WIDTH{1'b0}};
                    gap_div_remainder <= {(GAP_ACC_WIDTH+1){1'b0}};
                    gap_div_count     <= 32'd0;
                    state             <= S_GAP_DIV_STEP;
                end

                S_GAP_DIV_STEP: begin
                    if (gap_div_trial >= gap_div_divisor) begin
                        gap_div_remainder <= gap_div_trial - gap_div_divisor;
                        gap_div_quotient  <= {gap_div_quotient[GAP_ACC_WIDTH-2:0], 1'b1};
                    end else begin
                        gap_div_remainder <= gap_div_trial;
                        gap_div_quotient  <= {gap_div_quotient[GAP_ACC_WIDTH-2:0], 1'b0};
                    end
                    gap_div_dividend <= {gap_div_dividend[GAP_ACC_WIDTH-2:0], 1'b0};
                    if (gap_div_count == GAP_ACC_WIDTH-1) begin
                        state <= S_GAP_WRITE;
                    end else begin
                        gap_div_count <= gap_div_count + 32'd1;
                    end
                end

                S_GAP_WRITE: begin
                    gap_int8_we <= 1'b1;
                    gap_int8_wa <= post_idx[GAP_INT8_AW-1:0];
                    gap_int8_wd <= sat_int32_to_int8($signed(gap_div_quotient));
                    if (post_idx == C2-1) begin
                        state <= S_FC_PREP;
                    end else begin
                        post_idx <= post_idx + 32'd1;
                        state    <= S_GAP_DIV_INIT;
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
                        best_val <= 32'sh80000000;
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
