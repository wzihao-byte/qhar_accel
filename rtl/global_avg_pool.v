`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

module global_avg_pool #(
    parameter C = 32,
    parameter T = 250,
    parameter DATA_WIDTH = `INT8_WIDTH,
    parameter ACC_WIDTH = `INT32_WIDTH
) (
    input  wire clk,
    input  wire rst,
    input  wire start,
    output reg  done
);

    reg signed [DATA_WIDTH-1:0] input_mem  [0:(C*T)-1];
    reg signed [ACC_WIDTH-1:0]  output_mem [0:C-1];

    integer c_idx;
    integer t_idx;
    reg signed [ACC_WIDTH-1:0] sum;
    reg signed [ACC_WIDTH-1:0] sample_ext;

    always @(posedge clk) begin
        if (rst) begin
            done <= 1'b0;
            for (c_idx = 0; c_idx < C; c_idx = c_idx + 1) begin
                output_mem[c_idx] <= {ACC_WIDTH{1'b0}};
            end
        end else begin
            if (start && !done) begin
                for (c_idx = 0; c_idx < C; c_idx = c_idx + 1) begin
                    sum = {ACC_WIDTH{1'b0}};
                    for (t_idx = 0; t_idx < T; t_idx = t_idx + 1) begin
                        sample_ext = input_mem[(c_idx*T)+t_idx];
                        sum = sum + sample_ext;
                    end
                    output_mem[c_idx] <= sum / T;
                end
                done <= 1'b1;
            end else if (!start) begin
                done <= 1'b0;
            end
        end
    end

endmodule
