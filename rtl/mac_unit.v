`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

module mac_unit #(
    parameter DATA_WIDTH = `INT8_WIDTH,
    parameter ACC_WIDTH  = `INT32_WIDTH
) (
    input  signed [DATA_WIDTH-1:0] a,
    input  signed [DATA_WIDTH-1:0] b,
    input  signed [ACC_WIDTH-1:0]  acc_in,
    output signed [ACC_WIDTH-1:0]  acc_out
);

    wire signed [(2*DATA_WIDTH)-1:0] product;

    assign product = a * b;
    assign acc_out = acc_in + {{(ACC_WIDTH-(2*DATA_WIDTH)){product[(2*DATA_WIDTH)-1]}}, product};

endmodule
