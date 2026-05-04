`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// conv1d_engine_mc_pack4
// ----------------------
// Four-lane packed Conv1D engine for the next PAR_MAC=4 integration step.
//
// This engine consumes a tap-packed activation view instead of the original
// channel-major activation tensor:
//   act_pack:    t * TAP_GROUPS + tap_group
//   weight_pack: out_ch * TAP_GROUPS + tap_group
//
// Each packed word contains four INT8 lanes. Lane L maps to scalar tap:
//   tap_idx = tap_group * 4 + L
//   in_ch   = tap_idx / K
//   k       = tap_idx % K
//
// Padding and partial final groups are represented with zero activation lanes
// and valid_mask lane suppression. A later top-level line-buffer/im2col stage
// can generate act_pack on the fly; this module keeps the compute engine small
// and testable first.

module conv1d_engine_mc_pack4 #(
    parameter C_IN           = 2,
    parameter C_OUT          = 4,
    parameter T_LEN          = 16,
    parameter K              = 3,
    parameter LANES          = 4,
    parameter DATA_WIDTH     = `INT8_WIDTH,
    parameter ACC_WIDTH      = `INT32_WIDTH,
    parameter TOTAL_TAPS     = C_IN * K,
    parameter TAP_GROUPS     = (TOTAL_TAPS + LANES - 1) / LANES,
    parameter ACT_PACK_DEPTH = T_LEN * TAP_GROUPS,
    parameter W_PACK_DEPTH   = C_OUT * TAP_GROUPS,
    parameter B_DEPTH        = C_OUT,
    parameter OUT_DEPTH      = C_OUT * T_LEN,
    parameter ACT_PACK_AW    = (ACT_PACK_DEPTH <= 1) ? 1 : $clog2(ACT_PACK_DEPTH),
    parameter W_PACK_AW      = (W_PACK_DEPTH   <= 1) ? 1 : $clog2(W_PACK_DEPTH),
    parameter B_ADDR_W       = (B_DEPTH        <= 1) ? 1 : $clog2(B_DEPTH),
    parameter OUT_ADDR_W     = (OUT_DEPTH      <= 1) ? 1 : $clog2(OUT_DEPTH)
) (
    input  wire                              clk,
    input  wire                              rst,
    input  wire                              start,
    output wire                              busy,
    output reg                               done,

    output reg  [ACT_PACK_AW-1:0]            act_pack_rd_addr,
    input  wire [LANES*DATA_WIDTH-1:0]       act_pack_rd_data,
    output reg  [W_PACK_AW-1:0]              weight_pack_rd_addr,
    input  wire [LANES*DATA_WIDTH-1:0]       weight_pack_rd_data,
    output reg  [B_ADDR_W-1:0]               bias_rd_addr,
    input  wire signed [ACC_WIDTH-1:0]       bias_rd_data,

    output reg                               out_wr_en,
    output reg  [OUT_ADDR_W-1:0]             out_wr_addr,
    output reg  signed [ACC_WIDTH-1:0]       out_wr_data
);

    localparam STATE_IDLE       = 3'd0;
    localparam STATE_BIAS_ISSUE = 3'd1;
    localparam STATE_BIAS_WAIT  = 3'd2;
    localparam STATE_BIAS_LATCH = 3'd3;
    localparam STATE_GROUP_RUN  = 3'd4;
    localparam STATE_ELEM_WRITE = 3'd5;
    localparam STATE_DONE       = 3'd6;

    reg [2:0]  state;
    reg [31:0] out_ch;
    reg [31:0] t_idx;
    reg [31:0] issue_group;
    reg [31:0] consume_group;
    reg signed [ACC_WIDTH-1:0] acc;

    reg             pipe_valid_s0;
    reg             pipe_valid_s1;
    reg [LANES-1:0] pipe_mask_s0;
    reg [LANES-1:0] pipe_mask_s1;

    wire signed [ACC_WIDTH-1:0] mac_sum;
    wire signed [ACC_WIDTH-1:0] acc_next;
    wire [LANES-1:0]            issue_mask;

    assign busy = (state != STATE_IDLE) && (state != STATE_DONE);
    assign issue_mask = lane_mask(issue_group);

    mac4_int8 #(
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH),
        .LANES(LANES)
    ) u_mac4 (
        .clk(clk),
        .rst(rst),
        .in_valid(pipe_valid_s1),
        .acc_in(acc),
        .act_pack(act_pack_rd_data),
        .weight_pack(weight_pack_rd_data),
        .valid_mask(pipe_mask_s1),
        .mac_sum(mac_sum),
        .acc_out(acc_next),
        .out_valid()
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

    always @(posedge clk) begin
        if (rst) begin
            state               <= STATE_IDLE;
            done                <= 1'b0;
            out_ch              <= 32'd0;
            t_idx               <= 32'd0;
            issue_group         <= 32'd0;
            consume_group       <= 32'd0;
            acc                 <= {ACC_WIDTH{1'b0}};
            pipe_valid_s0       <= 1'b0;
            pipe_valid_s1       <= 1'b0;
            pipe_mask_s0        <= {LANES{1'b0}};
            pipe_mask_s1        <= {LANES{1'b0}};
            act_pack_rd_addr    <= {ACT_PACK_AW{1'b0}};
            weight_pack_rd_addr <= {W_PACK_AW{1'b0}};
            bias_rd_addr        <= {B_ADDR_W{1'b0}};
            out_wr_en           <= 1'b0;
            out_wr_addr         <= {OUT_ADDR_W{1'b0}};
            out_wr_data         <= {ACC_WIDTH{1'b0}};
        end else begin
            out_wr_en <= 1'b0;

            case (state)
                STATE_IDLE: begin
                    done <= 1'b0;
                    if (start) begin
                        out_ch        <= 32'd0;
                        t_idx         <= 32'd0;
                        issue_group   <= 32'd0;
                        consume_group <= 32'd0;
                        pipe_valid_s0 <= 1'b0;
                        pipe_valid_s1 <= 1'b0;
                        pipe_mask_s0  <= {LANES{1'b0}};
                        pipe_mask_s1  <= {LANES{1'b0}};
                        state         <= STATE_BIAS_ISSUE;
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
                    pipe_mask_s0  <= {LANES{1'b0}};
                    pipe_mask_s1  <= {LANES{1'b0}};
                    state         <= STATE_GROUP_RUN;
                end

                STATE_GROUP_RUN: begin
                    if (pipe_valid_s1) begin
                        acc <= acc_next;
                        consume_group <= consume_group + 32'd1;
                        if (consume_group == TAP_GROUPS-1) begin
                            state <= STATE_ELEM_WRITE;
                        end
                    end

                    pipe_valid_s1 <= pipe_valid_s0;
                    pipe_mask_s1  <= pipe_mask_s0;
                    if (issue_group < TAP_GROUPS) begin
                        act_pack_rd_addr    <= ((t_idx * TAP_GROUPS) + issue_group);
                        weight_pack_rd_addr <= ((out_ch * TAP_GROUPS) + issue_group);
                        pipe_valid_s0       <= 1'b1;
                        pipe_mask_s0        <= issue_mask;
                        issue_group         <= issue_group + 32'd1;
                    end else begin
                        pipe_valid_s0 <= 1'b0;
                        pipe_mask_s0  <= {LANES{1'b0}};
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
                    pipe_mask_s0  <= {LANES{1'b0}};
                    pipe_mask_s1  <= {LANES{1'b0}};
                    if (t_idx == T_LEN-1) begin
                        t_idx <= 32'd0;
                        if (out_ch == C_OUT-1) begin
                            done  <= 1'b1;
                            state <= STATE_DONE;
                        end else begin
                            out_ch <= out_ch + 32'd1;
                            state  <= STATE_BIAS_ISSUE;
                        end
                    end else begin
                        t_idx <= t_idx + 32'd1;
                        state <= STATE_BIAS_ISSUE;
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
