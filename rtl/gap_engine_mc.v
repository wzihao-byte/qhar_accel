`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// gap_engine_mc
// -------------
// Multi-cycle global-average-pooling engine. The input activation tensor uses
// the same channel-major flattening as the Conv1D engines:
//
//   act_mem[ch * T_LEN + t]
//
// For each channel, the engine sums signed INT8 activations over time and then
// divides the signed INT32 sum by T_LEN. Division is intentionally kept simple
// for correctness-first bring-up; a later synthesis pass can replace it with a
// reciprocal multiply/shift for fixed T_LEN values.

module gap_engine_mc #(
    parameter C_IN       = 5,
    parameter T_LEN      = 16,
    parameter DATA_WIDTH = `INT8_WIDTH,
    parameter ACC_WIDTH  = `INT32_WIDTH
) (
    input  wire clk,
    input  wire rst,
    input  wire start,
    output wire busy,
    output reg  done,

    input  wire signed [DATA_WIDTH-1:0] act_mem [0:(C_IN*T_LEN)-1],
    output reg  signed [ACC_WIDTH-1:0]  gap_mem [0:C_IN-1]
);

    localparam STATE_IDLE = 2'd0;
    localparam STATE_RUN  = 2'd1;
    localparam STATE_DONE = 2'd2;

    reg [1:0] state;
    reg [31:0] ch_idx;
    reg [31:0] t_idx;
    reg signed [ACC_WIDTH-1:0] acc;

    wire signed [ACC_WIDTH-1:0] act_ext;
    wire signed [ACC_WIDTH-1:0] acc_next;
    integer clear_idx;

    assign busy = (state == STATE_RUN);
    assign act_ext = {{(ACC_WIDTH-DATA_WIDTH){act_mem[(ch_idx*T_LEN)+t_idx][DATA_WIDTH-1]}},
                      act_mem[(ch_idx*T_LEN)+t_idx]};
    assign acc_next = acc + act_ext;

    always @(posedge clk) begin
        if (rst) begin
            state <= STATE_IDLE;
            done <= 1'b0;
            ch_idx <= 32'd0;
            t_idx <= 32'd0;
            acc <= {ACC_WIDTH{1'b0}};
            for (clear_idx = 0; clear_idx < C_IN; clear_idx = clear_idx + 1) begin
                gap_mem[clear_idx] <= {ACC_WIDTH{1'b0}};
            end
        end else begin
            case (state)
                STATE_IDLE: begin
                    done <= 1'b0;
                    if (start) begin
                        ch_idx <= 32'd0;
                        t_idx <= 32'd0;
                        acc <= {ACC_WIDTH{1'b0}};
                        state <= STATE_RUN;
                    end
                end

                STATE_RUN: begin
                    if (t_idx == T_LEN-1) begin
                        gap_mem[ch_idx] <= acc_next / T_LEN;
                        t_idx <= 32'd0;
                        acc <= {ACC_WIDTH{1'b0}};
                        if (ch_idx == C_IN-1) begin
                            done <= 1'b1;
                            state <= STATE_DONE;
                        end else begin
                            ch_idx <= ch_idx + 1'b1;
                        end
                    end else begin
                        acc <= acc_next;
                        t_idx <= t_idx + 1'b1;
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
