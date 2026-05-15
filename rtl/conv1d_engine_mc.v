`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// conv1d_engine_mc - BRAM-friendly multi-cycle Conv1D engine.
//
// Memory access uses an external addr/data interface. The host integration
// instantiates BRAM/ROM-style storage for activations, weights, biases, and
// the output accumulator buffer, and wires their ports into this engine.
//
// Address layouts (unchanged from the original engine):
//   act:    in_ch * T_LEN + t                 -> read port
//   weight: (out_ch * C_IN + in_ch) * K + k   -> read port
//   bias:   out_ch                            -> read port
//   out:    out_ch * T_LEN + t                -> write port
//
// All read ports are synchronous (1-cycle latency: addr in cycle N, data
// available in cycle N+1). The datapath now keeps one outstanding tap in
// flight, so after the first fill cycle it issues one tap and consumes the
// previous tap every cycle. This keeps the BRAM-friendly external memory
// contract while avoiding the old 3-cycle/tap schedule.
//
// PAR_OUT and PAR_MAC are kept for backward parameter compatibility. Wider
// packed lanes are implemented in later engines; this scalar engine provides
// the 1-tap/cycle baseline.

module conv1d_engine_mc #(
    parameter C_IN       = 2,
    parameter C_OUT      = 4,
    parameter T_LEN      = 16,
    parameter K          = 3,
    parameter PAD        = 1,
    parameter STRIDE     = 1,
    parameter PAR_OUT    = 1,
    parameter PAR_MAC    = 1,
    parameter DATA_WIDTH = `INT8_WIDTH,
    parameter ACC_WIDTH  = `INT32_WIDTH,
    parameter ACT_DEPTH  = C_IN * T_LEN,
    parameter W_DEPTH    = C_OUT * C_IN * K,
    parameter B_DEPTH    = C_OUT,
    parameter OUT_DEPTH  = C_OUT * T_LEN,
    parameter ACT_ADDR_W = (ACT_DEPTH <= 1) ? 1 : $clog2(ACT_DEPTH),
    parameter W_ADDR_W   = (W_DEPTH   <= 1) ? 1 : $clog2(W_DEPTH),
    parameter B_ADDR_W   = (B_DEPTH   <= 1) ? 1 : $clog2(B_DEPTH),
    parameter OUT_ADDR_W = (OUT_DEPTH <= 1) ? 1 : $clog2(OUT_DEPTH)
) (
    input  wire                              clk,
    input  wire                              rst,
    input  wire                              start,
    output wire                              busy,
    output reg                               done,

    output reg  [ACT_ADDR_W-1:0]             act_rd_addr,
    input  wire signed [DATA_WIDTH-1:0]      act_rd_data,
    output reg  [W_ADDR_W-1:0]               weight_rd_addr,
    input  wire signed [DATA_WIDTH-1:0]      weight_rd_data,
    output reg  [B_ADDR_W-1:0]               bias_rd_addr,
    input  wire signed [ACC_WIDTH-1:0]       bias_rd_data,

    output reg                               out_wr_en,
    output reg  [OUT_ADDR_W-1:0]             out_wr_addr,
    output reg  signed [ACC_WIDTH-1:0]       out_wr_data
);

    // synthesis-time silencing of unused parameters
    localparam UNUSED_PAR_OUT = PAR_OUT;
    localparam UNUSED_PAR_MAC = PAR_MAC;

    localparam STATE_IDLE       = 4'd0;
    localparam STATE_BIAS_ISSUE = 4'd1;
    localparam STATE_BIAS_WAIT  = 4'd2;
    localparam STATE_BIAS_LATCH = 4'd3;
    localparam STATE_TAP_RUN    = 4'd4;
    localparam STATE_ELEM_WRITE = 4'd5;
    localparam STATE_DONE       = 4'd6;

    localparam TOTAL_TAPS = C_IN * K;
    localparam signed [ACC_WIDTH-1:0] ACC_MAX = {1'b0, {(ACC_WIDTH-1){1'b1}}};
    localparam signed [ACC_WIDTH-1:0] ACC_MIN = {1'b1, {(ACC_WIDTH-1){1'b0}}};
    localparam signed [ACC_WIDTH:0] ACC_MAX_EXT = {1'b0, 1'b0, {(ACC_WIDTH-1){1'b1}}};
    localparam signed [ACC_WIDTH:0] ACC_MIN_EXT = {1'b1, 1'b1, {(ACC_WIDTH-1){1'b0}}};

    reg [3:0]  state;
    reg [31:0] out_ch;
    reg [31:0] t_idx;
    reg [31:0] issue_in_ch;
    reg [31:0] issue_k;
    reg [31:0] issue_count;
    reg [31:0] consume_count;
    reg signed [ACC_WIDTH-1:0] acc;
    reg                        tap_pipe_valid_s0;
    reg                        tap_pipe_valid_s1;
    reg                        tap_pipe_in_t_valid_s0;
    reg                        tap_pipe_in_t_valid_s1;
    // Stage-3 register breaks the DSP MAC -> saturating-add carry chain.
    reg                        mac_valid_s2;
    reg signed [ACC_WIDTH-1:0] mac_prod_reg;
    reg                        mac_in_t_valid_s2;

    // Combinational helpers
    reg signed [31:0] in_t_w;
    reg signed [31:0] act_addr_calc;
    reg signed [31:0] w_addr_calc;
    reg               in_t_valid_calc;

    (* use_dsp = "yes" *) wire signed [(2*DATA_WIDTH)-1:0] product;
    wire signed [ACC_WIDTH-1:0]      product_ext;

    assign product     = act_rd_data * weight_rd_data;
    assign product_ext = {{(ACC_WIDTH-(2*DATA_WIDTH)){product[(2*DATA_WIDTH)-1]}}, product};

    assign busy = (state != STATE_IDLE) && (state != STATE_DONE);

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

    always @(*) begin
        in_t_w          = $signed({1'b0, t_idx[30:0]}) * STRIDE
                          + $signed({1'b0, issue_k[30:0]})
                          - PAD;
        in_t_valid_calc = (in_t_w >= 0) && (in_t_w < T_LEN);
        act_addr_calc   = ($signed({1'b0, issue_in_ch[30:0]}) * T_LEN) + in_t_w;
        w_addr_calc     = (($signed({1'b0, out_ch[30:0]}) * C_IN
                            + $signed({1'b0, issue_in_ch[30:0]})) * K)
                          + $signed({1'b0, issue_k[30:0]});
    end

    always @(posedge clk) begin
        if (rst) begin
            state          <= STATE_IDLE;
            done           <= 1'b0;
            out_ch         <= 32'd0;
            t_idx          <= 32'd0;
            issue_in_ch    <= 32'd0;
            issue_k        <= 32'd0;
            issue_count    <= 32'd0;
            consume_count  <= 32'd0;
            acc            <= {ACC_WIDTH{1'b0}};
            tap_pipe_valid_s0 <= 1'b0;
            tap_pipe_valid_s1 <= 1'b0;
            tap_pipe_in_t_valid_s0 <= 1'b0;
            tap_pipe_in_t_valid_s1 <= 1'b0;
            mac_valid_s2      <= 1'b0;
            mac_prod_reg      <= {ACC_WIDTH{1'b0}};
            mac_in_t_valid_s2 <= 1'b0;
            act_rd_addr    <= {ACT_ADDR_W{1'b0}};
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
                        out_ch        <= 32'd0;
                        t_idx         <= 32'd0;
                        issue_in_ch   <= 32'd0;
                        issue_k       <= 32'd0;
                        issue_count   <= 32'd0;
                        consume_count <= 32'd0;
                        tap_pipe_valid_s0 <= 1'b0;
                        tap_pipe_valid_s1 <= 1'b0;
                        tap_pipe_in_t_valid_s0 <= 1'b0;
                        tap_pipe_in_t_valid_s1 <= 1'b0;
                        mac_valid_s2      <= 1'b0;
                        mac_in_t_valid_s2 <= 1'b0;
                        state         <= STATE_BIAS_ISSUE;
                    end
                end

                STATE_BIAS_ISSUE: begin
                    bias_rd_addr <= out_ch[B_ADDR_W-1:0];
                    state        <= STATE_BIAS_WAIT;
                end

                STATE_BIAS_WAIT: begin
                    state <= STATE_BIAS_LATCH;
                end

                STATE_BIAS_LATCH: begin
                    acc            <= bias_rd_data;
                    issue_in_ch    <= 32'd0;
                    issue_k        <= 32'd0;
                    issue_count    <= 32'd0;
                    consume_count  <= 32'd0;
                    tap_pipe_valid_s0 <= 1'b0;
                    tap_pipe_valid_s1 <= 1'b0;
                    tap_pipe_in_t_valid_s0 <= 1'b0;
                    tap_pipe_in_t_valid_s1 <= 1'b0;
                    mac_valid_s2      <= 1'b0;
                    mac_in_t_valid_s2 <= 1'b0;
                    state          <= STATE_TAP_RUN;
                end

                STATE_TAP_RUN: begin
                    // Stage s2: retire registered MAC product into the accumulator.
                    if (mac_valid_s2) begin
                        consume_count <= consume_count + 32'd1;
                        if (mac_in_t_valid_s2) begin
                            acc <= sat_acc_add(acc, mac_prod_reg);
                        end
                        if (consume_count == TOTAL_TAPS-1) begin
                            state <= STATE_ELEM_WRITE;
                        end
                    end

                    // Stage s1 -> s2: latch the freshly-computed MAC product so
                    // the saturating add fires on its own clock edge.
                    mac_valid_s2 <= tap_pipe_valid_s1;
                    if (tap_pipe_valid_s1) begin
                        mac_prod_reg      <= product_ext;
                        mac_in_t_valid_s2 <= tap_pipe_in_t_valid_s1;
                    end

                    tap_pipe_valid_s1 <= tap_pipe_valid_s0;
                    tap_pipe_in_t_valid_s1 <= tap_pipe_in_t_valid_s0;
                    if (issue_count < TOTAL_TAPS) begin
                        if (in_t_valid_calc) begin
                            act_rd_addr <= act_addr_calc[ACT_ADDR_W-1:0];
                        end else begin
                            act_rd_addr <= {ACT_ADDR_W{1'b0}};
                        end
                        weight_rd_addr <= w_addr_calc[W_ADDR_W-1:0];
                        tap_pipe_valid_s0 <= 1'b1;
                        tap_pipe_in_t_valid_s0 <= in_t_valid_calc;
                        issue_count <= issue_count + 32'd1;

                        if (issue_k == K-1) begin
                            issue_k <= 32'd0;
                            if (issue_in_ch != C_IN-1) begin
                                issue_in_ch <= issue_in_ch + 32'd1;
                            end
                        end else begin
                            issue_k <= issue_k + 32'd1;
                        end
                    end else begin
                        tap_pipe_valid_s0 <= 1'b0;
                        tap_pipe_in_t_valid_s0 <= 1'b0;
                    end
                end

                STATE_ELEM_WRITE: begin
                    out_wr_en   <= 1'b1;
                    out_wr_addr <= ((out_ch * T_LEN) + t_idx);
                    out_wr_data <= acc;
                    issue_in_ch <= 32'd0;
                    issue_k     <= 32'd0;
                    issue_count <= 32'd0;
                    consume_count <= 32'd0;
                    tap_pipe_valid_s0 <= 1'b0;
                    tap_pipe_valid_s1 <= 1'b0;
                    tap_pipe_in_t_valid_s0 <= 1'b0;
                    tap_pipe_in_t_valid_s1 <= 1'b0;
                    mac_valid_s2      <= 1'b0;
                    mac_in_t_valid_s2 <= 1'b0;
                    if (t_idx == T_LEN-1) begin
                        t_idx <= 32'd0;
                        if (out_ch == C_OUT-1) begin
                            done  <= 1'b1;
                            state <= STATE_DONE;
                        end else begin
                            out_ch <= out_ch + 32'd1;
                            state  <= STATE_BIAS_ISSUE;
                        end
                    end else begin
                        t_idx <= t_idx + 32'd1;
                        state <= STATE_BIAS_ISSUE;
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
