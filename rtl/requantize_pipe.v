`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// requantize_pipe
// ---------------
// Four-stage pipelined form of:
//
//   y_int8 = sat_int8((acc_int32 * multiplier_int32) >>> shift)
//
// With ROUND != 0, the shift stage instead uses:
//
//   y_int8 = sat_int8(((acc_int32 * multiplier_int32) + 2^(shift-1)) >>> shift)
//
// The pipeline stalls as a unit when the output stage is valid and out_ready
// is low. With out_ready held high it accepts one input per cycle and emits
// the corresponding result after four registered stages.

module requantize_pipe #(
    parameter ACC_WIDTH  = `INT32_WIDTH,
    parameter DATA_WIDTH = `INT8_WIDTH,
    parameter ROUND      = 0
) (
    input  wire clk,
    input  wire rst,

    input  wire in_valid,
    output wire in_ready,
    input  wire signed [ACC_WIDTH-1:0] acc_in,
    input  wire signed [ACC_WIDTH-1:0] multiplier,
    input  wire [7:0] shift,

    output wire out_valid,
    input  wire out_ready,
    output reg signed [DATA_WIDTH-1:0] y_out
);

    localparam WIDE_WIDTH = 2 * ACC_WIDTH;
    localparam signed [WIDE_WIDTH-1:0] INT8_MAX_WIDE = 127;
    localparam signed [WIDE_WIDTH-1:0] INT8_MIN_WIDE = -128;

    reg valid_s0;
    reg valid_s1;
    reg valid_s2;
    reg valid_s3;

    reg signed [ACC_WIDTH-1:0] acc_s0;
    reg signed [ACC_WIDTH-1:0] mult_s0;
    reg [7:0] shift_s0;

    reg signed [WIDE_WIDTH-1:0] scaled_s1;
    reg [7:0] shift_s1;

    reg signed [WIDE_WIDTH-1:0] shifted_s2;

    wire stall;
    wire signed [WIDE_WIDTH-1:0] shifted_next;

    assign out_valid = valid_s3;
    assign stall = valid_s3 && !out_ready;
    assign in_ready = !stall;
    assign shifted_next = (scaled_s1 + requant_rounding_offset(shift_s1)) >>> shift_s1;

    function automatic signed [WIDE_WIDTH-1:0] requant_rounding_offset;
        input [7:0] shift_value;
        begin
            if ((ROUND != 0) && (shift_value != 8'd0)) begin
                requant_rounding_offset =
                    $signed({{(WIDE_WIDTH-1){1'b0}}, 1'b1}) <<< (shift_value - 8'd1);
            end else begin
                requant_rounding_offset = {WIDE_WIDTH{1'b0}};
            end
        end
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            valid_s0 <= 1'b0;
            valid_s1 <= 1'b0;
            valid_s2 <= 1'b0;
            valid_s3 <= 1'b0;
            acc_s0 <= {ACC_WIDTH{1'b0}};
            mult_s0 <= {ACC_WIDTH{1'b0}};
            shift_s0 <= 8'd0;
            scaled_s1 <= {WIDE_WIDTH{1'b0}};
            shift_s1 <= 8'd0;
            shifted_s2 <= {WIDE_WIDTH{1'b0}};
            y_out <= {DATA_WIDTH{1'b0}};
        end else if (!stall) begin
            valid_s3 <= valid_s2;
            if (shifted_s2 > INT8_MAX_WIDE) begin
                y_out <= `INT8_SAT_MAX;
            end else if (shifted_s2 < INT8_MIN_WIDE) begin
                y_out <= `INT8_SAT_MIN;
            end else begin
                y_out <= shifted_s2[DATA_WIDTH-1:0];
            end

            valid_s2 <= valid_s1;
            shifted_s2 <= shifted_next;

            valid_s1 <= valid_s0;
            scaled_s1 <= acc_s0 * mult_s0;
            shift_s1 <= shift_s0;

            valid_s0 <= in_valid;
            if (in_valid) begin
                acc_s0 <= acc_in;
                mult_s0 <= multiplier;
                shift_s0 <= shift;
            end
        end
    end

endmodule
