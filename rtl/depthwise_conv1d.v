`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

module depthwise_conv1d #(
    parameter C = 32,
    parameter T = 250,
    parameter K = 3,
    parameter DILATION = 1,
    parameter DATA_WIDTH = `INT8_WIDTH,
    parameter ACC_WIDTH = `INT32_WIDTH
) (
    input  wire clk,
    input  wire rst,
    input  wire start,
    output reg  done
);

    localparam PAD = DILATION * (K / 2);

    reg signed [DATA_WIDTH-1:0] input_mem  [0:(C*T)-1];
    reg signed [DATA_WIDTH-1:0] weight_mem [0:(C*K)-1];
    reg signed [ACC_WIDTH-1:0]  bias_mem   [0:C-1];
    reg signed [ACC_WIDTH-1:0]  output_mem [0:(C*T)-1];

    integer c_idx;
    integer t_idx;
    integer k_idx;
    integer in_t;
    integer clear_idx;

    reg signed [ACC_WIDTH-1:0] acc_tmp;
    reg signed [(2*DATA_WIDTH)-1:0] product_tmp;

    always @(posedge clk) begin
        if (rst) begin
            done <= 1'b0;
            for (clear_idx = 0; clear_idx < C*T; clear_idx = clear_idx + 1) begin
                output_mem[clear_idx] <= {ACC_WIDTH{1'b0}};
            end
        end else begin
            if (start && !done) begin
                for (c_idx = 0; c_idx < C; c_idx = c_idx + 1) begin
                    for (t_idx = 0; t_idx < T; t_idx = t_idx + 1) begin
                        acc_tmp = bias_mem[c_idx];
                        for (k_idx = 0; k_idx < K; k_idx = k_idx + 1) begin
                            in_t = t_idx + ((k_idx - (K / 2)) * DILATION);
                            if ((in_t >= 0) && (in_t < T)) begin
                                product_tmp =
                                    input_mem[(c_idx*T)+in_t] *
                                    weight_mem[(c_idx*K)+k_idx];
                                acc_tmp = acc_tmp +
                                    {{(ACC_WIDTH-(2*DATA_WIDTH)){product_tmp[(2*DATA_WIDTH)-1]}},
                                     product_tmp};
                            end
                        end
                        output_mem[(c_idx*T)+t_idx] = acc_tmp;
                    end
                end
                done <= 1'b1;
            end else if (!start) begin
                done <= 1'b0;
            end
        end
    end

endmodule
