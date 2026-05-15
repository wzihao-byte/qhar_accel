`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// residual_add_requant_int8
// -------------------------
// Scale-align two signed INT8 residual branches and saturate the sum:
//
//   y = sat_int8(((left  * left_multiplier)  >>> left_shift) +
//                ((right * right_multiplier) >>> right_shift))
//
// With ROUND != 0, each branch adds 2^(shift-1) before its arithmetic shift.
//
// This is the hardware boundary needed by the HWTcnCSI block1 residual path,
// where the pointwise branch and the stem branch can have different activation
// scales after PTQ.

module residual_add_requant_int8 #(
    parameter DATA_WIDTH = `INT8_WIDTH,
    parameter ACC_WIDTH  = `INT32_WIDTH,
    parameter ROUND      = 0,
    // PIPELINE=0 keeps the original combinational behaviour.
    // PIPELINE=1 inserts one register between the two scale-and-shift
    // requant paths and the final add+saturate, splitting the long
    // DSP+CARRY4 path that dominates the seq top WNS.
    parameter PIPELINE   = 0
) (
    input  wire                         clk,
    input  wire signed [DATA_WIDTH-1:0] left_in,
    input  wire signed [DATA_WIDTH-1:0] right_in,
    input  wire signed [ACC_WIDTH-1:0]  left_multiplier,
    input  wire [7:0]                   left_shift,
    input  wire signed [ACC_WIDTH-1:0]  right_multiplier,
    input  wire [7:0]                   right_shift,
    output reg  signed [DATA_WIDTH-1:0] y_out
);

    localparam WIDE_WIDTH = (2 * ACC_WIDTH) + 1;
    localparam signed [WIDE_WIDTH-1:0] INT8_MAX_WIDE = 127;
    localparam signed [WIDE_WIDTH-1:0] INT8_MIN_WIDE = -128;

    wire signed [ACC_WIDTH-1:0] left_ext;
    wire signed [ACC_WIDTH-1:0] right_ext;
    wire signed [(2*ACC_WIDTH)-1:0] left_scaled;
    wire signed [(2*ACC_WIDTH)-1:0] right_scaled;
    wire signed [(2*ACC_WIDTH)-1:0] left_shifted;
    wire signed [(2*ACC_WIDTH)-1:0] right_shifted;
    wire signed [(2*ACC_WIDTH)-1:0] left_shifted_q;
    wire signed [(2*ACC_WIDTH)-1:0] right_shifted_q;
    wire signed [WIDE_WIDTH-1:0] sum_shifted;

    assign left_ext = {{(ACC_WIDTH-DATA_WIDTH){left_in[DATA_WIDTH-1]}}, left_in};
    assign right_ext = {{(ACC_WIDTH-DATA_WIDTH){right_in[DATA_WIDTH-1]}}, right_in};

    assign left_scaled = left_ext * left_multiplier;
    assign right_scaled = right_ext * right_multiplier;
    assign left_shifted = (left_scaled + requant_rounding_offset(left_shift)) >>> left_shift;
    assign right_shifted = (right_scaled + requant_rounding_offset(right_shift)) >>> right_shift;

    generate
        if (PIPELINE == 0) begin : g_comb
            assign left_shifted_q  = left_shifted;
            assign right_shifted_q = right_shifted;
        end else begin : g_pipe
            reg signed [(2*ACC_WIDTH)-1:0] left_shifted_r;
            reg signed [(2*ACC_WIDTH)-1:0] right_shifted_r;
            always @(posedge clk) begin
                left_shifted_r  <= left_shifted;
                right_shifted_r <= right_shifted;
            end
            assign left_shifted_q  = left_shifted_r;
            assign right_shifted_q = right_shifted_r;
        end
    endgenerate

    assign sum_shifted =
        {left_shifted_q[(2*ACC_WIDTH)-1], left_shifted_q} +
        {right_shifted_q[(2*ACC_WIDTH)-1], right_shifted_q};

    always @(*) begin
        if (sum_shifted > INT8_MAX_WIDE) begin
            y_out = `INT8_SAT_MAX;
        end else if (sum_shifted < INT8_MIN_WIDE) begin
            y_out = `INT8_SAT_MIN;
        end else begin
            y_out = sum_shifted[DATA_WIDTH-1:0];
        end
    end

    function automatic signed [(2*ACC_WIDTH)-1:0] requant_rounding_offset;
        input [7:0] shift_value;
        begin
            if ((ROUND != 0) && (shift_value != 8'd0)) begin
                requant_rounding_offset =
                    $signed({{((2*ACC_WIDTH)-1){1'b0}}, 1'b1}) <<< (shift_value - 8'd1);
            end else begin
                requant_rounding_offset = {(2*ACC_WIDTH){1'b0}};
            end
        end
    endfunction

endmodule
