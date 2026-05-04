`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// fc_engine_bram - BRAM-friendly fully connected engine.
//
// All inputs and weights are read through synchronous addr/data ports
// (1-cycle latency: addr in cycle N, data in cycle N+1). Biases are read
// through a similar port. The accumulated INT32 output for each class is
// written through a write addr/data port to an external output buffer.
//
// Address layouts:
//   input:  in_idx                             -> 0 .. IN_FEATURES-1
//   weight: out_idx * IN_FEATURES + in_idx     -> 0 .. OUT_FEATURES*IN_FEATURES-1
//   bias:   out_idx                            -> 0 .. OUT_FEATURES-1
//   output: out_idx                            -> 0 .. OUT_FEATURES-1
//
// FSM uses the same 3-cycle/MAC schedule as conv1d_engine_mc:
//   MAC_ISSUE -> MAC_WAIT -> MAC_CONS

module fc_engine_bram #(
    parameter IN_FEATURES  = 32,
    parameter OUT_FEATURES = 7,
    parameter DATA_WIDTH   = `INT8_WIDTH,
    parameter ACC_WIDTH    = `INT32_WIDTH,
    parameter IN_DEPTH     = IN_FEATURES,
    parameter W_DEPTH      = OUT_FEATURES * IN_FEATURES,
    parameter B_DEPTH      = OUT_FEATURES,
    parameter OUT_DEPTH    = OUT_FEATURES,
    parameter IN_ADDR_W    = (IN_DEPTH  <= 1) ? 1 : $clog2(IN_DEPTH),
    parameter W_ADDR_W     = (W_DEPTH   <= 1) ? 1 : $clog2(W_DEPTH),
    parameter B_ADDR_W     = (B_DEPTH   <= 1) ? 1 : $clog2(B_DEPTH),
    parameter OUT_ADDR_W   = (OUT_DEPTH <= 1) ? 1 : $clog2(OUT_DEPTH)
) (
    input  wire                              clk,
    input  wire                              rst,
    input  wire                              start,
    output reg                               done,

    output reg  [IN_ADDR_W-1:0]              input_rd_addr,
    input  wire signed [DATA_WIDTH-1:0]      input_rd_data,
    output reg  [W_ADDR_W-1:0]               weight_rd_addr,
    input  wire signed [DATA_WIDTH-1:0]      weight_rd_data,
    output reg  [B_ADDR_W-1:0]               bias_rd_addr,
    input  wire signed [ACC_WIDTH-1:0]       bias_rd_data,

    output reg                               out_wr_en,
    output reg  [OUT_ADDR_W-1:0]             out_wr_addr,
    output reg  signed [ACC_WIDTH-1:0]       out_wr_data
);

    localparam STATE_IDLE       = 4'd0;
    localparam STATE_BIAS_ISSUE = 4'd1;
    localparam STATE_BIAS_WAIT  = 4'd2;
    localparam STATE_BIAS_LATCH = 4'd3;
    localparam STATE_MAC_ISSUE  = 4'd4;
    localparam STATE_MAC_WAIT   = 4'd5;
    localparam STATE_MAC_CONS   = 4'd6;
    localparam STATE_OUT_WRITE  = 4'd7;
    localparam STATE_DONE       = 4'd8;
    localparam signed [ACC_WIDTH-1:0] ACC_MAX = {1'b0, {(ACC_WIDTH-1){1'b1}}};
    localparam signed [ACC_WIDTH-1:0] ACC_MIN = {1'b1, {(ACC_WIDTH-1){1'b0}}};
    localparam signed [ACC_WIDTH:0] ACC_MAX_EXT = {1'b0, 1'b0, {(ACC_WIDTH-1){1'b1}}};
    localparam signed [ACC_WIDTH:0] ACC_MIN_EXT = {1'b1, 1'b1, {(ACC_WIDTH-1){1'b0}}};

    reg [3:0]  state;
    reg [31:0] out_idx;
    reg [31:0] in_idx;
    reg signed [ACC_WIDTH-1:0] acc;

    (* use_dsp = "yes" *) wire signed [(2*DATA_WIDTH)-1:0] product;
    wire signed [ACC_WIDTH-1:0]      product_ext;

    assign product     = input_rd_data * weight_rd_data;
    assign product_ext = {{(ACC_WIDTH-(2*DATA_WIDTH)){product[(2*DATA_WIDTH)-1]}}, product};

    function automatic signed [ACC_WIDTH-1:0] sat_acc_add;
        input signed [ACC_WIDTH-1:0] a;
        input signed [ACC_WIDTH-1:0] b;
        reg signed [ACC_WIDTH:0] sum_ext;
        begin
            sum_ext = {a[ACC_WIDTH-1], a} + {b[ACC_WIDTH-1], b};
            if (sum_ext > ACC_MAX_EXT) begin
                sat_acc_add = ACC_MAX;
            end else if (sum_ext < ACC_MIN_EXT) begin
                sat_acc_add = ACC_MIN;
            end else begin
                sat_acc_add = sum_ext[ACC_WIDTH-1:0];
            end
        end
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            state          <= STATE_IDLE;
            done           <= 1'b0;
            out_idx        <= 32'd0;
            in_idx         <= 32'd0;
            acc            <= {ACC_WIDTH{1'b0}};
            input_rd_addr  <= {IN_ADDR_W{1'b0}};
            weight_rd_addr <= {W_ADDR_W{1'b0}};
            bias_rd_addr   <= {B_ADDR_W{1'b0}};
            out_wr_en      <= 1'b0;
            out_wr_addr    <= {OUT_ADDR_W{1'b0}};
            out_wr_data    <= {ACC_WIDTH{1'b0}};
        end else begin
            out_wr_en <= 1'b0;

            case (state)
                STATE_IDLE: begin
                    done <= 1'b0;
                    if (start) begin
                        out_idx <= 32'd0;
                        in_idx  <= 32'd0;
                        state   <= STATE_BIAS_ISSUE;
                    end
                end

                STATE_BIAS_ISSUE: begin
                    bias_rd_addr <= out_idx[B_ADDR_W-1:0];
                    state        <= STATE_BIAS_WAIT;
                end

                STATE_BIAS_WAIT: begin
                    state <= STATE_BIAS_LATCH;
                end

                STATE_BIAS_LATCH: begin
                    acc    <= bias_rd_data;
                    in_idx <= 32'd0;
                    state  <= STATE_MAC_ISSUE;
                end

                STATE_MAC_ISSUE: begin
                    input_rd_addr  <= in_idx[IN_ADDR_W-1:0];
                    weight_rd_addr <= ((out_idx * IN_FEATURES) + in_idx);
                    state          <= STATE_MAC_WAIT;
                end

                STATE_MAC_WAIT: begin
                    state <= STATE_MAC_CONS;
                end

                STATE_MAC_CONS: begin
                    acc <= sat_acc_add(acc, product_ext);
                    if (in_idx == IN_FEATURES-1) begin
                        state <= STATE_OUT_WRITE;
                    end else begin
                        in_idx <= in_idx + 32'd1;
                        state  <= STATE_MAC_ISSUE;
                    end
                end

                STATE_OUT_WRITE: begin
                    out_wr_en   <= 1'b1;
                    out_wr_addr <= out_idx[OUT_ADDR_W-1:0];
                    out_wr_data <= acc;
                    if (out_idx == OUT_FEATURES-1) begin
                        done  <= 1'b1;
                        state <= STATE_DONE;
                    end else begin
                        out_idx <= out_idx + 32'd1;
                        state   <= STATE_BIAS_ISSUE;
                    end
                end

                STATE_DONE: begin
                    done <= 1'b1;
                    if (!start) begin
                        done  <= 1'b0;
                        state <= STATE_IDLE;
                    end
                end

                default: begin
                    state <= STATE_IDLE;
                    done  <= 1'b0;
                end
            endcase
        end
    end

endmodule
