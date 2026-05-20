`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

module requantize #(
    parameter ROUND = 0
) (
    input  wire signed [31:0] acc_in,
    input  wire signed [31:0] multiplier,
    input  wire [7:0]         shift,
    output reg  signed [7:0]  y_out
);

    wire signed [63:0] scaled;
    wire signed [63:0] rounded;
    wire signed [63:0] shifted;

    assign scaled = acc_in * multiplier;
    assign rounded = scaled + requant_rounding_offset(shift);
    assign shifted = rounded >>> shift;

    function automatic signed [63:0] requant_rounding_offset;
        input [7:0] shift_value;
        begin
            if ((ROUND != 0) && (shift_value != 8'd0)) begin
                requant_rounding_offset = 64'sd1 <<< (shift_value - 8'd1);
            end else begin
                requant_rounding_offset = 64'sd0;
            end
        end
    endfunction

    always @(*) begin
        if (shifted > 64'sd127) begin
            y_out = `INT8_SAT_MAX;
        end else if (shifted < -64'sd128) begin
            y_out = `INT8_SAT_MIN;
        end else begin
            y_out = shifted[7:0];
        end
    end

endmodule
