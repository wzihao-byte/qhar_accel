`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

module qhar_top #(
    parameter C_IN = 2,
    parameter T_IN = 5,
    parameter C_MID = 2,
    parameter K = 3,
    parameter NUM_CLASSES = 3,
    parameter DATA_WIDTH = `INT8_WIDTH,
    parameter ACC_WIDTH = `INT32_WIDTH
) (
    input  wire clk,
    input  wire rst,
    input  wire start,
    output reg  done
);

    localparam PAD = K / 2;

    reg signed [DATA_WIDTH-1:0] input_mem       [0:(C_IN*T_IN)-1];
    reg signed [DATA_WIDTH-1:0] conv_weight_mem [0:(C_MID*C_IN*K)-1];
    reg signed [ACC_WIDTH-1:0]  conv_bias_mem   [0:C_MID-1];
    reg signed [ACC_WIDTH-1:0]  conv_out_mem    [0:(C_MID*T_IN)-1];
    reg signed [ACC_WIDTH-1:0]  conv_relu_mem   [0:(C_MID*T_IN)-1];
    reg signed [ACC_WIDTH-1:0]  gap_mem         [0:C_MID-1];
    reg signed [DATA_WIDTH-1:0] fc_weight_mem   [0:(NUM_CLASSES*C_MID)-1];
    reg signed [ACC_WIDTH-1:0]  fc_bias_mem     [0:NUM_CLASSES-1];
    reg signed [ACC_WIDTH-1:0]  output_mem      [0:NUM_CLASSES-1];

    integer out_ch;
    integer in_ch;
    integer t_idx;
    integer k_idx;
    integer class_idx;
    integer mid_idx;
    integer in_t;
    integer clear_idx;

    reg signed [ACC_WIDTH-1:0] acc_tmp;
    reg signed [(2*DATA_WIDTH)-1:0] conv_product_tmp;
    reg signed [(ACC_WIDTH+DATA_WIDTH)-1:0] fc_product_tmp;
    reg signed [ACC_WIDTH-1:0] fc_product_ext;

    always @(posedge clk) begin
        if (rst) begin
            done <= 1'b0;
            for (clear_idx = 0; clear_idx < C_MID*T_IN; clear_idx = clear_idx + 1) begin
                conv_out_mem[clear_idx] <= {ACC_WIDTH{1'b0}};
                conv_relu_mem[clear_idx] <= {ACC_WIDTH{1'b0}};
            end
            for (clear_idx = 0; clear_idx < C_MID; clear_idx = clear_idx + 1) begin
                gap_mem[clear_idx] <= {ACC_WIDTH{1'b0}};
            end
            for (clear_idx = 0; clear_idx < NUM_CLASSES; clear_idx = clear_idx + 1) begin
                output_mem[clear_idx] <= {ACC_WIDTH{1'b0}};
            end
        end else begin
            if (start && !done) begin
                // Conv1D with same-length zero padding, followed by ReLU.
                for (out_ch = 0; out_ch < C_MID; out_ch = out_ch + 1) begin
                    for (t_idx = 0; t_idx < T_IN; t_idx = t_idx + 1) begin
                        acc_tmp = conv_bias_mem[out_ch];
                        for (in_ch = 0; in_ch < C_IN; in_ch = in_ch + 1) begin
                            for (k_idx = 0; k_idx < K; k_idx = k_idx + 1) begin
                                in_t = t_idx + k_idx - PAD;
                                if ((in_t >= 0) && (in_t < T_IN)) begin
                                    conv_product_tmp =
                                        input_mem[(in_ch*T_IN)+in_t] *
                                        conv_weight_mem[((out_ch*C_IN+in_ch)*K)+k_idx];
                                    acc_tmp = acc_tmp +
                                        {{(ACC_WIDTH-(2*DATA_WIDTH)){conv_product_tmp[(2*DATA_WIDTH)-1]}},
                                         conv_product_tmp};
                                end
                            end
                        end
                        conv_out_mem[(out_ch*T_IN)+t_idx] = acc_tmp;
                        if (acc_tmp < 0) begin
                            conv_relu_mem[(out_ch*T_IN)+t_idx] = {ACC_WIDTH{1'b0}};
                        end else begin
                            conv_relu_mem[(out_ch*T_IN)+t_idx] = acc_tmp;
                        end
                    end
                end

                // Global average pool over time with integer division.
                for (out_ch = 0; out_ch < C_MID; out_ch = out_ch + 1) begin
                    acc_tmp = {ACC_WIDTH{1'b0}};
                    for (t_idx = 0; t_idx < T_IN; t_idx = t_idx + 1) begin
                        acc_tmp = acc_tmp + conv_relu_mem[(out_ch*T_IN)+t_idx];
                    end
                    gap_mem[out_ch] = acc_tmp / T_IN;
                end

                // Fully connected classifier.
                for (class_idx = 0; class_idx < NUM_CLASSES; class_idx = class_idx + 1) begin
                    acc_tmp = fc_bias_mem[class_idx];
                    for (mid_idx = 0; mid_idx < C_MID; mid_idx = mid_idx + 1) begin
                        fc_product_tmp = gap_mem[mid_idx] *
                                         fc_weight_mem[(class_idx*C_MID)+mid_idx];
                        fc_product_ext = fc_product_tmp[ACC_WIDTH-1:0];
                        acc_tmp = acc_tmp + fc_product_ext;
                    end
                    output_mem[class_idx] = acc_tmp;
                end

                done <= 1'b1;
            end else if (!start) begin
                done <= 1'b0;
            end
        end
    end

endmodule
