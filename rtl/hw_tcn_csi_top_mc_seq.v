`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// hw_tcn_csi_top_mc_seq
// ---------------------
// Sequenced controller variant of hw_tcn_csi_top_mc. Replaces the behavioral
// nested-loop tasks with a top-level FSM that drives the existing BRAM-port
// engines (conv1d_engine_mc / depthwise_conv1d_engine_mc /
// pointwise_conv1d_engine_mc / gap_engine_mc / fc_engine_bram) one stage at a
// time. INT32 engine outputs flow through dedicated combinational requantize
// blocks and land as INT8 in bram_sp activation banks. Walker FSMs handle the
// post-engine residual/ReLU/requant steps between blocks.
//
// External contract matches hw_tcn_csi_top_mc: same parameters, same cfg
// targets, same start/done/output handshake.

module hw_tcn_csi_top_mc_seq #(
    parameter C_IN        = 90,
    parameter T_LEN       = 250,
    parameter STEM_C      = 32,
    parameter BLOCK1_C    = 32,
    parameter BLOCK2_C    = 48,
    parameter BLOCK3_C    = 64,
    parameter NUM_CLASSES = 7,
    parameter DATA_WIDTH  = `INT8_WIDTH,
    parameter ACC_WIDTH   = `INT32_WIDTH,
    parameter CFG_ADDR_WIDTH = 16
) (
    input  wire                              clk,
    input  wire                              rst,
    input  wire                              start,

    input  wire                              cfg_we,
    input  wire [4:0]                        cfg_target,
    input  wire [CFG_ADDR_WIDTH-1:0]         cfg_addr,
    input  wire signed [ACC_WIDTH-1:0]       cfg_wdata,

    output reg                               done,
    output reg                               output_valid,
    output reg  [2:0]                        class_out,
    output reg  signed [DATA_WIDTH-1:0]      logit0_out,
    output reg  signed [DATA_WIDTH-1:0]      logit1_out,
    output reg  signed [DATA_WIDTH-1:0]      logit2_out,
    output reg  signed [DATA_WIDTH-1:0]      logit3_out,
    output reg  signed [DATA_WIDTH-1:0]      logit4_out,
    output reg  signed [DATA_WIDTH-1:0]      logit5_out,
    output reg  signed [DATA_WIDTH-1:0]      logit6_out
);

    // ------------------------------------------------------------------
    // 1. Layer dimension constants
    // ------------------------------------------------------------------
    localparam INPUT_DEPTH   = C_IN * T_LEN;
    localparam STEM_W_DEPTH  = STEM_C * C_IN * 5;
    localparam STEM_B_DEPTH  = STEM_C;
    localparam STEM_ACT_DEPTH = STEM_C * T_LEN;

    localparam B1_DW_W_DEPTH = BLOCK1_C * 3;
    localparam B1_DW_B_DEPTH = BLOCK1_C;
    localparam B1_DW_ACT_DEPTH = BLOCK1_C * T_LEN;
    localparam B1_PW_W_DEPTH = BLOCK1_C * BLOCK1_C;
    localparam B1_PW_B_DEPTH = BLOCK1_C;
    localparam B1_PW_ACT_DEPTH = BLOCK1_C * T_LEN;
    localparam B1_RELU_ACT_DEPTH = BLOCK1_C * T_LEN;

    localparam B2_DW_W_DEPTH = BLOCK1_C * 3;
    localparam B2_DW_B_DEPTH = BLOCK1_C;
    localparam B2_DW_ACT_DEPTH = BLOCK1_C * T_LEN;
    localparam B2_PW_W_DEPTH = BLOCK2_C * BLOCK1_C;
    localparam B2_PW_B_DEPTH = BLOCK2_C;
    localparam B2_PW_ACT_DEPTH = BLOCK2_C * T_LEN;
    localparam B2_RELU_ACT_DEPTH = BLOCK2_C * T_LEN;

    localparam B3_DW_W_DEPTH = BLOCK2_C * 3;
    localparam B3_DW_B_DEPTH = BLOCK2_C;
    localparam B3_DW_ACT_DEPTH = BLOCK2_C * T_LEN;
    localparam B3_PW_W_DEPTH = BLOCK3_C * BLOCK2_C;
    localparam B3_PW_B_DEPTH = BLOCK3_C;
    localparam B3_PW_ACT_DEPTH = BLOCK3_C * T_LEN;
    localparam B3_RELU_ACT_DEPTH = BLOCK3_C * T_LEN;

    localparam GAP_ACT_DEPTH = BLOCK3_C;
    localparam FC_W_DEPTH    = NUM_CLASSES * BLOCK3_C;
    localparam FC_B_DEPTH    = NUM_CLASSES;
    localparam LOGITS_DEPTH  = NUM_CLASSES;

    // Address widths
    localparam INPUT_AW       = (INPUT_DEPTH       <= 1) ? 1 : $clog2(INPUT_DEPTH);
    localparam STEM_W_AW      = (STEM_W_DEPTH      <= 1) ? 1 : $clog2(STEM_W_DEPTH);
    localparam STEM_B_AW      = (STEM_B_DEPTH      <= 1) ? 1 : $clog2(STEM_B_DEPTH);
    localparam STEM_ACT_AW    = (STEM_ACT_DEPTH    <= 1) ? 1 : $clog2(STEM_ACT_DEPTH);
    localparam B1_DW_W_AW     = (B1_DW_W_DEPTH     <= 1) ? 1 : $clog2(B1_DW_W_DEPTH);
    localparam B1_DW_B_AW     = (B1_DW_B_DEPTH     <= 1) ? 1 : $clog2(B1_DW_B_DEPTH);
    localparam B1_DW_ACT_AW   = (B1_DW_ACT_DEPTH   <= 1) ? 1 : $clog2(B1_DW_ACT_DEPTH);
    localparam B1_PW_W_AW     = (B1_PW_W_DEPTH     <= 1) ? 1 : $clog2(B1_PW_W_DEPTH);
    localparam B1_PW_B_AW     = (B1_PW_B_DEPTH     <= 1) ? 1 : $clog2(B1_PW_B_DEPTH);
    localparam B1_PW_ACT_AW   = (B1_PW_ACT_DEPTH   <= 1) ? 1 : $clog2(B1_PW_ACT_DEPTH);
    localparam B1_RELU_ACT_AW = (B1_RELU_ACT_DEPTH <= 1) ? 1 : $clog2(B1_RELU_ACT_DEPTH);
    localparam B2_DW_W_AW     = (B2_DW_W_DEPTH     <= 1) ? 1 : $clog2(B2_DW_W_DEPTH);
    localparam B2_DW_B_AW     = (B2_DW_B_DEPTH     <= 1) ? 1 : $clog2(B2_DW_B_DEPTH);
    localparam B2_DW_ACT_AW   = (B2_DW_ACT_DEPTH   <= 1) ? 1 : $clog2(B2_DW_ACT_DEPTH);
    localparam B2_PW_W_AW     = (B2_PW_W_DEPTH     <= 1) ? 1 : $clog2(B2_PW_W_DEPTH);
    localparam B2_PW_B_AW     = (B2_PW_B_DEPTH     <= 1) ? 1 : $clog2(B2_PW_B_DEPTH);
    localparam B2_PW_ACT_AW   = (B2_PW_ACT_DEPTH   <= 1) ? 1 : $clog2(B2_PW_ACT_DEPTH);
    localparam B2_RELU_ACT_AW = (B2_RELU_ACT_DEPTH <= 1) ? 1 : $clog2(B2_RELU_ACT_DEPTH);
    localparam B3_DW_W_AW     = (B3_DW_W_DEPTH     <= 1) ? 1 : $clog2(B3_DW_W_DEPTH);
    localparam B3_DW_B_AW     = (B3_DW_B_DEPTH     <= 1) ? 1 : $clog2(B3_DW_B_DEPTH);
    localparam B3_DW_ACT_AW   = (B3_DW_ACT_DEPTH   <= 1) ? 1 : $clog2(B3_DW_ACT_DEPTH);
    localparam B3_PW_W_AW     = (B3_PW_W_DEPTH     <= 1) ? 1 : $clog2(B3_PW_W_DEPTH);
    localparam B3_PW_B_AW     = (B3_PW_B_DEPTH     <= 1) ? 1 : $clog2(B3_PW_B_DEPTH);
    localparam B3_PW_ACT_AW   = (B3_PW_ACT_DEPTH   <= 1) ? 1 : $clog2(B3_PW_ACT_DEPTH);
    localparam B3_RELU_ACT_AW = (B3_RELU_ACT_DEPTH <= 1) ? 1 : $clog2(B3_RELU_ACT_DEPTH);
    localparam GAP_ACT_AW     = (GAP_ACT_DEPTH     <= 1) ? 1 : $clog2(GAP_ACT_DEPTH);
    localparam FC_W_AW        = (FC_W_DEPTH        <= 1) ? 1 : $clog2(FC_W_DEPTH);
    localparam FC_B_AW        = (FC_B_DEPTH        <= 1) ? 1 : $clog2(FC_B_DEPTH);

    // ------------------------------------------------------------------
    // 2. CFG target encoding (matches hw_tcn_csi_top_mc)
    // ------------------------------------------------------------------
    localparam [4:0] CFG_INPUT     = 5'd0;
    localparam [4:0] CFG_STEM_W    = 5'd1;
    localparam [4:0] CFG_STEM_B    = 5'd2;
    localparam [4:0] CFG_B1_DW_W   = 5'd3;
    localparam [4:0] CFG_B1_DW_B   = 5'd4;
    localparam [4:0] CFG_B1_PW_W   = 5'd5;
    localparam [4:0] CFG_B1_PW_B   = 5'd6;
    localparam [4:0] CFG_B2_DW_W   = 5'd7;
    localparam [4:0] CFG_B2_DW_B   = 5'd8;
    localparam [4:0] CFG_B2_PW_W   = 5'd9;
    localparam [4:0] CFG_B2_PW_B   = 5'd10;
    localparam [4:0] CFG_B3_DW_W   = 5'd11;
    localparam [4:0] CFG_B3_DW_B   = 5'd12;
    localparam [4:0] CFG_B3_PW_W   = 5'd13;
    localparam [4:0] CFG_B3_PW_B   = 5'd14;
    localparam [4:0] CFG_FC_W      = 5'd15;
    localparam [4:0] CFG_FC_B      = 5'd16;
    localparam [4:0] CFG_REQUANT   = 5'd17;

    // ------------------------------------------------------------------
    // 3. Requantization register file (mirrors behavioral top)
    //    indices 0..13 carry (M, S) pairs for each requant boundary:
    //    0=stem, 1=b1_dw, 2=b1_pw, 3=b1_res_left, 4=b1_res_right,
    //    5=b1_relu, 6=b2_dw, 7=b2_pw, 8=b2_relu, 9=b3_dw, 10=b3_pw,
    //    11=b3_relu, 12=gap, 13=fc
    // ------------------------------------------------------------------
    reg signed [ACC_WIDTH-1:0] req_m [0:13];
    reg [7:0]                  req_s [0:13];
    integer rq_i;

    always @(posedge clk) begin
        if (rst) begin
            for (rq_i = 0; rq_i < 14; rq_i = rq_i + 1) begin
                req_m[rq_i] <= {ACC_WIDTH{1'b0}};
                req_s[rq_i] <= 8'd0;
            end
        end else if (cfg_we && (cfg_target == CFG_REQUANT)) begin
            if (cfg_addr[0] == 1'b0) begin
                req_m[cfg_addr[4:1]] <= cfg_wdata;
            end else begin
                req_s[cfg_addr[4:1]] <= cfg_wdata[7:0];
            end
        end
    end

    // ------------------------------------------------------------------
    // 4. CFG write decode helpers
    // ------------------------------------------------------------------
    wire cfg_w_input    = cfg_we && (cfg_target == CFG_INPUT);
    wire cfg_w_stem_w   = cfg_we && (cfg_target == CFG_STEM_W);
    wire cfg_w_stem_b   = cfg_we && (cfg_target == CFG_STEM_B);
    wire cfg_w_b1_dw_w  = cfg_we && (cfg_target == CFG_B1_DW_W);
    wire cfg_w_b1_dw_b  = cfg_we && (cfg_target == CFG_B1_DW_B);
    wire cfg_w_b1_pw_w  = cfg_we && (cfg_target == CFG_B1_PW_W);
    wire cfg_w_b1_pw_b  = cfg_we && (cfg_target == CFG_B1_PW_B);
    wire cfg_w_b2_dw_w  = cfg_we && (cfg_target == CFG_B2_DW_W);
    wire cfg_w_b2_dw_b  = cfg_we && (cfg_target == CFG_B2_DW_B);
    wire cfg_w_b2_pw_w  = cfg_we && (cfg_target == CFG_B2_PW_W);
    wire cfg_w_b2_pw_b  = cfg_we && (cfg_target == CFG_B2_PW_B);
    wire cfg_w_b3_dw_w  = cfg_we && (cfg_target == CFG_B3_DW_W);
    wire cfg_w_b3_dw_b  = cfg_we && (cfg_target == CFG_B3_DW_B);
    wire cfg_w_b3_pw_w  = cfg_we && (cfg_target == CFG_B3_PW_W);
    wire cfg_w_b3_pw_b  = cfg_we && (cfg_target == CFG_B3_PW_B);
    wire cfg_w_fc_w     = cfg_we && (cfg_target == CFG_FC_W);
    wire cfg_w_fc_b     = cfg_we && (cfg_target == CFG_FC_B);

    // ------------------------------------------------------------------
    // 5. Main controller FSM
    //    Sequenced layer execution. Each engine state pulses start, waits
    //    for engine done, then drops start to release engine back to IDLE.
    // ------------------------------------------------------------------
    localparam [4:0] S_IDLE      = 5'd0;
    localparam [4:0] S_STEM      = 5'd1;
    localparam [4:0] S_B1_DW     = 5'd2;
    localparam [4:0] S_B1_PW     = 5'd3;
    localparam [4:0] S_B1_WALK   = 5'd4;
    localparam [4:0] S_B2_DW     = 5'd5;
    localparam [4:0] S_B2_PW     = 5'd6;
    localparam [4:0] S_B2_WALK   = 5'd7;
    localparam [4:0] S_B3_DW     = 5'd8;
    localparam [4:0] S_B3_PW     = 5'd9;
    localparam [4:0] S_B3_WALK   = 5'd10;
    localparam [4:0] S_GAP       = 5'd11;
    localparam [4:0] S_FC        = 5'd12;
    localparam [4:0] S_ARGMAX    = 5'd13;
    localparam [4:0] S_DONE      = 5'd14;

    reg [4:0] state;
    reg [4:0] next_state;

    // Per-engine start strobes (FSM drives these)
    reg stem_start_r;
    reg b1_dw_start_r;
    reg b1_pw_start_r;
    reg b2_dw_start_r;
    reg b2_pw_start_r;
    reg b3_dw_start_r;
    reg b3_pw_start_r;
    reg gap_start_r;
    reg fc_start_r;

    // Engine done signals (declared here, driven by instances below)
    wire stem_done;
    wire b1_dw_done;
    wire b1_pw_done;
    wire b2_dw_done;
    wire b2_pw_done;
    wire b3_dw_done;
    wire b3_pw_done;
    wire gap_done;
    wire fc_done;

    // Walker done flags
    wire b1_walk_done;
    wire b2_walk_done;
    wire b3_walk_done;

    // Argmax done
    wire argmax_done;

    // Walker start strobes
    reg b1_walk_start;
    reg b2_walk_start;
    reg b3_walk_start;
    reg argmax_start;

    // ------------------------------------------------------------------
    // 6. BRAM storage banks (input, weights, biases, intermediate acts).
    //    cfg writes go to weight/bias/input banks; engine-driven requant
    //    writes go to act banks.
    // ------------------------------------------------------------------

    // Helpers: cfg write decode address/data per bank
    wire [INPUT_AW-1:0]    input_cfg_wa   = cfg_addr[INPUT_AW-1:0];
    wire signed [DATA_WIDTH-1:0] input_cfg_wd = cfg_wdata[DATA_WIDTH-1:0];

    wire [STEM_W_AW-1:0]   stem_w_cfg_wa  = cfg_addr[STEM_W_AW-1:0];
    wire signed [DATA_WIDTH-1:0] stem_w_cfg_wd = cfg_wdata[DATA_WIDTH-1:0];
    wire [STEM_B_AW-1:0]   stem_b_cfg_wa  = cfg_addr[STEM_B_AW-1:0];

    wire [B1_DW_W_AW-1:0]  b1_dw_w_cfg_wa = cfg_addr[B1_DW_W_AW-1:0];
    wire [B1_DW_B_AW-1:0]  b1_dw_b_cfg_wa = cfg_addr[B1_DW_B_AW-1:0];
    wire [B1_PW_W_AW-1:0]  b1_pw_w_cfg_wa = cfg_addr[B1_PW_W_AW-1:0];
    wire [B1_PW_B_AW-1:0]  b1_pw_b_cfg_wa = cfg_addr[B1_PW_B_AW-1:0];

    wire [B2_DW_W_AW-1:0]  b2_dw_w_cfg_wa = cfg_addr[B2_DW_W_AW-1:0];
    wire [B2_DW_B_AW-1:0]  b2_dw_b_cfg_wa = cfg_addr[B2_DW_B_AW-1:0];
    wire [B2_PW_W_AW-1:0]  b2_pw_w_cfg_wa = cfg_addr[B2_PW_W_AW-1:0];
    wire [B2_PW_B_AW-1:0]  b2_pw_b_cfg_wa = cfg_addr[B2_PW_B_AW-1:0];

    wire [B3_DW_W_AW-1:0]  b3_dw_w_cfg_wa = cfg_addr[B3_DW_W_AW-1:0];
    wire [B3_DW_B_AW-1:0]  b3_dw_b_cfg_wa = cfg_addr[B3_DW_B_AW-1:0];
    wire [B3_PW_W_AW-1:0]  b3_pw_w_cfg_wa = cfg_addr[B3_PW_W_AW-1:0];
    wire [B3_PW_B_AW-1:0]  b3_pw_b_cfg_wa = cfg_addr[B3_PW_B_AW-1:0];

    wire [FC_W_AW-1:0]     fc_w_cfg_wa    = cfg_addr[FC_W_AW-1:0];
    wire [FC_B_AW-1:0]     fc_b_cfg_wa    = cfg_addr[FC_B_AW-1:0];

    // Engine output buses (INT32 acc, write to dedicated requant→act path)
    // For each layer: out_wr_en, out_wr_addr, out_wr_data signals from engine
    // are wired into a combinational requantize and then to the act bram
    // write port.

    // -------------------- input_mem --------------------
    wire [INPUT_AW-1:0]            input_rd_addr;
    wire signed [DATA_WIDTH-1:0]   input_rd_data;
    bram_sp #(
        .DATA_WIDTH(DATA_WIDTH), .DEPTH(INPUT_DEPTH), .ADDR_WIDTH(INPUT_AW)
    ) u_input_mem (
        .clk(clk),
        .wr_en(cfg_w_input),
        .wr_addr(input_cfg_wa),
        .wr_data(input_cfg_wd),
        .rd_addr(input_rd_addr),
        .rd_data(input_rd_data)
    );

    // -------------------- stem weights/biases --------------------
    wire [STEM_W_AW-1:0]           stem_w_rd_addr;
    wire signed [DATA_WIDTH-1:0]   stem_w_rd_data;
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(STEM_W_DEPTH), .ADDR_WIDTH(STEM_W_AW)) u_stem_w_mem (
        .clk(clk), .wr_en(cfg_w_stem_w), .wr_addr(stem_w_cfg_wa), .wr_data(stem_w_cfg_wd),
        .rd_addr(stem_w_rd_addr), .rd_data(stem_w_rd_data)
    );

    wire [STEM_B_AW-1:0]           stem_b_rd_addr;
    wire signed [ACC_WIDTH-1:0]    stem_b_rd_data;
    bram_sp #(.DATA_WIDTH(ACC_WIDTH), .DEPTH(STEM_B_DEPTH), .ADDR_WIDTH(STEM_B_AW), .STYLE("distributed")) u_stem_b_mem (
        .clk(clk), .wr_en(cfg_w_stem_b), .wr_addr(stem_b_cfg_wa), .wr_data(cfg_wdata),
        .rd_addr(stem_b_rd_addr), .rd_data(stem_b_rd_data)
    );

    // -------------------- block1 weights/biases --------------------
    wire [B1_DW_W_AW-1:0]          b1_dw_w_rd_addr;
    wire signed [DATA_WIDTH-1:0]   b1_dw_w_rd_data;
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(B1_DW_W_DEPTH), .ADDR_WIDTH(B1_DW_W_AW), .STYLE("distributed")) u_b1_dw_w_mem (
        .clk(clk), .wr_en(cfg_w_b1_dw_w), .wr_addr(b1_dw_w_cfg_wa), .wr_data(cfg_wdata[DATA_WIDTH-1:0]),
        .rd_addr(b1_dw_w_rd_addr), .rd_data(b1_dw_w_rd_data)
    );

    wire [B1_DW_B_AW-1:0]          b1_dw_b_rd_addr;
    wire signed [ACC_WIDTH-1:0]    b1_dw_b_rd_data;
    bram_sp #(.DATA_WIDTH(ACC_WIDTH), .DEPTH(B1_DW_B_DEPTH), .ADDR_WIDTH(B1_DW_B_AW), .STYLE("distributed")) u_b1_dw_b_mem (
        .clk(clk), .wr_en(cfg_w_b1_dw_b), .wr_addr(b1_dw_b_cfg_wa), .wr_data(cfg_wdata),
        .rd_addr(b1_dw_b_rd_addr), .rd_data(b1_dw_b_rd_data)
    );

    wire [B1_PW_W_AW-1:0]          b1_pw_w_rd_addr;
    wire signed [DATA_WIDTH-1:0]   b1_pw_w_rd_data;
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(B1_PW_W_DEPTH), .ADDR_WIDTH(B1_PW_W_AW)) u_b1_pw_w_mem (
        .clk(clk), .wr_en(cfg_w_b1_pw_w), .wr_addr(b1_pw_w_cfg_wa), .wr_data(cfg_wdata[DATA_WIDTH-1:0]),
        .rd_addr(b1_pw_w_rd_addr), .rd_data(b1_pw_w_rd_data)
    );

    wire [B1_PW_B_AW-1:0]          b1_pw_b_rd_addr;
    wire signed [ACC_WIDTH-1:0]    b1_pw_b_rd_data;
    bram_sp #(.DATA_WIDTH(ACC_WIDTH), .DEPTH(B1_PW_B_DEPTH), .ADDR_WIDTH(B1_PW_B_AW), .STYLE("distributed")) u_b1_pw_b_mem (
        .clk(clk), .wr_en(cfg_w_b1_pw_b), .wr_addr(b1_pw_b_cfg_wa), .wr_data(cfg_wdata),
        .rd_addr(b1_pw_b_rd_addr), .rd_data(b1_pw_b_rd_data)
    );

    // -------------------- block2 weights/biases --------------------
    wire [B2_DW_W_AW-1:0]          b2_dw_w_rd_addr;
    wire signed [DATA_WIDTH-1:0]   b2_dw_w_rd_data;
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(B2_DW_W_DEPTH), .ADDR_WIDTH(B2_DW_W_AW), .STYLE("distributed")) u_b2_dw_w_mem (
        .clk(clk), .wr_en(cfg_w_b2_dw_w), .wr_addr(b2_dw_w_cfg_wa), .wr_data(cfg_wdata[DATA_WIDTH-1:0]),
        .rd_addr(b2_dw_w_rd_addr), .rd_data(b2_dw_w_rd_data)
    );

    wire [B2_DW_B_AW-1:0]          b2_dw_b_rd_addr;
    wire signed [ACC_WIDTH-1:0]    b2_dw_b_rd_data;
    bram_sp #(.DATA_WIDTH(ACC_WIDTH), .DEPTH(B2_DW_B_DEPTH), .ADDR_WIDTH(B2_DW_B_AW), .STYLE("distributed")) u_b2_dw_b_mem (
        .clk(clk), .wr_en(cfg_w_b2_dw_b), .wr_addr(b2_dw_b_cfg_wa), .wr_data(cfg_wdata),
        .rd_addr(b2_dw_b_rd_addr), .rd_data(b2_dw_b_rd_data)
    );

    wire [B2_PW_W_AW-1:0]          b2_pw_w_rd_addr;
    wire signed [DATA_WIDTH-1:0]   b2_pw_w_rd_data;
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(B2_PW_W_DEPTH), .ADDR_WIDTH(B2_PW_W_AW)) u_b2_pw_w_mem (
        .clk(clk), .wr_en(cfg_w_b2_pw_w), .wr_addr(b2_pw_w_cfg_wa), .wr_data(cfg_wdata[DATA_WIDTH-1:0]),
        .rd_addr(b2_pw_w_rd_addr), .rd_data(b2_pw_w_rd_data)
    );

    wire [B2_PW_B_AW-1:0]          b2_pw_b_rd_addr;
    wire signed [ACC_WIDTH-1:0]    b2_pw_b_rd_data;
    bram_sp #(.DATA_WIDTH(ACC_WIDTH), .DEPTH(B2_PW_B_DEPTH), .ADDR_WIDTH(B2_PW_B_AW), .STYLE("distributed")) u_b2_pw_b_mem (
        .clk(clk), .wr_en(cfg_w_b2_pw_b), .wr_addr(b2_pw_b_cfg_wa), .wr_data(cfg_wdata),
        .rd_addr(b2_pw_b_rd_addr), .rd_data(b2_pw_b_rd_data)
    );

    // -------------------- block3 weights/biases --------------------
    wire [B3_DW_W_AW-1:0]          b3_dw_w_rd_addr;
    wire signed [DATA_WIDTH-1:0]   b3_dw_w_rd_data;
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(B3_DW_W_DEPTH), .ADDR_WIDTH(B3_DW_W_AW), .STYLE("distributed")) u_b3_dw_w_mem (
        .clk(clk), .wr_en(cfg_w_b3_dw_w), .wr_addr(b3_dw_w_cfg_wa), .wr_data(cfg_wdata[DATA_WIDTH-1:0]),
        .rd_addr(b3_dw_w_rd_addr), .rd_data(b3_dw_w_rd_data)
    );

    wire [B3_DW_B_AW-1:0]          b3_dw_b_rd_addr;
    wire signed [ACC_WIDTH-1:0]    b3_dw_b_rd_data;
    bram_sp #(.DATA_WIDTH(ACC_WIDTH), .DEPTH(B3_DW_B_DEPTH), .ADDR_WIDTH(B3_DW_B_AW), .STYLE("distributed")) u_b3_dw_b_mem (
        .clk(clk), .wr_en(cfg_w_b3_dw_b), .wr_addr(b3_dw_b_cfg_wa), .wr_data(cfg_wdata),
        .rd_addr(b3_dw_b_rd_addr), .rd_data(b3_dw_b_rd_data)
    );

    wire [B3_PW_W_AW-1:0]          b3_pw_w_rd_addr;
    wire signed [DATA_WIDTH-1:0]   b3_pw_w_rd_data;
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(B3_PW_W_DEPTH), .ADDR_WIDTH(B3_PW_W_AW)) u_b3_pw_w_mem (
        .clk(clk), .wr_en(cfg_w_b3_pw_w), .wr_addr(b3_pw_w_cfg_wa), .wr_data(cfg_wdata[DATA_WIDTH-1:0]),
        .rd_addr(b3_pw_w_rd_addr), .rd_data(b3_pw_w_rd_data)
    );

    wire [B3_PW_B_AW-1:0]          b3_pw_b_rd_addr;
    wire signed [ACC_WIDTH-1:0]    b3_pw_b_rd_data;
    bram_sp #(.DATA_WIDTH(ACC_WIDTH), .DEPTH(B3_PW_B_DEPTH), .ADDR_WIDTH(B3_PW_B_AW), .STYLE("distributed")) u_b3_pw_b_mem (
        .clk(clk), .wr_en(cfg_w_b3_pw_b), .wr_addr(b3_pw_b_cfg_wa), .wr_data(cfg_wdata),
        .rd_addr(b3_pw_b_rd_addr), .rd_data(b3_pw_b_rd_data)
    );

    // -------------------- FC weights/biases --------------------
    wire [FC_W_AW-1:0]             fc_w_rd_addr;
    wire signed [DATA_WIDTH-1:0]   fc_w_rd_data;
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(FC_W_DEPTH), .ADDR_WIDTH(FC_W_AW), .STYLE("distributed")) u_fc_w_mem (
        .clk(clk), .wr_en(cfg_w_fc_w), .wr_addr(fc_w_cfg_wa), .wr_data(cfg_wdata[DATA_WIDTH-1:0]),
        .rd_addr(fc_w_rd_addr), .rd_data(fc_w_rd_data)
    );

    wire [FC_B_AW-1:0]             fc_b_rd_addr;
    wire signed [ACC_WIDTH-1:0]    fc_b_rd_data;
    bram_sp #(.DATA_WIDTH(ACC_WIDTH), .DEPTH(FC_B_DEPTH), .ADDR_WIDTH(FC_B_AW), .STYLE("distributed")) u_fc_b_mem (
        .clk(clk), .wr_en(cfg_w_fc_b), .wr_addr(fc_b_cfg_wa), .wr_data(cfg_wdata),
        .rd_addr(fc_b_rd_addr), .rd_data(fc_b_rd_data)
    );

    // ------------------------------------------------------------------
    // 7. Intermediate activation banks. Write port driven by the active
    //    engine's combinational requantize output (or by walker FSM for
    //    relu/residual outputs). Read port is muxed below.
    // ------------------------------------------------------------------

    // stem_act_mem (32x250 INT8). Written by stem engine via requant.
    // Read by: b1_dw engine (depthwise on stem output); b1 walker (right
    // branch of residual add).
    wire                           stem_act_we;
    wire [STEM_ACT_AW-1:0]         stem_act_wa;
    wire signed [DATA_WIDTH-1:0]   stem_act_wd;
    reg  [STEM_ACT_AW-1:0]         stem_act_rd_addr;
    wire signed [DATA_WIDTH-1:0]   stem_act_rd_data;
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(STEM_ACT_DEPTH), .ADDR_WIDTH(STEM_ACT_AW)) u_stem_act_mem (
        .clk(clk), .wr_en(stem_act_we), .wr_addr(stem_act_wa), .wr_data(stem_act_wd),
        .rd_addr(stem_act_rd_addr), .rd_data(stem_act_rd_data)
    );

    // b1_dw_act_mem (32x250 INT8). Written by b1_dw engine via requant.
    // Read by: b1_pw engine.
    wire                           b1_dw_act_we;
    wire [B1_DW_ACT_AW-1:0]        b1_dw_act_wa;
    wire signed [DATA_WIDTH-1:0]   b1_dw_act_wd;
    wire [B1_DW_ACT_AW-1:0]        b1_dw_act_rd_addr;
    wire signed [DATA_WIDTH-1:0]   b1_dw_act_rd_data;
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(B1_DW_ACT_DEPTH), .ADDR_WIDTH(B1_DW_ACT_AW)) u_b1_dw_act_mem (
        .clk(clk), .wr_en(b1_dw_act_we), .wr_addr(b1_dw_act_wa), .wr_data(b1_dw_act_wd),
        .rd_addr(b1_dw_act_rd_addr), .rd_data(b1_dw_act_rd_data)
    );

    // b1_pw_act_mem (32x250 INT8). Written by b1_pw engine.
    // Read by: b1 walker (left branch of residual add).
    wire                           b1_pw_act_we;
    wire [B1_PW_ACT_AW-1:0]        b1_pw_act_wa;
    wire signed [DATA_WIDTH-1:0]   b1_pw_act_wd;
    reg  [B1_PW_ACT_AW-1:0]        b1_pw_act_rd_addr;
    wire signed [DATA_WIDTH-1:0]   b1_pw_act_rd_data;
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(B1_PW_ACT_DEPTH), .ADDR_WIDTH(B1_PW_ACT_AW)) u_b1_pw_act_mem (
        .clk(clk), .wr_en(b1_pw_act_we), .wr_addr(b1_pw_act_wa), .wr_data(b1_pw_act_wd),
        .rd_addr(b1_pw_act_rd_addr), .rd_data(b1_pw_act_rd_data)
    );

    // b1_relu_act_mem (32x250 INT8). Written by b1 walker.
    // Read by: b2_dw engine.
    wire                           b1_relu_act_we;
    wire [B1_RELU_ACT_AW-1:0]      b1_relu_act_wa;
    wire signed [DATA_WIDTH-1:0]   b1_relu_act_wd;
    wire [B1_RELU_ACT_AW-1:0]      b1_relu_act_rd_addr;
    wire signed [DATA_WIDTH-1:0]   b1_relu_act_rd_data;
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(B1_RELU_ACT_DEPTH), .ADDR_WIDTH(B1_RELU_ACT_AW)) u_b1_relu_act_mem (
        .clk(clk), .wr_en(b1_relu_act_we), .wr_addr(b1_relu_act_wa), .wr_data(b1_relu_act_wd),
        .rd_addr(b1_relu_act_rd_addr), .rd_data(b1_relu_act_rd_data)
    );

    // ------------------------------------------------------------------
    // 7.b Ping-pong banks for the b2/b3 chain (BRAM-optimised).
    //     The sequenced FSM never co-reads any two of the b2/b3 activation
    //     banks, so the six original banks (b2/b3 dw/pw/relu act) collapse
    //     onto two ping-pong banks sized to the largest tensor in the
    //     chain (BLOCK3_C × T_LEN = B3_PW_ACT_DEPTH).
    //
    //     Bank ownership per FSM state:
    //
    //       pp_a   S_B2_DW    write  (b2_dw_act_*)
    //              S_B2_PW    read   (b2_dw_act_rd_*)
    //              S_B2_WALK  write  (b2_relu_act_*)
    //              S_B3_DW    read   (b2_relu_act_rd_*)
    //              S_B3_PW    write  (b3_pw_act_*)
    //              S_B3_WALK  read   (b3_pw_act_rd_*)
    //
    //       pp_b   S_B2_PW    write  (b2_pw_act_*)
    //              S_B2_WALK  read   (b2_pw_act_rd_*)
    //              S_B3_DW    write  (b3_dw_act_*)
    //              S_B3_PW    read   (b3_dw_act_rd_*)
    //              S_B3_WALK  write  (b3_relu_act_*)
    //              S_GAP      read   (b3_relu_act_rd_*)
    //
    //     Per-stage signal names are kept so engine instances in
    //     section 8 stay unchanged; they become net aliases of the
    //     underlying pp_a / pp_b ports through the muxes below.
    // ------------------------------------------------------------------
    localparam PP_DEPTH = B3_PW_ACT_DEPTH;
    localparam PP_AW    = B3_PW_ACT_AW;

    // Per-stage write/read signal nets (driven by engines / walkers).
    wire                           b2_dw_act_we;
    wire [B2_DW_ACT_AW-1:0]        b2_dw_act_wa;
    wire signed [DATA_WIDTH-1:0]   b2_dw_act_wd;
    wire [B2_DW_ACT_AW-1:0]        b2_dw_act_rd_addr;
    wire signed [DATA_WIDTH-1:0]   b2_dw_act_rd_data;

    wire                           b2_pw_act_we;
    wire [B2_PW_ACT_AW-1:0]        b2_pw_act_wa;
    wire signed [DATA_WIDTH-1:0]   b2_pw_act_wd;
    wire [B2_PW_ACT_AW-1:0]        b2_pw_act_rd_addr;
    wire signed [DATA_WIDTH-1:0]   b2_pw_act_rd_data;

    wire                           b2_relu_act_we;
    wire [B2_RELU_ACT_AW-1:0]      b2_relu_act_wa;
    wire signed [DATA_WIDTH-1:0]   b2_relu_act_wd;
    wire [B2_RELU_ACT_AW-1:0]      b2_relu_act_rd_addr;
    wire signed [DATA_WIDTH-1:0]   b2_relu_act_rd_data;

    wire                           b3_dw_act_we;
    wire [B3_DW_ACT_AW-1:0]        b3_dw_act_wa;
    wire signed [DATA_WIDTH-1:0]   b3_dw_act_wd;
    wire [B3_DW_ACT_AW-1:0]        b3_dw_act_rd_addr;
    wire signed [DATA_WIDTH-1:0]   b3_dw_act_rd_data;

    wire                           b3_pw_act_we;
    wire [B3_PW_ACT_AW-1:0]        b3_pw_act_wa;
    wire signed [DATA_WIDTH-1:0]   b3_pw_act_wd;
    wire [B3_PW_ACT_AW-1:0]        b3_pw_act_rd_addr;
    wire signed [DATA_WIDTH-1:0]   b3_pw_act_rd_data;

    wire                           b3_relu_act_we;
    wire [B3_RELU_ACT_AW-1:0]      b3_relu_act_wa;
    wire signed [DATA_WIDTH-1:0]   b3_relu_act_wd;
    wire [B3_RELU_ACT_AW-1:0]      b3_relu_act_rd_addr;
    wire signed [DATA_WIDTH-1:0]   b3_relu_act_rd_data;

    // pp_a: shared 64×T_LEN INT8 storage.
    wire                           pp_a_we;
    wire [PP_AW-1:0]               pp_a_wa;
    wire signed [DATA_WIDTH-1:0]   pp_a_wd;
    wire [PP_AW-1:0]               pp_a_rd_addr;
    wire signed [DATA_WIDTH-1:0]   pp_a_rd_data;
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(PP_DEPTH), .ADDR_WIDTH(PP_AW)) u_pp_a (
        .clk(clk), .wr_en(pp_a_we), .wr_addr(pp_a_wa), .wr_data(pp_a_wd),
        .rd_addr(pp_a_rd_addr), .rd_data(pp_a_rd_data)
    );

    // pp_b: shared 64×T_LEN INT8 storage.
    wire                           pp_b_we;
    wire [PP_AW-1:0]               pp_b_wa;
    wire signed [DATA_WIDTH-1:0]   pp_b_wd;
    wire [PP_AW-1:0]               pp_b_rd_addr;
    wire signed [DATA_WIDTH-1:0]   pp_b_rd_data;
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(PP_DEPTH), .ADDR_WIDTH(PP_AW)) u_pp_b (
        .clk(clk), .wr_en(pp_b_we), .wr_addr(pp_b_wa), .wr_data(pp_b_wd),
        .rd_addr(pp_b_rd_addr), .rd_data(pp_b_rd_data)
    );

    // Read-data aliasing: only one consumer is active per state, so the
    // shared net never produces contention.
    assign b2_dw_act_rd_data   = pp_a_rd_data;
    assign b2_relu_act_rd_data = pp_a_rd_data;
    assign b3_pw_act_rd_data   = pp_a_rd_data;
    assign b2_pw_act_rd_data   = pp_b_rd_data;
    assign b3_dw_act_rd_data   = pp_b_rd_data;
    assign b3_relu_act_rd_data = pp_b_rd_data;

    // pp_a write-port mux.
    assign pp_a_we = (state == S_B2_DW)   ? b2_dw_act_we
                   : (state == S_B2_WALK) ? b2_relu_act_we
                   : (state == S_B3_PW)   ? b3_pw_act_we
                   :                        1'b0;
    assign pp_a_wa = (state == S_B2_DW)   ? {{(PP_AW-B2_DW_ACT_AW){1'b0}}, b2_dw_act_wa}
                   : (state == S_B2_WALK) ? b2_relu_act_wa
                   : (state == S_B3_PW)   ? b3_pw_act_wa
                   :                        {PP_AW{1'b0}};
    assign pp_a_wd = (state == S_B2_DW)   ? b2_dw_act_wd
                   : (state == S_B2_WALK) ? b2_relu_act_wd
                   : (state == S_B3_PW)   ? b3_pw_act_wd
                   :                        {DATA_WIDTH{1'b0}};

    // pp_b write-port mux.
    assign pp_b_we = (state == S_B2_PW)   ? b2_pw_act_we
                   : (state == S_B3_DW)   ? b3_dw_act_we
                   : (state == S_B3_WALK) ? b3_relu_act_we
                   :                        1'b0;
    assign pp_b_wa = (state == S_B2_PW)   ? b2_pw_act_wa
                   : (state == S_B3_DW)   ? b3_dw_act_wa
                   : (state == S_B3_WALK) ? b3_relu_act_wa
                   :                        {PP_AW{1'b0}};
    assign pp_b_wd = (state == S_B2_PW)   ? b2_pw_act_wd
                   : (state == S_B3_DW)   ? b3_dw_act_wd
                   : (state == S_B3_WALK) ? b3_relu_act_wd
                   :                        {DATA_WIDTH{1'b0}};

    // pp_a read-addr mux.
    assign pp_a_rd_addr =
          (state == S_B2_PW)   ? {{(PP_AW-B2_DW_ACT_AW){1'b0}}, b2_dw_act_rd_addr}
        : (state == S_B3_DW)   ? b2_relu_act_rd_addr
        : (state == S_B3_WALK) ? b3_pw_act_rd_addr
        :                        {PP_AW{1'b0}};

    // pp_b read-addr mux.
    assign pp_b_rd_addr =
          (state == S_B2_WALK) ? b2_pw_act_rd_addr
        : (state == S_B3_PW)   ? b3_dw_act_rd_addr
        : (state == S_GAP)     ? b3_relu_act_rd_addr
        :                        {PP_AW{1'b0}};

    // gap_act_mem (64 INT8). Written by gap requant. Read by fc engine.
    wire                           gap_act_we;
    wire [GAP_ACT_AW-1:0]          gap_act_wa;
    wire signed [DATA_WIDTH-1:0]   gap_act_wd;
    wire [GAP_ACT_AW-1:0]          gap_act_rd_addr;
    wire signed [DATA_WIDTH-1:0]   gap_act_rd_data;
    bram_sp #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(GAP_ACT_DEPTH), .ADDR_WIDTH(GAP_ACT_AW), .STYLE("distributed")) u_gap_act_mem (
        .clk(clk), .wr_en(gap_act_we), .wr_addr(gap_act_wa), .wr_data(gap_act_wd),
        .rd_addr(gap_act_rd_addr), .rd_data(gap_act_rd_data)
    );

    // ------------------------------------------------------------------
    // 8. Engine instances. Each engine has a dedicated combinational
    //    requantize on its INT32 write port that lands the result in the
    //    next-stage INT8 activation bank.
    // ------------------------------------------------------------------

    // ----- stem (general Conv1D, K=5, PAD=2) -----
    wire                       stem_busy;
    wire                       stem_out_wr_en;
    wire [STEM_ACT_AW-1:0]     stem_out_wr_addr;
    wire signed [ACC_WIDTH-1:0] stem_out_wr_data;
    conv1d_engine_mc #(
        .C_IN(C_IN), .C_OUT(STEM_C), .T_LEN(T_LEN), .K(5), .PAD(2),
        .STRIDE(1), .DATA_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)
    ) u_stem (
        .clk(clk), .rst(rst), .start(stem_start_r),
        .busy(stem_busy), .done(stem_done),
        .act_rd_addr(input_rd_addr), .act_rd_data(input_rd_data),
        .weight_rd_addr(stem_w_rd_addr), .weight_rd_data(stem_w_rd_data),
        .bias_rd_addr(stem_b_rd_addr), .bias_rd_data(stem_b_rd_data),
        .out_wr_en(stem_out_wr_en),
        .out_wr_addr(stem_out_wr_addr),
        .out_wr_data(stem_out_wr_data)
    );

    // Combinational requantize for stem output
    wire signed [DATA_WIDTH-1:0] stem_req_y;
    requantize #(.ROUND(1)) u_stem_req (
        .acc_in(stem_out_wr_data),
        .multiplier(req_m[0]),
        .shift(req_s[0]),
        .y_out(stem_req_y)
    );
    // Apply ReLU at stem output (mirrors behavioral top: stem has ReLU
    // baked in before storing to stem_act).
    wire signed [DATA_WIDTH-1:0] stem_act_writeback =
        (stem_req_y[DATA_WIDTH-1]) ? {DATA_WIDTH{1'b0}} : stem_req_y;
    assign stem_act_we = stem_out_wr_en;
    assign stem_act_wa = stem_out_wr_addr;
    assign stem_act_wd = stem_act_writeback;

    // ----- b1_dw (depthwise on stem_act, K=3, dilation=1) -----
    // b1_dw reads from stem_act_mem during its run. We mux stem_act_rd_addr
    // below.
    wire                       b1_dw_busy;
    wire [STEM_ACT_AW-1:0]     b1_dw_act_rd_addr_w;
    wire                       b1_dw_out_wr_en;
    wire [B1_DW_ACT_AW-1:0]    b1_dw_out_wr_addr;
    wire signed [ACC_WIDTH-1:0] b1_dw_out_wr_data;
    depthwise_conv1d_engine_mc #(
        .C(BLOCK1_C), .T_LEN(T_LEN), .K(3), .DILATION(1),
        .DATA_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)
    ) u_b1_dw (
        .clk(clk), .rst(rst), .start(b1_dw_start_r),
        .busy(b1_dw_busy), .done(b1_dw_done),
        .act_rd_addr(b1_dw_act_rd_addr_w), .act_rd_data(stem_act_rd_data),
        .weight_rd_addr(b1_dw_w_rd_addr), .weight_rd_data(b1_dw_w_rd_data),
        .bias_rd_addr(b1_dw_b_rd_addr), .bias_rd_data(b1_dw_b_rd_data),
        .out_wr_en(b1_dw_out_wr_en),
        .out_wr_addr(b1_dw_out_wr_addr),
        .out_wr_data(b1_dw_out_wr_data)
    );
    wire signed [DATA_WIDTH-1:0] b1_dw_req_y;
    requantize #(.ROUND(1)) u_b1_dw_req (
        .acc_in(b1_dw_out_wr_data),
        .multiplier(req_m[1]),
        .shift(req_s[1]),
        .y_out(b1_dw_req_y)
    );
    assign b1_dw_act_we = b1_dw_out_wr_en;
    assign b1_dw_act_wa = b1_dw_out_wr_addr;
    assign b1_dw_act_wd = b1_dw_req_y;

    // ----- b1_pw (pointwise on b1_dw_act, C_IN=32, C_OUT=32) -----
    wire                       b1_pw_busy;
    wire                       b1_pw_out_wr_en;
    wire [B1_PW_ACT_AW-1:0]    b1_pw_out_wr_addr;
    wire signed [ACC_WIDTH-1:0] b1_pw_out_wr_data;
    pointwise_conv1d_engine_mc #(
        .C_IN(BLOCK1_C), .C_OUT(BLOCK1_C), .T_LEN(T_LEN),
        .DATA_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)
    ) u_b1_pw (
        .clk(clk), .rst(rst), .start(b1_pw_start_r),
        .busy(b1_pw_busy), .done(b1_pw_done),
        .act_rd_addr(b1_dw_act_rd_addr), .act_rd_data(b1_dw_act_rd_data),
        .weight_rd_addr(b1_pw_w_rd_addr), .weight_rd_data(b1_pw_w_rd_data),
        .bias_rd_addr(b1_pw_b_rd_addr), .bias_rd_data(b1_pw_b_rd_data),
        .out_wr_en(b1_pw_out_wr_en),
        .out_wr_addr(b1_pw_out_wr_addr),
        .out_wr_data(b1_pw_out_wr_data)
    );
    wire signed [DATA_WIDTH-1:0] b1_pw_req_y;
    requantize #(.ROUND(1)) u_b1_pw_req (
        .acc_in(b1_pw_out_wr_data),
        .multiplier(req_m[2]),
        .shift(req_s[2]),
        .y_out(b1_pw_req_y)
    );
    assign b1_pw_act_we = b1_pw_out_wr_en;
    assign b1_pw_act_wa = b1_pw_out_wr_addr;
    assign b1_pw_act_wd = b1_pw_req_y;

    // ----- b2_dw (depthwise on b1_relu_act, K=3, dilation=2) -----
    wire                       b2_dw_busy;
    wire                       b2_dw_out_wr_en;
    wire [B2_DW_ACT_AW-1:0]    b2_dw_out_wr_addr;
    wire signed [ACC_WIDTH-1:0] b2_dw_out_wr_data;
    depthwise_conv1d_engine_mc #(
        .C(BLOCK1_C), .T_LEN(T_LEN), .K(3), .DILATION(2),
        .DATA_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)
    ) u_b2_dw (
        .clk(clk), .rst(rst), .start(b2_dw_start_r),
        .busy(b2_dw_busy), .done(b2_dw_done),
        .act_rd_addr(b1_relu_act_rd_addr), .act_rd_data(b1_relu_act_rd_data),
        .weight_rd_addr(b2_dw_w_rd_addr), .weight_rd_data(b2_dw_w_rd_data),
        .bias_rd_addr(b2_dw_b_rd_addr), .bias_rd_data(b2_dw_b_rd_data),
        .out_wr_en(b2_dw_out_wr_en),
        .out_wr_addr(b2_dw_out_wr_addr),
        .out_wr_data(b2_dw_out_wr_data)
    );
    wire signed [DATA_WIDTH-1:0] b2_dw_req_y;
    requantize #(.ROUND(1)) u_b2_dw_req (
        .acc_in(b2_dw_out_wr_data),
        .multiplier(req_m[6]),
        .shift(req_s[6]),
        .y_out(b2_dw_req_y)
    );
    assign b2_dw_act_we = b2_dw_out_wr_en;
    assign b2_dw_act_wa = b2_dw_out_wr_addr;
    assign b2_dw_act_wd = b2_dw_req_y;

    // ----- b2_pw (pointwise on b2_dw_act, C_IN=32, C_OUT=48) -----
    wire                       b2_pw_busy;
    wire                       b2_pw_out_wr_en;
    wire [B2_PW_ACT_AW-1:0]    b2_pw_out_wr_addr;
    wire signed [ACC_WIDTH-1:0] b2_pw_out_wr_data;
    pointwise_conv1d_engine_mc #(
        .C_IN(BLOCK1_C), .C_OUT(BLOCK2_C), .T_LEN(T_LEN),
        .DATA_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)
    ) u_b2_pw (
        .clk(clk), .rst(rst), .start(b2_pw_start_r),
        .busy(b2_pw_busy), .done(b2_pw_done),
        .act_rd_addr(b2_dw_act_rd_addr), .act_rd_data(b2_dw_act_rd_data),
        .weight_rd_addr(b2_pw_w_rd_addr), .weight_rd_data(b2_pw_w_rd_data),
        .bias_rd_addr(b2_pw_b_rd_addr), .bias_rd_data(b2_pw_b_rd_data),
        .out_wr_en(b2_pw_out_wr_en),
        .out_wr_addr(b2_pw_out_wr_addr),
        .out_wr_data(b2_pw_out_wr_data)
    );
    wire signed [DATA_WIDTH-1:0] b2_pw_req_y;
    requantize #(.ROUND(1)) u_b2_pw_req (
        .acc_in(b2_pw_out_wr_data),
        .multiplier(req_m[7]),
        .shift(req_s[7]),
        .y_out(b2_pw_req_y)
    );
    assign b2_pw_act_we = b2_pw_out_wr_en;
    assign b2_pw_act_wa = b2_pw_out_wr_addr;
    assign b2_pw_act_wd = b2_pw_req_y;

    // ----- b3_dw (depthwise on b2_relu_act, K=3, dilation=4, C=48) -----
    wire                       b3_dw_busy;
    wire                       b3_dw_out_wr_en;
    wire [B3_DW_ACT_AW-1:0]    b3_dw_out_wr_addr;
    wire signed [ACC_WIDTH-1:0] b3_dw_out_wr_data;
    depthwise_conv1d_engine_mc #(
        .C(BLOCK2_C), .T_LEN(T_LEN), .K(3), .DILATION(4),
        .DATA_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)
    ) u_b3_dw (
        .clk(clk), .rst(rst), .start(b3_dw_start_r),
        .busy(b3_dw_busy), .done(b3_dw_done),
        .act_rd_addr(b2_relu_act_rd_addr), .act_rd_data(b2_relu_act_rd_data),
        .weight_rd_addr(b3_dw_w_rd_addr), .weight_rd_data(b3_dw_w_rd_data),
        .bias_rd_addr(b3_dw_b_rd_addr), .bias_rd_data(b3_dw_b_rd_data),
        .out_wr_en(b3_dw_out_wr_en),
        .out_wr_addr(b3_dw_out_wr_addr),
        .out_wr_data(b3_dw_out_wr_data)
    );
    wire signed [DATA_WIDTH-1:0] b3_dw_req_y;
    requantize #(.ROUND(1)) u_b3_dw_req (
        .acc_in(b3_dw_out_wr_data),
        .multiplier(req_m[9]),
        .shift(req_s[9]),
        .y_out(b3_dw_req_y)
    );
    assign b3_dw_act_we = b3_dw_out_wr_en;
    assign b3_dw_act_wa = b3_dw_out_wr_addr;
    assign b3_dw_act_wd = b3_dw_req_y;

    // ----- b3_pw (pointwise on b3_dw_act, C_IN=48, C_OUT=64) -----
    wire                       b3_pw_busy;
    wire                       b3_pw_out_wr_en;
    wire [B3_PW_ACT_AW-1:0]    b3_pw_out_wr_addr;
    wire signed [ACC_WIDTH-1:0] b3_pw_out_wr_data;
    pointwise_conv1d_engine_mc #(
        .C_IN(BLOCK2_C), .C_OUT(BLOCK3_C), .T_LEN(T_LEN),
        .DATA_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)
    ) u_b3_pw (
        .clk(clk), .rst(rst), .start(b3_pw_start_r),
        .busy(b3_pw_busy), .done(b3_pw_done),
        .act_rd_addr(b3_dw_act_rd_addr), .act_rd_data(b3_dw_act_rd_data),
        .weight_rd_addr(b3_pw_w_rd_addr), .weight_rd_data(b3_pw_w_rd_data),
        .bias_rd_addr(b3_pw_b_rd_addr), .bias_rd_data(b3_pw_b_rd_data),
        .out_wr_en(b3_pw_out_wr_en),
        .out_wr_addr(b3_pw_out_wr_addr),
        .out_wr_data(b3_pw_out_wr_data)
    );
    wire signed [DATA_WIDTH-1:0] b3_pw_req_y;
    requantize #(.ROUND(1)) u_b3_pw_req (
        .acc_in(b3_pw_out_wr_data),
        .multiplier(req_m[10]),
        .shift(req_s[10]),
        .y_out(b3_pw_req_y)
    );
    assign b3_pw_act_we = b3_pw_out_wr_en;
    assign b3_pw_act_wa = b3_pw_out_wr_addr;
    assign b3_pw_act_wd = b3_pw_req_y;

    // ----- gap (inline sum-only FSM) on b3_relu_act -----
    // Python golden uses sum (not sum/T_LEN) followed by requant with
    // M/S calibrated to include the 1/T_LEN factor. gap_engine_mc divides
    // internally and would land an off-by-T result, so we replace it
    // with a small inline accumulator that matches the behavioral top.
    reg [3:0]                  gap_state;
    reg [$clog2(BLOCK3_C+1)-1:0] gap_ch;
    reg [$clog2(T_LEN+1)-1:0]    gap_t;
    reg signed [ACC_WIDTH-1:0] gap_acc;
    reg [B3_RELU_ACT_AW-1:0]   gap_rd_addr_r;
    reg                        gap_done_r;
    assign gap_done = gap_done_r;

    localparam GS_IDLE  = 4'd0;
    localparam GS_ISSUE = 4'd1;
    localparam GS_WAIT  = 4'd2;
    localparam GS_ACC   = 4'd3;
    localparam GS_WRITE = 4'd4;
    localparam GS_DONE  = 4'd5;

    assign b3_relu_act_rd_addr = gap_rd_addr_r;

    wire signed [ACC_WIDTH-1:0] gap_act_ext =
        {{(ACC_WIDTH-DATA_WIDTH){b3_relu_act_rd_data[DATA_WIDTH-1]}}, b3_relu_act_rd_data};

    wire signed [DATA_WIDTH-1:0] gap_req_y;
    requantize #(.ROUND(1)) u_gap_req (
        .acc_in(gap_acc),
        .multiplier(req_m[12]),
        .shift(req_s[12]),
        .y_out(gap_req_y)
    );

    reg                        gap_act_we_r;
    reg [GAP_ACT_AW-1:0]       gap_act_wa_r;
    reg signed [DATA_WIDTH-1:0] gap_act_wd_r;
    assign gap_act_we = gap_act_we_r;
    assign gap_act_wa = gap_act_wa_r;
    assign gap_act_wd = gap_act_wd_r;

    always @(posedge clk) begin
        if (rst) begin
            gap_state <= GS_IDLE;
            gap_ch    <= 0;
            gap_t     <= 0;
            gap_acc   <= {ACC_WIDTH{1'b0}};
            gap_rd_addr_r <= {B3_RELU_ACT_AW{1'b0}};
            gap_done_r <= 1'b0;
            gap_act_we_r <= 1'b0;
            gap_act_wa_r <= 0;
            gap_act_wd_r <= 0;
        end else begin
            gap_act_we_r <= 1'b0;
            gap_done_r <= 1'b0;
            case (gap_state)
                GS_IDLE: begin
                    if (gap_start_r) begin
                        gap_ch    <= 0;
                        gap_t     <= 0;
                        gap_acc   <= {ACC_WIDTH{1'b0}};
                        gap_state <= GS_ISSUE;
                    end
                end
                GS_ISSUE: begin
                    gap_rd_addr_r <= (gap_ch * T_LEN) + gap_t;
                    gap_state     <= GS_WAIT;
                end
                GS_WAIT: begin
                    gap_state <= GS_ACC;
                end
                GS_ACC: begin
                    gap_acc <= gap_acc + gap_act_ext;
                    if (gap_t == T_LEN-1) begin
                        gap_state <= GS_WRITE;
                    end else begin
                        gap_t     <= gap_t + 1'b1;
                        gap_state <= GS_ISSUE;
                    end
                end
                GS_WRITE: begin
                    gap_act_we_r <= 1'b1;
                    gap_act_wa_r <= gap_ch[GAP_ACT_AW-1:0];
                    gap_act_wd_r <= gap_req_y;
                    gap_t   <= 0;
                    gap_acc <= {ACC_WIDTH{1'b0}};
                    if (gap_ch == BLOCK3_C-1) begin
                        gap_state <= GS_DONE;
                    end else begin
                        gap_ch    <= gap_ch + 1'b1;
                        gap_state <= GS_ISSUE;
                    end
                end
                GS_DONE: begin
                    gap_done_r <= 1'b1;
                    if (!gap_start_r) begin
                        gap_state <= GS_IDLE;
                    end
                end
                default: gap_state <= GS_IDLE;
            endcase
        end
    end

    // ----- fc (NUM_CLASSES classes) on gap_act -----
    wire                       fc_out_wr_en;
    wire [$clog2(NUM_CLASSES)-1:0] fc_out_wr_addr;
    wire signed [ACC_WIDTH-1:0] fc_out_wr_data;
    fc_engine_bram #(
        .IN_FEATURES(BLOCK3_C), .OUT_FEATURES(NUM_CLASSES),
        .DATA_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)
    ) u_fc (
        .clk(clk), .rst(rst), .start(fc_start_r), .done(fc_done),
        .input_rd_addr(gap_act_rd_addr), .input_rd_data(gap_act_rd_data),
        .weight_rd_addr(fc_w_rd_addr), .weight_rd_data(fc_w_rd_data),
        .bias_rd_addr(fc_b_rd_addr), .bias_rd_data(fc_b_rd_data),
        .out_wr_en(fc_out_wr_en),
        .out_wr_addr(fc_out_wr_addr),
        .out_wr_data(fc_out_wr_data)
    );
    wire signed [DATA_WIDTH-1:0] fc_req_y;
    requantize #(.ROUND(1)) u_fc_req (
        .acc_in(fc_out_wr_data),
        .multiplier(req_m[13]),
        .shift(req_s[13]),
        .y_out(fc_req_y)
    );

    // ------------------------------------------------------------------
    // 9. Logit storage (7 INT8 regs written by FC requant)
    // ------------------------------------------------------------------
    reg signed [DATA_WIDTH-1:0] logit_reg [0:NUM_CLASSES-1];
    integer lg_i;

    always @(posedge clk) begin
        if (rst) begin
            for (lg_i = 0; lg_i < NUM_CLASSES; lg_i = lg_i + 1) begin
                logit_reg[lg_i] <= {DATA_WIDTH{1'b0}};
            end
        end else if (fc_out_wr_en) begin
            logit_reg[fc_out_wr_addr] <= fc_req_y;
        end
    end

    // ------------------------------------------------------------------
    // 10. Stem-act read mux: b1_dw consumes it during B1_DW, b1 walker
    //     consumes it during B1_WALK (right branch of residual).
    // ------------------------------------------------------------------
    // b1_walker drives stem_act_rd_addr_walk; b1_dw drives via its own
    // act_rd_addr port (b1_dw_act_rd_addr_w).
    wire [STEM_ACT_AW-1:0] b1_walk_stem_rd_addr;

    always @(*) begin
        case (state)
            S_B1_DW:   stem_act_rd_addr = b1_dw_act_rd_addr_w;
            S_B1_WALK: stem_act_rd_addr = b1_walk_stem_rd_addr;
            default:   stem_act_rd_addr = {STEM_ACT_AW{1'b0}};
        endcase
    end

    // b1_pw_act_mem read: b1_walker (left branch of residual)
    wire [B1_PW_ACT_AW-1:0] b1_walk_pw_rd_addr;
    always @(*) begin
        b1_pw_act_rd_addr = b1_walk_pw_rd_addr;
    end

    // ------------------------------------------------------------------
    // 11. Walker FSM for block1 residual + ReLU + requant
    //     Iterates over (ch=0..BLOCK1_C-1, t=0..T_LEN-1). Each cycle:
    //       cycle N:   issue rd_addr (ch*T+t) to b1_pw_act and stem_act
    //       cycle N+1: data appears; combinational residual + relu +
    //                  requant → write b1_relu_act
    //     Throughput: 1 write every 2 cycles (issue/wait pair).
    //     Total cycles: ~16000 for block1.
    // ------------------------------------------------------------------
    localparam B1_WALK_TOTAL = BLOCK1_C * T_LEN;
    localparam B1_WALK_AW    = (B1_WALK_TOTAL <= 1) ? 1 : $clog2(B1_WALK_TOTAL);

    reg [2:0] b1_walk_state;
    reg [B1_WALK_AW-1:0] b1_walk_addr;
    reg [B1_WALK_AW-1:0] b1_walk_wr_addr;

    localparam BW_IDLE   = 3'd0;
    localparam BW_ISSUE  = 3'd1;
    localparam BW_WAIT   = 3'd2;
    localparam BW_WRITE  = 3'd3;
    localparam BW_DONE_S = 3'd4;
    // BW_WAIT2: extra idle cycle after BW_WAIT so the b1_res_int8_r register
    // (round 2 cost-down) settles before ReLU + 2nd requant feed the walker
    // write-data sample in BW_WRITE.
    localparam BW_WAIT2  = 3'd5;

    assign b1_walk_stem_rd_addr = b1_walk_addr[STEM_ACT_AW-1:0];
    assign b1_walk_pw_rd_addr   = b1_walk_addr[B1_PW_ACT_AW-1:0];

    // Combinational residual: b1_pw (left) + stem_act (right) → INT8
    wire signed [DATA_WIDTH-1:0] b1_res_int8;
    // PIPELINE(1) registers the two requant paths inside the residual block.
    // The b1 walker FSM already has a BW_WAIT idle cycle between read-addr
    // issue and write-data sample, which absorbs the new 1-cycle latency
    // without any handshake change.
    residual_add_requant_int8 #(.ROUND(1), .PIPELINE(1)) u_b1_res (
        .clk(clk),
        .left_in(b1_pw_act_rd_data),
        .right_in(stem_act_rd_data),
        .left_multiplier(req_m[3]),
        .left_shift(req_s[3]),
        .right_multiplier(req_m[4]),
        .right_shift(req_s[4]),
        .y_out(b1_res_int8)
    );
    // Round 2 cost-down: register b1_res_int8 before ReLU+2nd requant.
    // Cuts the CARRY4(sum/sat) + DSP(2nd requant) + CARRY4(sat) chain in
    // BW_WRITE into two segments; b1 walker FSM adds BW_WAIT2 to absorb
    // the extra 1-cycle latency.
    reg signed [DATA_WIDTH-1:0] b1_res_int8_r;
    always @(posedge clk) begin
        if (rst) b1_res_int8_r <= {DATA_WIDTH{1'b0}};
        else     b1_res_int8_r <= b1_res_int8;
    end
    // ReLU on registered residual output
    wire signed [DATA_WIDTH-1:0] b1_res_relu_int8 =
        b1_res_int8_r[DATA_WIDTH-1] ? {DATA_WIDTH{1'b0}} : b1_res_int8_r;
    // Requant after ReLU using (M[5], S[5])
    wire signed [ACC_WIDTH-1:0] b1_relu_acc_ext =
        {{(ACC_WIDTH-DATA_WIDTH){b1_res_relu_int8[DATA_WIDTH-1]}}, b1_res_relu_int8};
    wire signed [DATA_WIDTH-1:0] b1_relu_req_y;
    requantize #(.ROUND(1)) u_b1_relu_req (
        .acc_in(b1_relu_acc_ext),
        .multiplier(req_m[5]),
        .shift(req_s[5]),
        .y_out(b1_relu_req_y)
    );

    reg b1_walk_we_r;
    reg [B1_RELU_ACT_AW-1:0] b1_walk_wa_r;
    reg signed [DATA_WIDTH-1:0] b1_walk_wd_r;
    assign b1_relu_act_we = b1_walk_we_r;
    assign b1_relu_act_wa = b1_walk_wa_r;
    assign b1_relu_act_wd = b1_walk_wd_r;

    reg b1_walk_done_r;
    assign b1_walk_done = b1_walk_done_r;

    always @(posedge clk) begin
        if (rst) begin
            b1_walk_state <= BW_IDLE;
            b1_walk_addr  <= 0;
            b1_walk_wr_addr <= 0;
            b1_walk_we_r  <= 1'b0;
            b1_walk_wa_r  <= 0;
            b1_walk_wd_r  <= 0;
            b1_walk_done_r <= 1'b0;
        end else begin
            b1_walk_we_r <= 1'b0;
            b1_walk_done_r <= 1'b0;
            case (b1_walk_state)
                BW_IDLE: begin
                    if (b1_walk_start) begin
                        b1_walk_addr  <= 0;
                        b1_walk_state <= BW_ISSUE;
                    end
                end
                BW_ISSUE: begin
                    // Address asserted by combinational mux this cycle
                    b1_walk_wr_addr <= b1_walk_addr;
                    b1_walk_state   <= BW_WAIT;
                end
                BW_WAIT: begin
                    // residual_add_requant_int8 PIPELINE(1) reg samples here;
                    // CARRY4(sum) + INT8 sat propagates next cycle.
                    b1_walk_state <= BW_WAIT2;
                end
                BW_WAIT2: begin
                    // b1_res_int8_r samples here; ReLU + 2nd requant
                    // propagate combinationally in BW_WRITE.
                    b1_walk_state <= BW_WRITE;
                end
                BW_WRITE: begin
                    b1_walk_we_r <= 1'b1;
                    b1_walk_wa_r <= b1_walk_wr_addr[B1_RELU_ACT_AW-1:0];
                    b1_walk_wd_r <= b1_relu_req_y;
                    if (b1_walk_addr == (B1_WALK_TOTAL-1)) begin
                        b1_walk_state <= BW_DONE_S;
                    end else begin
                        b1_walk_addr  <= b1_walk_addr + 1'b1;
                        b1_walk_state <= BW_ISSUE;
                    end
                end
                BW_DONE_S: begin
                    b1_walk_done_r <= 1'b1;
                    if (!b1_walk_start) begin
                        b1_walk_state <= BW_IDLE;
                    end
                end
                default: b1_walk_state <= BW_IDLE;
            endcase
        end
    end

    // ------------------------------------------------------------------
    // 12. Walker FSM for block2 (ReLU + requant on b2_pw_act → b2_relu_act)
    //     Same issue/wait/wait2/write pattern as block1 walker but single
    //     source bank. The read-data register cuts BRAM -> requant -> wd.
    // ------------------------------------------------------------------
    localparam B2_WALK_TOTAL = BLOCK2_C * T_LEN;
    localparam B2_WALK_AW    = (B2_WALK_TOTAL <= 1) ? 1 : $clog2(B2_WALK_TOTAL);

    reg [2:0] b2_walk_state;
    reg [B2_WALK_AW-1:0] b2_walk_addr;
    reg [B2_WALK_AW-1:0] b2_walk_wr_addr;

    assign b2_pw_act_rd_addr = b2_walk_addr[B2_PW_ACT_AW-1:0];

    // Round 3: register activation read data before ReLU + requant.
    reg signed [DATA_WIDTH-1:0] b2_pw_act_rd_data_r;
    always @(posedge clk) begin
        if (rst) b2_pw_act_rd_data_r <= {DATA_WIDTH{1'b0}};
        else     b2_pw_act_rd_data_r <= b2_pw_act_rd_data;
    end

    wire signed [DATA_WIDTH-1:0] b2_relu_int8 =
        b2_pw_act_rd_data_r[DATA_WIDTH-1] ? {DATA_WIDTH{1'b0}} : b2_pw_act_rd_data_r;
    wire signed [ACC_WIDTH-1:0] b2_relu_acc_ext =
        {{(ACC_WIDTH-DATA_WIDTH){b2_relu_int8[DATA_WIDTH-1]}}, b2_relu_int8};
    wire signed [DATA_WIDTH-1:0] b2_relu_req_y;
    requantize #(.ROUND(1)) u_b2_relu_req (
        .acc_in(b2_relu_acc_ext),
        .multiplier(req_m[8]),
        .shift(req_s[8]),
        .y_out(b2_relu_req_y)
    );

    reg b2_walk_we_r;
    reg [B2_RELU_ACT_AW-1:0] b2_walk_wa_r;
    reg signed [DATA_WIDTH-1:0] b2_walk_wd_r;
    assign b2_relu_act_we = b2_walk_we_r;
    assign b2_relu_act_wa = b2_walk_wa_r;
    assign b2_relu_act_wd = b2_walk_wd_r;

    reg b2_walk_done_r;
    assign b2_walk_done = b2_walk_done_r;

    always @(posedge clk) begin
        if (rst) begin
            b2_walk_state <= BW_IDLE;
            b2_walk_addr  <= 0;
            b2_walk_wr_addr <= 0;
            b2_walk_we_r  <= 1'b0;
            b2_walk_wa_r  <= 0;
            b2_walk_wd_r  <= 0;
            b2_walk_done_r <= 1'b0;
        end else begin
            b2_walk_we_r <= 1'b0;
            b2_walk_done_r <= 1'b0;
            case (b2_walk_state)
                BW_IDLE: begin
                    if (b2_walk_start) begin
                        b2_walk_addr  <= 0;
                        b2_walk_state <= BW_ISSUE;
                    end
                end
                BW_ISSUE: begin
                    b2_walk_wr_addr <= b2_walk_addr;
                    b2_walk_state   <= BW_WAIT;
                end
                BW_WAIT: begin
                    b2_walk_state <= BW_WAIT2;
                end
                BW_WAIT2: begin
                    b2_walk_state <= BW_WRITE;
                end
                BW_WRITE: begin
                    b2_walk_we_r <= 1'b1;
                    b2_walk_wa_r <= b2_walk_wr_addr[B2_RELU_ACT_AW-1:0];
                    b2_walk_wd_r <= b2_relu_req_y;
                    if (b2_walk_addr == (B2_WALK_TOTAL-1)) begin
                        b2_walk_state <= BW_DONE_S;
                    end else begin
                        b2_walk_addr  <= b2_walk_addr + 1'b1;
                        b2_walk_state <= BW_ISSUE;
                    end
                end
                BW_DONE_S: begin
                    b2_walk_done_r <= 1'b1;
                    if (!b2_walk_start) begin
                        b2_walk_state <= BW_IDLE;
                    end
                end
                default: b2_walk_state <= BW_IDLE;
            endcase
        end
    end

    // ------------------------------------------------------------------
    // 13. Walker FSM for block3 (ReLU + requant on b3_pw_act → b3_relu_act)
    // ------------------------------------------------------------------
    localparam B3_WALK_TOTAL = BLOCK3_C * T_LEN;
    localparam B3_WALK_AW    = (B3_WALK_TOTAL <= 1) ? 1 : $clog2(B3_WALK_TOTAL);

    reg [2:0] b3_walk_state;
    reg [B3_WALK_AW-1:0] b3_walk_addr;
    reg [B3_WALK_AW-1:0] b3_walk_wr_addr;

    assign b3_pw_act_rd_addr = b3_walk_addr[B3_PW_ACT_AW-1:0];

    // Round 3: register activation read data before ReLU + requant.
    reg signed [DATA_WIDTH-1:0] b3_pw_act_rd_data_r;
    always @(posedge clk) begin
        if (rst) b3_pw_act_rd_data_r <= {DATA_WIDTH{1'b0}};
        else     b3_pw_act_rd_data_r <= b3_pw_act_rd_data;
    end

    wire signed [DATA_WIDTH-1:0] b3_relu_int8 =
        b3_pw_act_rd_data_r[DATA_WIDTH-1] ? {DATA_WIDTH{1'b0}} : b3_pw_act_rd_data_r;
    wire signed [ACC_WIDTH-1:0] b3_relu_acc_ext =
        {{(ACC_WIDTH-DATA_WIDTH){b3_relu_int8[DATA_WIDTH-1]}}, b3_relu_int8};
    wire signed [DATA_WIDTH-1:0] b3_relu_req_y;
    requantize #(.ROUND(1)) u_b3_relu_req (
        .acc_in(b3_relu_acc_ext),
        .multiplier(req_m[11]),
        .shift(req_s[11]),
        .y_out(b3_relu_req_y)
    );

    reg b3_walk_we_r;
    reg [B3_RELU_ACT_AW-1:0] b3_walk_wa_r;
    reg signed [DATA_WIDTH-1:0] b3_walk_wd_r;
    assign b3_relu_act_we = b3_walk_we_r;
    assign b3_relu_act_wa = b3_walk_wa_r;
    assign b3_relu_act_wd = b3_walk_wd_r;

    reg b3_walk_done_r;
    assign b3_walk_done = b3_walk_done_r;

    always @(posedge clk) begin
        if (rst) begin
            b3_walk_state <= BW_IDLE;
            b3_walk_addr  <= 0;
            b3_walk_wr_addr <= 0;
            b3_walk_we_r  <= 1'b0;
            b3_walk_wa_r  <= 0;
            b3_walk_wd_r  <= 0;
            b3_walk_done_r <= 1'b0;
        end else begin
            b3_walk_we_r <= 1'b0;
            b3_walk_done_r <= 1'b0;
            case (b3_walk_state)
                BW_IDLE: begin
                    if (b3_walk_start) begin
                        b3_walk_addr  <= 0;
                        b3_walk_state <= BW_ISSUE;
                    end
                end
                BW_ISSUE: begin
                    b3_walk_wr_addr <= b3_walk_addr;
                    b3_walk_state   <= BW_WAIT;
                end
                BW_WAIT: begin
                    b3_walk_state <= BW_WAIT2;
                end
                BW_WAIT2: begin
                    b3_walk_state <= BW_WRITE;
                end
                BW_WRITE: begin
                    b3_walk_we_r <= 1'b1;
                    b3_walk_wa_r <= b3_walk_wr_addr[B3_RELU_ACT_AW-1:0];
                    b3_walk_wd_r <= b3_relu_req_y;
                    if (b3_walk_addr == (B3_WALK_TOTAL-1)) begin
                        b3_walk_state <= BW_DONE_S;
                    end else begin
                        b3_walk_addr  <= b3_walk_addr + 1'b1;
                        b3_walk_state <= BW_ISSUE;
                    end
                end
                BW_DONE_S: begin
                    b3_walk_done_r <= 1'b1;
                    if (!b3_walk_start) begin
                        b3_walk_state <= BW_IDLE;
                    end
                end
                default: b3_walk_state <= BW_IDLE;
            endcase
        end
    end

    // ------------------------------------------------------------------
    // 14. Argmax FSM: scan logit_reg[0..NUM_CLASSES-1] → best_idx
    // ------------------------------------------------------------------
    reg [2:0] am_state;
    reg [3:0] am_idx;
    reg signed [DATA_WIDTH-1:0] am_best_val;
    reg [2:0] am_best_idx;
    reg am_done_r;
    assign argmax_done = am_done_r;

    localparam AM_IDLE = 3'd0;
    localparam AM_INIT = 3'd1;
    localparam AM_SCAN = 3'd2;
    localparam AM_DONE_S = 3'd3;

    always @(posedge clk) begin
        if (rst) begin
            am_state <= AM_IDLE;
            am_idx <= 4'd0;
            am_best_val <= {DATA_WIDTH{1'b0}};
            am_best_idx <= 3'd0;
            am_done_r <= 1'b0;
        end else begin
            am_done_r <= 1'b0;
            case (am_state)
                AM_IDLE: begin
                    if (argmax_start) begin
                        am_state <= AM_INIT;
                    end
                end
                AM_INIT: begin
                    am_best_val <= logit_reg[0];
                    am_best_idx <= 3'd0;
                    am_idx <= 4'd1;
                    am_state <= AM_SCAN;
                end
                AM_SCAN: begin
                    if (am_idx < NUM_CLASSES) begin
                        if (logit_reg[am_idx[2:0]] > am_best_val) begin
                            am_best_val <= logit_reg[am_idx[2:0]];
                            am_best_idx <= am_idx[2:0];
                        end
                        am_idx <= am_idx + 4'd1;
                    end else begin
                        am_state <= AM_DONE_S;
                    end
                end
                AM_DONE_S: begin
                    am_done_r <= 1'b1;
                    if (!argmax_start) begin
                        am_state <= AM_IDLE;
                    end
                end
                default: am_state <= AM_IDLE;
            endcase
        end
    end

    // ------------------------------------------------------------------
    // 15. Top-level controller FSM
    // ------------------------------------------------------------------
    always @(*) begin
        next_state = state;
        case (state)
            S_IDLE:     if (start) next_state = S_STEM;
            S_STEM:     if (stem_done)   next_state = S_B1_DW;
            S_B1_DW:    if (b1_dw_done)  next_state = S_B1_PW;
            S_B1_PW:    if (b1_pw_done)  next_state = S_B1_WALK;
            S_B1_WALK:  if (b1_walk_done) next_state = S_B2_DW;
            S_B2_DW:    if (b2_dw_done)  next_state = S_B2_PW;
            S_B2_PW:    if (b2_pw_done)  next_state = S_B2_WALK;
            S_B2_WALK:  if (b2_walk_done) next_state = S_B3_DW;
            S_B3_DW:    if (b3_dw_done)  next_state = S_B3_PW;
            S_B3_PW:    if (b3_pw_done)  next_state = S_B3_WALK;
            S_B3_WALK:  if (b3_walk_done) next_state = S_GAP;
            S_GAP:      if (gap_done)    next_state = S_FC;
            S_FC:       if (fc_done)     next_state = S_ARGMAX;
            S_ARGMAX:   if (argmax_done) next_state = S_DONE;
            S_DONE:     if (!start)      next_state = S_IDLE;
            default:    next_state = S_IDLE;
        endcase
    end

    always @(posedge clk) begin
        if (rst) begin
            state <= S_IDLE;
        end else begin
            state <= next_state;
        end
    end

    // Engine start strobes: assert HIGH while in the matching state,
    // until the matching done is seen. Drop start on transition out.
    always @(posedge clk) begin
        if (rst) begin
            stem_start_r <= 1'b0;
            b1_dw_start_r <= 1'b0;
            b1_pw_start_r <= 1'b0;
            b2_dw_start_r <= 1'b0;
            b2_pw_start_r <= 1'b0;
            b3_dw_start_r <= 1'b0;
            b3_pw_start_r <= 1'b0;
            gap_start_r <= 1'b0;
            fc_start_r  <= 1'b0;
            b1_walk_start <= 1'b0;
            b2_walk_start <= 1'b0;
            b3_walk_start <= 1'b0;
            argmax_start <= 1'b0;
        end else begin
            stem_start_r   <= (next_state == S_STEM)    && !stem_done;
            b1_dw_start_r  <= (next_state == S_B1_DW)   && !b1_dw_done;
            b1_pw_start_r  <= (next_state == S_B1_PW)   && !b1_pw_done;
            b2_dw_start_r  <= (next_state == S_B2_DW)   && !b2_dw_done;
            b2_pw_start_r  <= (next_state == S_B2_PW)   && !b2_pw_done;
            b3_dw_start_r  <= (next_state == S_B3_DW)   && !b3_dw_done;
            b3_pw_start_r  <= (next_state == S_B3_PW)   && !b3_pw_done;
            gap_start_r    <= (next_state == S_GAP)     && !gap_done;
            fc_start_r     <= (next_state == S_FC)      && !fc_done;
            b1_walk_start  <= (next_state == S_B1_WALK) && !b1_walk_done;
            b2_walk_start  <= (next_state == S_B2_WALK) && !b2_walk_done;
            b3_walk_start  <= (next_state == S_B3_WALK) && !b3_walk_done;
            argmax_start   <= (next_state == S_ARGMAX)  && !argmax_done;
        end
    end

    // ------------------------------------------------------------------
    // 16. Output handshake
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            done <= 1'b0;
            output_valid <= 1'b0;
            class_out <= 3'd0;
            logit0_out <= {DATA_WIDTH{1'b0}};
            logit1_out <= {DATA_WIDTH{1'b0}};
            logit2_out <= {DATA_WIDTH{1'b0}};
            logit3_out <= {DATA_WIDTH{1'b0}};
            logit4_out <= {DATA_WIDTH{1'b0}};
            logit5_out <= {DATA_WIDTH{1'b0}};
            logit6_out <= {DATA_WIDTH{1'b0}};
        end else begin
            if (state == S_DONE) begin
                done <= 1'b1;
                output_valid <= 1'b1;
                class_out <= am_best_idx;
                logit0_out <= logit_reg[0];
                logit1_out <= logit_reg[1];
                logit2_out <= logit_reg[2];
                logit3_out <= logit_reg[3];
                logit4_out <= logit_reg[4];
                logit5_out <= logit_reg[5];
                logit6_out <= logit_reg[6];
            end else if (state == S_IDLE) begin
                done <= 1'b0;
                output_valid <= 1'b0;
            end
        end
    end

endmodule
