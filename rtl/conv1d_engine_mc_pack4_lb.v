`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// conv1d_engine_mc_pack4_lb
// -------------------------
// Four-lane Conv1D engine with an on-the-fly line/window buffer for Conv1.
//
// The engine keeps only the current time window in registers:
//   window_buf[tap_idx] where tap_idx = in_ch * K + k
//
// For each output time t it fills that window from the scalar activation BRAM,
// inserting zeros for padding. It then creates the current 4-lane activation
// pack directly from window_buf while reading a packed 4-lane weight word.
// This avoids materializing the full im2col/tap-packed activation tensor in
// BRAM.

module conv1d_engine_mc_pack4_lb #(
    parameter C_IN        = 2,
    parameter C_OUT       = 4,
    parameter T_LEN       = 16,
    parameter K           = 3,
    parameter PAD         = 1,
    parameter STRIDE      = 1,
    parameter LANES       = 4,
    parameter DATA_WIDTH  = `INT8_WIDTH,
    parameter ACC_WIDTH   = `INT32_WIDTH,
    parameter TOTAL_TAPS  = C_IN * K,
    parameter TAP_GROUPS  = (TOTAL_TAPS + LANES - 1) / LANES,
    parameter ACT_DEPTH   = C_IN * T_LEN,
    parameter W_PACK_DEPTH = C_OUT * TAP_GROUPS,
    parameter B_DEPTH     = C_OUT,
    parameter OUT_DEPTH   = C_OUT * T_LEN,
    parameter ACT_ADDR_W  = (ACT_DEPTH    <= 1) ? 1 : $clog2(ACT_DEPTH),
    parameter W_PACK_AW   = (W_PACK_DEPTH <= 1) ? 1 : $clog2(W_PACK_DEPTH),
    parameter B_ADDR_W    = (B_DEPTH      <= 1) ? 1 : $clog2(B_DEPTH),
    parameter OUT_ADDR_W  = (OUT_DEPTH    <= 1) ? 1 : $clog2(OUT_DEPTH)
) (
    input  wire                              clk,
    input  wire                              rst,
    input  wire                              start,
    output wire                              busy,
    output reg                               done,

    output reg  [ACT_ADDR_W-1:0]             act_rd_addr,
    input  wire signed [DATA_WIDTH-1:0]      act_rd_data,
    output reg  [W_PACK_AW-1:0]              weight_pack_rd_addr,
    input  wire [LANES*DATA_WIDTH-1:0]       weight_pack_rd_data,
    output reg  [B_ADDR_W-1:0]               bias_rd_addr,
    input  wire signed [ACC_WIDTH-1:0]       bias_rd_data,

    output reg                               out_wr_en,
    output reg  [OUT_ADDR_W-1:0]             out_wr_addr,
    output reg signed [ACC_WIDTH-1:0]        out_wr_data
);

    localparam STATE_IDLE       = 4'd0;
    localparam STATE_FILL_RUN   = 4'd1;
    localparam STATE_BIAS_ISSUE = 4'd2;
    localparam STATE_BIAS_WAIT  = 4'd3;
    localparam STATE_BIAS_LATCH = 4'd4;
    localparam STATE_GROUP_RUN  = 4'd5;
    localparam STATE_ELEM_WRITE = 4'd6;
    localparam STATE_DONE       = 4'd7;

    localparam GROUP_AW = (TAP_GROUPS <= 1) ? 1 : $clog2(TAP_GROUPS);
    localparam TAP_AW   = (TOTAL_TAPS <= 1) ? 1 : $clog2(TOTAL_TAPS);

    reg [3:0]  state;
    reg [31:0] out_ch;
    reg [31:0] t_idx;
    reg [31:0] fill_in_ch;
    reg [31:0] fill_k;
    reg [31:0] fill_issue_count;
    reg [31:0] fill_consume_count;
    reg [31:0] issue_group;
    reg [31:0] consume_group;
    reg signed [ACC_WIDTH-1:0] acc;

    reg signed [DATA_WIDTH-1:0] window_buf [0:TOTAL_TAPS-1];

    reg        fill_valid_s0;
    reg        fill_valid_s1;
    reg        fill_in_t_valid_s0;
    reg        fill_in_t_valid_s1;
    reg [31:0] fill_tap_idx_s0;
    reg [31:0] fill_tap_idx_s1;

    reg             pipe_valid_s0;
    reg             pipe_valid_s1;
    reg [GROUP_AW-1:0] pipe_group_s0;
    reg [GROUP_AW-1:0] pipe_group_s1;
    reg [TAP_AW-1:0]   pipe_tap_base_s0;
    reg [TAP_AW-1:0]   pipe_tap_base_s1;
    reg [LANES-1:0] pipe_mask_s0;
    reg [LANES-1:0] pipe_mask_s1;

    reg                             mac_in_valid;
    reg  [LANES*DATA_WIDTH-1:0]     mac_act_pack;
    reg  [LANES*DATA_WIDTH-1:0]     mac_weight_pack;
    reg  [LANES-1:0]                mac_valid_mask;
    wire                            mac_out_valid;

    reg signed [31:0] in_t_w;
    reg signed [31:0] act_addr_calc;
    reg               in_t_valid_calc;

    wire signed [ACC_WIDTH-1:0] mac_sum;
    wire signed [ACC_WIDTH-1:0] mac_acc_unused;
    wire [LANES-1:0]            issue_mask;
    wire [TAP_AW-1:0]           issue_tap_base;

    assign busy = (state != STATE_IDLE) && (state != STATE_DONE);
    assign issue_mask = lane_mask(issue_group);
    assign issue_tap_base = (issue_group * LANES);

    mac4_int8 #(
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH),
        .LANES(LANES),
        .PIPELINE(1)
    ) u_mac4 (
        .clk(clk),
        .rst(rst),
        .in_valid(mac_in_valid),
        .acc_in({ACC_WIDTH{1'b0}}),
        .act_pack(mac_act_pack),
        .weight_pack(mac_weight_pack),
        .valid_mask(mac_valid_mask),
        .mac_sum(mac_sum),
        .acc_out(mac_acc_unused),
        .out_valid(mac_out_valid)
    );

    function automatic [LANES-1:0] lane_mask;
        input [31:0] group_idx;
        integer lane;
        integer tap_idx;
        begin
            lane_mask = {LANES{1'b0}};
            for (lane = 0; lane < LANES; lane = lane + 1) begin
                tap_idx = (group_idx * LANES) + lane;
                if (tap_idx < TOTAL_TAPS) begin
                    lane_mask[lane] = 1'b1;
                end
            end
        end
    endfunction

    function automatic [LANES*DATA_WIDTH-1:0] build_act_pack;
        input [TAP_AW-1:0]   tap_base;
        input [LANES-1:0]    valid_mask;
        integer lane;
        integer tap_idx;
        begin
            build_act_pack = {(LANES*DATA_WIDTH){1'b0}};
            for (lane = 0; lane < LANES; lane = lane + 1) begin
                tap_idx = tap_base + lane;
                if (valid_mask[lane]) begin
                    build_act_pack[lane*DATA_WIDTH +: DATA_WIDTH] = window_buf[tap_idx];
                end
            end
        end
    endfunction

    always @(*) begin
        in_t_w = $signed({1'b0, t_idx[30:0]}) * STRIDE
                 + $signed({1'b0, fill_k[30:0]})
                 - PAD;
        in_t_valid_calc = (in_t_w >= 0) && (in_t_w < T_LEN);
        act_addr_calc = ($signed({1'b0, fill_in_ch[30:0]}) * T_LEN) + in_t_w;
    end

    integer clear_idx;

    always @(posedge clk) begin
        if (rst) begin
            state               <= STATE_IDLE;
            done                <= 1'b0;
            out_ch              <= 32'd0;
            t_idx               <= 32'd0;
            fill_in_ch          <= 32'd0;
            fill_k              <= 32'd0;
            fill_issue_count    <= 32'd0;
            fill_consume_count  <= 32'd0;
            issue_group         <= 32'd0;
            consume_group       <= 32'd0;
            acc                 <= {ACC_WIDTH{1'b0}};
            fill_valid_s0       <= 1'b0;
            fill_valid_s1       <= 1'b0;
            fill_in_t_valid_s0  <= 1'b0;
            fill_in_t_valid_s1  <= 1'b0;
            fill_tap_idx_s0     <= 32'd0;
            fill_tap_idx_s1     <= 32'd0;
            pipe_valid_s0       <= 1'b0;
            pipe_valid_s1       <= 1'b0;
            pipe_group_s0       <= {GROUP_AW{1'b0}};
            pipe_group_s1       <= {GROUP_AW{1'b0}};
            pipe_tap_base_s0    <= {TAP_AW{1'b0}};
            pipe_tap_base_s1    <= {TAP_AW{1'b0}};
            pipe_mask_s0        <= {LANES{1'b0}};
            pipe_mask_s1        <= {LANES{1'b0}};
            mac_in_valid        <= 1'b0;
            mac_act_pack        <= {(LANES*DATA_WIDTH){1'b0}};
            mac_weight_pack     <= {(LANES*DATA_WIDTH){1'b0}};
            mac_valid_mask      <= {LANES{1'b0}};
            act_rd_addr         <= {ACT_ADDR_W{1'b0}};
            weight_pack_rd_addr <= {W_PACK_AW{1'b0}};
            bias_rd_addr        <= {B_ADDR_W{1'b0}};
            out_wr_en           <= 1'b0;
            out_wr_addr         <= {OUT_ADDR_W{1'b0}};
            out_wr_data         <= {ACC_WIDTH{1'b0}};
            for (clear_idx = 0; clear_idx < TOTAL_TAPS; clear_idx = clear_idx + 1) begin
                window_buf[clear_idx] <= {DATA_WIDTH{1'b0}};
            end
        end else begin
            out_wr_en <= 1'b0;

            case (state)
                STATE_IDLE: begin
                    done <= 1'b0;
                    if (start) begin
                        out_ch             <= 32'd0;
                        t_idx              <= 32'd0;
                        fill_in_ch         <= 32'd0;
                        fill_k             <= 32'd0;
                        fill_issue_count   <= 32'd0;
                        fill_consume_count <= 32'd0;
                        fill_valid_s0      <= 1'b0;
                        fill_valid_s1      <= 1'b0;
                        fill_in_t_valid_s0 <= 1'b0;
                        fill_in_t_valid_s1 <= 1'b0;
                        pipe_valid_s0      <= 1'b0;
                        pipe_valid_s1      <= 1'b0;
                        mac_in_valid       <= 1'b0;
                        state              <= STATE_FILL_RUN;
                    end
                end

                STATE_FILL_RUN: begin
                    if (fill_valid_s1) begin
                        fill_consume_count <= fill_consume_count + 32'd1;
                        if (fill_in_t_valid_s1) begin
                            window_buf[fill_tap_idx_s1] <= act_rd_data;
                        end else begin
                            window_buf[fill_tap_idx_s1] <= {DATA_WIDTH{1'b0}};
                        end
                        if (fill_consume_count == TOTAL_TAPS-1) begin
                            out_ch <= 32'd0;
                            state  <= STATE_BIAS_ISSUE;
                        end
                    end

                    fill_valid_s1      <= fill_valid_s0;
                    fill_in_t_valid_s1 <= fill_in_t_valid_s0;
                    fill_tap_idx_s1    <= fill_tap_idx_s0;
                    if (fill_issue_count < TOTAL_TAPS) begin
                        if (in_t_valid_calc) begin
                            act_rd_addr <= act_addr_calc[ACT_ADDR_W-1:0];
                        end else begin
                            act_rd_addr <= {ACT_ADDR_W{1'b0}};
                        end
                        fill_valid_s0      <= 1'b1;
                        fill_in_t_valid_s0 <= in_t_valid_calc;
                        fill_tap_idx_s0    <= fill_issue_count;
                        fill_issue_count   <= fill_issue_count + 32'd1;

                        if (fill_k == K-1) begin
                            fill_k <= 32'd0;
                            if (fill_in_ch != C_IN-1) begin
                                fill_in_ch <= fill_in_ch + 32'd1;
                            end
                        end else begin
                            fill_k <= fill_k + 32'd1;
                        end
                    end else begin
                        fill_valid_s0      <= 1'b0;
                        fill_in_t_valid_s0 <= 1'b0;
                    end
                end

                STATE_BIAS_ISSUE: begin
                    bias_rd_addr <= out_ch[B_ADDR_W-1:0];
                    state        <= STATE_BIAS_WAIT;
                end

                STATE_BIAS_WAIT: begin
                    state <= STATE_BIAS_LATCH;
                end

                STATE_BIAS_LATCH: begin
                    acc           <= bias_rd_data;
                    issue_group   <= 32'd0;
                    consume_group <= 32'd0;
                    pipe_valid_s0 <= 1'b0;
                    pipe_valid_s1 <= 1'b0;
                    pipe_group_s0 <= {GROUP_AW{1'b0}};
                    pipe_group_s1 <= {GROUP_AW{1'b0}};
                    pipe_tap_base_s0 <= {TAP_AW{1'b0}};
                    pipe_tap_base_s1 <= {TAP_AW{1'b0}};
                    pipe_mask_s0  <= {LANES{1'b0}};
                    pipe_mask_s1  <= {LANES{1'b0}};
                    mac_in_valid  <= 1'b0;
                    mac_act_pack  <= {(LANES*DATA_WIDTH){1'b0}};
                    mac_weight_pack <= {(LANES*DATA_WIDTH){1'b0}};
                    mac_valid_mask <= {LANES{1'b0}};
                    state         <= STATE_GROUP_RUN;
                end

                STATE_GROUP_RUN: begin
                    if (mac_out_valid) begin
                        acc <= acc + mac_sum;
                        consume_group <= consume_group + 32'd1;
                        if (consume_group == TAP_GROUPS-1) begin
                            state <= STATE_ELEM_WRITE;
                        end
                    end

                    mac_in_valid <= pipe_valid_s1;
                    if (pipe_valid_s1) begin
                        mac_act_pack    <= build_act_pack(pipe_tap_base_s1, pipe_mask_s1);
                        mac_weight_pack <= weight_pack_rd_data;
                        mac_valid_mask  <= pipe_mask_s1;
                    end else begin
                        mac_act_pack    <= {(LANES*DATA_WIDTH){1'b0}};
                        mac_weight_pack <= {(LANES*DATA_WIDTH){1'b0}};
                        mac_valid_mask  <= {LANES{1'b0}};
                    end

                    pipe_valid_s1 <= pipe_valid_s0;
                    pipe_group_s1 <= pipe_group_s0;
                    pipe_tap_base_s1 <= pipe_tap_base_s0;
                    pipe_mask_s1  <= pipe_mask_s0;
                    if (issue_group < TAP_GROUPS) begin
                        weight_pack_rd_addr <= ((out_ch * TAP_GROUPS) + issue_group);
                        pipe_valid_s0       <= 1'b1;
                        pipe_group_s0       <= issue_group[GROUP_AW-1:0];
                        pipe_tap_base_s0    <= issue_tap_base;
                        pipe_mask_s0        <= issue_mask;
                        issue_group         <= issue_group + 32'd1;
                    end else begin
                        pipe_valid_s0    <= 1'b0;
                        pipe_tap_base_s0 <= {TAP_AW{1'b0}};
                        pipe_mask_s0     <= {LANES{1'b0}};
                    end
                end

                STATE_ELEM_WRITE: begin
                    out_wr_en   <= 1'b1;
                    out_wr_addr <= ((out_ch * T_LEN) + t_idx);
                    out_wr_data <= acc;
                    issue_group <= 32'd0;
                    consume_group <= 32'd0;
                    pipe_valid_s0 <= 1'b0;
                    pipe_valid_s1 <= 1'b0;
                    pipe_group_s0 <= {GROUP_AW{1'b0}};
                    pipe_group_s1 <= {GROUP_AW{1'b0}};
                    pipe_tap_base_s0 <= {TAP_AW{1'b0}};
                    pipe_tap_base_s1 <= {TAP_AW{1'b0}};
                    pipe_mask_s0  <= {LANES{1'b0}};
                    pipe_mask_s1  <= {LANES{1'b0}};
                    mac_in_valid  <= 1'b0;
                    mac_valid_mask <= {LANES{1'b0}};
                    if (out_ch == C_OUT-1) begin
                        out_ch <= 32'd0;
                        if (t_idx == T_LEN-1) begin
                            done  <= 1'b1;
                            state <= STATE_DONE;
                        end else begin
                            t_idx              <= t_idx + 32'd1;
                            fill_in_ch         <= 32'd0;
                            fill_k             <= 32'd0;
                            fill_issue_count   <= 32'd0;
                            fill_consume_count <= 32'd0;
                            fill_valid_s0      <= 1'b0;
                            fill_valid_s1      <= 1'b0;
                            fill_in_t_valid_s0 <= 1'b0;
                            fill_in_t_valid_s1 <= 1'b0;
                            state              <= STATE_FILL_RUN;
                        end
                    end else begin
                        out_ch <= out_ch + 32'd1;
                        state  <= STATE_BIAS_ISSUE;
                    end
                end

                STATE_DONE: begin
                    done <= 1'b1;
                    if (!start) begin
                        done  <= 1'b0;
                        state <= STATE_IDLE;
                    end
                end

                default: begin
                    state <= STATE_IDLE;
                    done  <= 1'b0;
                end
            endcase
        end
    end

endmodule
