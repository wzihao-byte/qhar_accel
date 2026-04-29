`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// conv1d_engine_mc
// ----------------
// Multi-cycle Conv1D engine with reusable MAC lanes. The engine computes
// same-shaped output tensors with explicit flattening:
//
//   act_mem[in_ch * T_LEN + t]
//   weight_mem[(out_ch * C_IN + in_ch) * K + k]
//   out_acc_mem[out_ch * T_LEN + t]
//
// PAR_MAC controls how many kernel/input-channel taps are accumulated per
// cycle for one output channel/time element. PAR_OUT is reserved for a later
// multi-output extension; this first correctness-oriented version processes
// one output element at a time.

module conv1d_engine_mc #(
    parameter C_IN       = 2,
    parameter C_OUT      = 4,
    parameter T_LEN      = 16,
    parameter K          = 3,
    parameter PAD        = 1,
    parameter STRIDE     = 1,
    parameter PAR_OUT    = 1,
    parameter PAR_MAC    = 1,
    parameter DATA_WIDTH = `INT8_WIDTH,
    parameter ACC_WIDTH  = `INT32_WIDTH
) (
    input  wire clk,
    input  wire rst,
    input  wire start,
    output wire busy,
    output reg  done,

    input  wire signed [DATA_WIDTH-1:0] act_mem
        [0:(C_IN*T_LEN)-1],
    input  wire signed [DATA_WIDTH-1:0] weight_mem
        [0:(C_OUT*C_IN*K)-1],
    input  wire signed [ACC_WIDTH-1:0] bias_mem
        [0:C_OUT-1],
    output reg signed [ACC_WIDTH-1:0] out_acc_mem
        [0:(C_OUT*T_LEN)-1]
);

    localparam STATE_IDLE = 2'd0;
    localparam STATE_RUN  = 2'd1;
    localparam STATE_DONE = 2'd2;
    localparam TOTAL_TAPS = C_IN * K;

    reg [1:0] state;
    reg [31:0] out_ch;
    reg [31:0] t_idx;
    reg [31:0] tap_base;
    reg signed [ACC_WIDTH-1:0] acc;

    reg signed [ACC_WIDTH-1:0] lane_sum;
    reg signed [(2*DATA_WIDTH)-1:0] product;
    integer lane;
    integer tap_idx;
    integer in_ch;
    integer k_idx;
    integer in_t;

    assign busy = (state == STATE_RUN);

    always @(*) begin
        lane_sum = {ACC_WIDTH{1'b0}};
        for (lane = 0; lane < PAR_MAC; lane = lane + 1) begin
            tap_idx = tap_base + lane;
            if (tap_idx < TOTAL_TAPS) begin
                in_ch = tap_idx / K;
                k_idx = tap_idx - (in_ch * K);
                in_t = (t_idx * STRIDE) + k_idx - PAD;
                if ((in_t >= 0) && (in_t < T_LEN)) begin
                    product = act_mem[(in_ch*T_LEN)+in_t]
                            * weight_mem[((out_ch*C_IN+in_ch)*K)+k_idx];
                    lane_sum = lane_sum
                             + {{(ACC_WIDTH-(2*DATA_WIDTH)){product[(2*DATA_WIDTH)-1]}},
                                product};
                end
            end
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            state <= STATE_IDLE;
            done <= 1'b0;
            out_ch <= 32'd0;
            t_idx <= 32'd0;
            tap_base <= 32'd0;
            acc <= {ACC_WIDTH{1'b0}};
        end else begin
            case (state)
                STATE_IDLE: begin
                    done <= 1'b0;
                    if (start) begin
                        out_ch <= 32'd0;
                        t_idx <= 32'd0;
                        tap_base <= 32'd0;
                        acc <= bias_mem[0];
                        state <= STATE_RUN;
                    end
                end

                STATE_RUN: begin
                    if (tap_base + PAR_MAC >= TOTAL_TAPS) begin
                        out_acc_mem[(out_ch*T_LEN)+t_idx] <= acc + lane_sum;
                        tap_base <= 32'd0;

                        if (t_idx == T_LEN-1) begin
                            t_idx <= 32'd0;
                            if (out_ch == C_OUT-1) begin
                                done <= 1'b1;
                                state <= STATE_DONE;
                            end else begin
                                out_ch <= out_ch + 1'b1;
                                acc <= bias_mem[out_ch + 1'b1];
                            end
                        end else begin
                            t_idx <= t_idx + 1'b1;
                            acc <= bias_mem[out_ch];
                        end
                    end else begin
                        acc <= acc + lane_sum;
                        tap_base <= tap_base + PAR_MAC;
                    end
                end

                STATE_DONE: begin
                    done <= 1'b1;
                    if (!start) begin
                        done <= 1'b0;
                        state <= STATE_IDLE;
                    end
                end

                default: begin
                    state <= STATE_IDLE;
                    done <= 1'b0;
                end
            endcase
        end
    end

endmodule
