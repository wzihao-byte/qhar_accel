`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

module relu #(
    parameter DATA_WIDTH = `INT8_WIDTH
) (
    input  signed [DATA_WIDTH-1:0] in_data,
    output signed [DATA_WIDTH-1:0] out_data
);

    assign out_data = (in_data < 0) ? {DATA_WIDTH{1'b0}} : in_data;

endmodule
