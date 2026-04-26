`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

module pointwise_conv1d #(
    parameter C_IN = 32,
    parameter C_OUT = 64,
    parameter T = 250,
    parameter DATA_WIDTH = `INT8_WIDTH,
    parameter ACC_WIDTH = `INT32_WIDTH
) (
    input  wire clk,
    input  wire rst,
    input  wire start,
    output reg  done
);

    reg signed [DATA_WIDTH-1:0] input_mem  [0:(C_IN*T)-1];
    reg signed [DATA_WIDTH-1:0] weight_mem [0:(C_OUT*C_IN)-1];
    reg signed [ACC_WIDTH-1:0]  bias_mem   [0:C_OUT-1];
    reg signed [ACC_WIDTH-1:0]  output_mem [0:(C_OUT*T)-1];

    integer out_ch;
    integer in_ch;
    integer t_idx;
    integer clear_idx;

    reg signed [ACC_WIDTH-1:0] acc_tmp;
    reg signed [(2*DATA_WIDTH)-1:0] product_tmp;

    always @(posedge clk) begin
        if (rst) begin
            done <= 1'b0;
            for (clear_idx = 0; clear_idx < C_OUT*T; clear_idx = clear_idx + 1) begin
                output_mem[clear_idx] <= {ACC_WIDTH{1'b0}};
            end
        end else begin
            if (start && !done) begin
                for (t_idx = 0; t_idx < T; t_idx = t_idx + 1) begin
                    for (out_ch = 0; out_ch < C_OUT; out_ch = out_ch + 1) begin
                        acc_tmp = bias_mem[out_ch];
                        for (in_ch = 0; in_ch < C_IN; in_ch = in_ch + 1) begin
                            product_tmp =
                                input_mem[(in_ch*T)+t_idx] *
                                weight_mem[(out_ch*C_IN)+in_ch];
                            acc_tmp = acc_tmp +
                                {{(ACC_WIDTH-(2*DATA_WIDTH)){product_tmp[(2*DATA_WIDTH)-1]}},
                                 product_tmp};
                        end
                        output_mem[(out_ch*T)+t_idx] = acc_tmp;
                    end
                end
                done <= 1'b1;
            end else if (!start) begin
                done <= 1'b0;
            end
        end
    end

endmodule
