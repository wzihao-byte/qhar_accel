`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// gap_engine_mc - BRAM-friendly multi-cycle global average pooling.
//
// Reads INT8 activations through an addr/data port and writes INT32 averaged
// outputs through an addr/data write port. The activation read port has a
// 1-cycle synchronous latency (addr in cycle N, data in cycle N+1). For each
// channel the engine sums T_LEN signed activations and divides by T_LEN.

module gap_engine_mc #(
    parameter C_IN       = 5,
    parameter T_LEN      = 16,
    parameter DATA_WIDTH = `INT8_WIDTH,
    parameter ACC_WIDTH  = `INT32_WIDTH,
    parameter ACT_DEPTH  = C_IN * T_LEN,
    parameter OUT_DEPTH  = C_IN,
    parameter ACT_ADDR_W = (ACT_DEPTH <= 1) ? 1 : $clog2(ACT_DEPTH),
    parameter OUT_ADDR_W = (OUT_DEPTH <= 1) ? 1 : $clog2(OUT_DEPTH)
) (
    input  wire                              clk,
    input  wire                              rst,
    input  wire                              start,
    output wire                              busy,
    output reg                               done,

    output reg  [ACT_ADDR_W-1:0]             act_rd_addr,
    input  wire signed [DATA_WIDTH-1:0]      act_rd_data,

    output reg                               out_wr_en,
    output reg  [OUT_ADDR_W-1:0]             out_wr_addr,
    output reg  signed [ACC_WIDTH-1:0]       out_wr_data
);

    localparam STATE_IDLE       = 3'd0;
    localparam STATE_TAP_ISSUE  = 3'd1;
    localparam STATE_TAP_WAIT   = 3'd2;
    localparam STATE_TAP_CONS   = 3'd3;
    localparam STATE_CH_WRITE   = 3'd4;
    localparam STATE_DONE       = 3'd5;

    reg [2:0]  state;
    reg [31:0] ch_idx;
    reg [31:0] t_idx;
    reg signed [ACC_WIDTH-1:0] acc;

    wire signed [ACC_WIDTH-1:0] act_ext;
    assign act_ext = {{(ACC_WIDTH-DATA_WIDTH){act_rd_data[DATA_WIDTH-1]}}, act_rd_data};

    assign busy = (state != STATE_IDLE) && (state != STATE_DONE);

    always @(posedge clk) begin
        if (rst) begin
            state       <= STATE_IDLE;
            done        <= 1'b0;
            ch_idx      <= 32'd0;
            t_idx       <= 32'd0;
            acc         <= {ACC_WIDTH{1'b0}};
            act_rd_addr <= {ACT_ADDR_W{1'b0}};
            out_wr_en   <= 1'b0;
            out_wr_addr <= {OUT_ADDR_W{1'b0}};
            out_wr_data <= {ACC_WIDTH{1'b0}};
        end else begin
            out_wr_en <= 1'b0;

            case (state)
                STATE_IDLE: begin
                    done <= 1'b0;
                    if (start) begin
                        ch_idx <= 32'd0;
                        t_idx  <= 32'd0;
                        acc    <= {ACC_WIDTH{1'b0}};
                        state  <= STATE_TAP_ISSUE;
                    end
                end

                STATE_TAP_ISSUE: begin
                    act_rd_addr <= ((ch_idx * T_LEN) + t_idx);
                    state       <= STATE_TAP_WAIT;
                end

                STATE_TAP_WAIT: begin
                    state <= STATE_TAP_CONS;
                end

                STATE_TAP_CONS: begin
                    acc <= acc + act_ext;
                    if (t_idx == T_LEN-1) begin
                        state <= STATE_CH_WRITE;
                    end else begin
                        t_idx <= t_idx + 32'd1;
                        state <= STATE_TAP_ISSUE;
                    end
                end

                STATE_CH_WRITE: begin
                    out_wr_en   <= 1'b1;
                    out_wr_addr <= ch_idx[OUT_ADDR_W-1:0];
                    out_wr_data <= acc / T_LEN;
                    t_idx       <= 32'd0;
                    acc         <= {ACC_WIDTH{1'b0}};
                    if (ch_idx == C_IN-1) begin
                        done  <= 1'b1;
                        state <= STATE_DONE;
                    end else begin
                        ch_idx <= ch_idx + 32'd1;
                        state  <= STATE_TAP_ISSUE;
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
