`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

module sat_int8 (
    input  wire signed [31:0] x_in,
    output reg  signed [7:0]  y_out
);

    always @(*) begin
        if (x_in > 32'sd127) begin
            y_out = `INT8_SAT_MAX;
        end else if (x_in < -32'sd128) begin
            y_out = `INT8_SAT_MIN;
        end else begin
            y_out = x_in[7:0];
        end
    end

endmodule
