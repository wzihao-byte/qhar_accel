`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

module fc_engine #(
    parameter IN_FEATURES  = 32,
    parameter OUT_FEATURES = 7,
    parameter DATA_WIDTH   = `INT8_WIDTH,
    parameter ACC_WIDTH    = `INT32_WIDTH
) (
    input  wire clk,
    input  wire rst,
    input  wire start,
    output reg  done
);

    localparam OUT_IDX_WIDTH = (OUT_FEATURES <= 1) ? 1 : $clog2(OUT_FEATURES);
    localparam IN_IDX_WIDTH  = (IN_FEATURES  <= 1) ? 1 : $clog2(IN_FEATURES);

    localparam STATE_IDLE = 2'd0;
    localparam STATE_RUN  = 2'd1;
    localparam STATE_DONE = 2'd2;

    reg [1:0] state;
    reg [OUT_IDX_WIDTH-1:0] out_idx;
    reg [IN_IDX_WIDTH-1:0] in_idx;
    reg signed [ACC_WIDTH-1:0] acc;

    reg signed [DATA_WIDTH-1:0] input_mem [0:IN_FEATURES-1];
    reg signed [DATA_WIDTH-1:0] weight_mem [0:(OUT_FEATURES*IN_FEATURES)-1];
    reg signed [ACC_WIDTH-1:0]  bias_mem   [0:OUT_FEATURES-1];
    reg signed [ACC_WIDTH-1:0]  output_mem [0:OUT_FEATURES-1];

    wire signed [(2*DATA_WIDTH)-1:0] product;
    wire signed [ACC_WIDTH-1:0] product_ext;
    wire [31:0] weight_addr;

    assign weight_addr = (out_idx * IN_FEATURES) + in_idx;
    assign product = input_mem[in_idx] * weight_mem[weight_addr];
    assign product_ext = {{(ACC_WIDTH-(2*DATA_WIDTH)){product[(2*DATA_WIDTH)-1]}}, product};

    integer clear_idx;

    always @(posedge clk) begin
        if (rst) begin
            state <= STATE_IDLE;
            done <= 1'b0;
            out_idx <= {OUT_IDX_WIDTH{1'b0}};
            in_idx <= {IN_IDX_WIDTH{1'b0}};
            acc <= {ACC_WIDTH{1'b0}};
            for (clear_idx = 0; clear_idx < OUT_FEATURES; clear_idx = clear_idx + 1) begin
                output_mem[clear_idx] <= {ACC_WIDTH{1'b0}};
            end
        end else begin
            case (state)
                STATE_IDLE: begin
                    done <= 1'b0;
                    if (start) begin
                        out_idx <= {OUT_IDX_WIDTH{1'b0}};
                        in_idx <= {IN_IDX_WIDTH{1'b0}};
                        acc <= bias_mem[0];
                        state <= STATE_RUN;
                    end
                end

                STATE_RUN: begin
                    acc <= acc + product_ext;

                    if (in_idx == IN_FEATURES-1) begin
                        output_mem[out_idx] <= acc + product_ext;
                        in_idx <= {IN_IDX_WIDTH{1'b0}};

                        if (out_idx == OUT_FEATURES-1) begin
                            state <= STATE_DONE;
                            done <= 1'b1;
                        end else begin
                            out_idx <= out_idx + 1'b1;
                            acc <= bias_mem[out_idx + 1'b1];
                        end
                    end else begin
                        in_idx <= in_idx + 1'b1;
                    end
                end

                STATE_DONE: begin
                    done <= 1'b1;
                    if (!start) begin
                        done <= 1'b0;
                        state <= STATE_IDLE;
                    end
                end

                default: begin
                    state <= STATE_IDLE;
                    done <= 1'b0;
                end
            endcase
        end
    end

endmodule
