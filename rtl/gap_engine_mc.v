`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// gap_engine_mc - BRAM-friendly multi-cycle global average pooling.
//
// Reads INT8 activations through an addr/data port and writes INT32 averaged
// outputs through an addr/data write port. The activation read port has a
// 1-cycle synchronous latency (addr in cycle N, data in cycle N+1). For each
// channel the engine sums T_LEN signed activations and divides by T_LEN.
// Division is implemented as a sequential unsigned restoring divider around
// the signed accumulator. This avoids a long combinational constant-divider
// path on the channel write cycle.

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

    localparam STATE_IDLE      = 4'd0;
    localparam STATE_TAP_ISSUE = 4'd1;
    localparam STATE_TAP_WAIT  = 4'd2;
    localparam STATE_TAP_CONS  = 4'd3;
    localparam STATE_DIV_INIT  = 4'd4;
    localparam STATE_DIV_STEP  = 4'd5;
    localparam STATE_CH_WRITE  = 4'd6;
    localparam STATE_DONE      = 4'd7;

    reg [3:0]  state;
    reg [31:0] ch_idx;
    reg [31:0] t_idx;
    reg signed [ACC_WIDTH-1:0] acc;
    reg                        div_negative;
    reg [ACC_WIDTH-1:0]        div_dividend;
    reg [ACC_WIDTH-1:0]        div_quotient;
    reg [ACC_WIDTH:0]          div_remainder;
    reg [31:0]                 div_count;

    wire signed [ACC_WIDTH-1:0] act_ext;
    wire [ACC_WIDTH:0]          div_divisor;
    wire [ACC_WIDTH:0]          div_trial;
    assign act_ext = {{(ACC_WIDTH-DATA_WIDTH){act_rd_data[DATA_WIDTH-1]}}, act_rd_data};
    assign div_divisor = T_LEN;
    assign div_trial = {div_remainder[ACC_WIDTH-1:0], div_dividend[ACC_WIDTH-1]};

    assign busy = (state != STATE_IDLE) && (state != STATE_DONE);

    always @(posedge clk) begin
        if (rst) begin
            state       <= STATE_IDLE;
            done        <= 1'b0;
            ch_idx      <= 32'd0;
            t_idx       <= 32'd0;
            acc         <= {ACC_WIDTH{1'b0}};
            div_negative  <= 1'b0;
            div_dividend  <= {ACC_WIDTH{1'b0}};
            div_quotient  <= {ACC_WIDTH{1'b0}};
            div_remainder <= {(ACC_WIDTH+1){1'b0}};
            div_count     <= 32'd0;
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
                        state <= STATE_DIV_INIT;
                    end else begin
                        t_idx <= t_idx + 32'd1;
                        state <= STATE_TAP_ISSUE;
                    end
                end

                STATE_DIV_INIT: begin
                    div_negative  <= acc < 0;
                    div_dividend  <= (acc < 0) ? -acc : acc;
                    div_quotient  <= {ACC_WIDTH{1'b0}};
                    div_remainder <= {(ACC_WIDTH+1){1'b0}};
                    div_count     <= 32'd0;
                    state         <= STATE_DIV_STEP;
                end

                STATE_DIV_STEP: begin
                    if (div_trial >= div_divisor) begin
                        div_remainder <= div_trial - div_divisor;
                        div_quotient  <= {div_quotient[ACC_WIDTH-2:0], 1'b1};
                    end else begin
                        div_remainder <= div_trial;
                        div_quotient  <= {div_quotient[ACC_WIDTH-2:0], 1'b0};
                    end
                    div_dividend <= {div_dividend[ACC_WIDTH-2:0], 1'b0};
                    if (div_count == ACC_WIDTH-1) begin
                        state <= STATE_CH_WRITE;
                    end else begin
                        div_count <= div_count + 32'd1;
                    end
                end

                STATE_CH_WRITE: begin
                    out_wr_en   <= 1'b1;
                    out_wr_addr <= ch_idx[OUT_ADDR_W-1:0];
                    out_wr_data <= div_negative ? -$signed(div_quotient) : $signed(div_quotient);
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
