`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// qhar_tiny_int8_top_mc
// ---------------------
// Multi-cycle Tiny INT8 inference top. This replaces the old monolithic
// "compute everything in one clock" synthesis shape with reusable engines:
//
//   input -> conv1d_engine_mc -> requantize_pipe -> relu_vec -> act_buf1
//   act_buf1 -> conv1d_engine_mc -> requantize_pipe -> relu_vec -> act_buf2
//   act_buf2 -> gap_engine_mc -> fc_engine -> argmax
//
// Memories keep the same channel-major flattening used by the old test-vector
// flow. Configuration writes are intentionally simple and board-agnostic.

module qhar_tiny_int8_top_mc #(
    parameter C_IN           = 2,
    parameter T_IN           = 16,
    parameter C1             = 4,
    parameter K1             = 3,
    parameter C2             = 5,
    parameter K2             = 3,
    parameter NUM_CLASSES    = 3,
    parameter DATA_WIDTH     = `INT8_WIDTH,
    parameter ACC_WIDTH      = `INT32_WIDTH,
    parameter PAR_OUT        = 1,
    parameter PAR_MAC        = 1,
    parameter CFG_ADDR_WIDTH = 16
) (
    input  wire clk,
    input  wire rst,
    input  wire start,

    input  wire cfg_we,
    input  wire [2:0] cfg_target,
    input  wire [CFG_ADDR_WIDTH-1:0] cfg_addr,
    input  wire signed [ACC_WIDTH-1:0] cfg_wdata,

    output reg  done,
    output reg  output_valid,
    output reg  [2:0] class_out,
    output wire signed [ACC_WIDTH-1:0] logit0_out,
    output wire signed [ACC_WIDTH-1:0] logit1_out,
    output wire signed [ACC_WIDTH-1:0] logit2_out
);

    localparam PAD1 = K1 / 2;
    localparam PAD2 = K2 / 2;

    localparam [2:0] CFG_INPUT      = 3'd0;
    localparam [2:0] CFG_CONV1_W    = 3'd1;
    localparam [2:0] CFG_CONV1_B    = 3'd2;
    localparam [2:0] CFG_CONV2_W    = 3'd3;
    localparam [2:0] CFG_CONV2_B    = 3'd4;
    localparam [2:0] CFG_FC_W       = 3'd5;
    localparam [2:0] CFG_FC_B       = 3'd6;
    localparam [2:0] CFG_REQUANT    = 3'd7;

    localparam S_IDLE       = 4'd0;
    localparam S_LOAD_CFG   = 4'd1;
    localparam S_CONV1_PREP = 4'd2;
    localparam S_CONV1_RUN  = 4'd3;
    localparam S_CONV1_POST = 4'd4;
    localparam S_CONV2_PREP = 4'd5;
    localparam S_CONV2_RUN  = 4'd6;
    localparam S_CONV2_POST = 4'd7;
    localparam S_GAP_PREP   = 4'd8;
    localparam S_GAP_RUN    = 4'd9;
    localparam S_FC_PREP    = 4'd10;
    localparam S_FC_RUN     = 4'd11;
    localparam S_ARGMAX     = 4'd12;
    localparam S_DONE       = 4'd13;

    reg [3:0] state;

    reg signed [DATA_WIDTH-1:0] input_mem        [0:(C_IN*T_IN)-1];
    reg signed [DATA_WIDTH-1:0] conv1_weight_mem [0:(C1*C_IN*K1)-1];
    reg signed [ACC_WIDTH-1:0]  conv1_bias_mem   [0:C1-1];
    reg signed [DATA_WIDTH-1:0] conv2_weight_mem [0:(C2*C1*K2)-1];
    reg signed [ACC_WIDTH-1:0]  conv2_bias_mem   [0:C2-1];
    reg signed [DATA_WIDTH-1:0] fc_weight_mem    [0:(NUM_CLASSES*C2)-1];
    reg signed [ACC_WIDTH-1:0]  fc_bias_mem      [0:NUM_CLASSES-1];

    reg signed [ACC_WIDTH-1:0]  conv1_requant_m;
    reg [7:0]                   conv1_requant_s;
    reg signed [ACC_WIDTH-1:0]  conv2_requant_m;
    reg [7:0]                   conv2_requant_s;
    reg signed [ACC_WIDTH-1:0]  gap_requant_m;
    reg [7:0]                   gap_requant_s;
    reg signed [ACC_WIDTH-1:0]  fc_requant_m;
    reg [7:0]                   fc_requant_s;

    wire signed [ACC_WIDTH-1:0] conv1_acc_mem [0:(C1*T_IN)-1];
    wire signed [ACC_WIDTH-1:0] conv2_acc_mem [0:(C2*T_IN)-1];
    reg  signed [DATA_WIDTH-1:0] conv1_relu_mem [0:(C1*T_IN)-1];
    reg  signed [DATA_WIDTH-1:0] conv2_relu_mem [0:(C2*T_IN)-1];
    wire signed [ACC_WIDTH-1:0] gap_avg_mem [0:C2-1];
    reg  signed [DATA_WIDTH-1:0] gap_int8_mem [0:C2-1];
    wire signed [ACC_WIDTH-1:0] fc_acc_mem [0:NUM_CLASSES-1];
    reg  signed [ACC_WIDTH-1:0] output_mem [0:NUM_CLASSES-1];

    reg conv1_start;
    reg conv2_start;
    reg gap_start;
    reg fc_start;
    reg fc_started;

    wire conv1_busy;
    wire conv1_done;
    wire conv2_busy;
    wire conv2_done;
    wire gap_busy;
    wire gap_done;
    wire fc_done;

    reg [31:0] post_read_idx;
    reg [31:0] post_write_idx;
    reg [31:0] prep_idx;

    wire post_active;
    wire [31:0] post_len;
    wire req_in_valid;
    wire req_in_ready;
    wire req_out_valid;
    wire req_out_ready;
    wire signed [ACC_WIDTH-1:0] req_acc_in;
    wire signed [ACC_WIDTH-1:0] req_multiplier;
    wire [7:0] req_shift;
    wire signed [DATA_WIDTH-1:0] req_y_out;
    wire signed [DATA_WIDTH-1:0] relu_in_vec;
    wire signed [DATA_WIDTH-1:0] relu_out_vec;

    integer clear_idx;
    integer arg_idx;
    reg signed [ACC_WIDTH-1:0] best_tmp;
    reg [31:0] best_idx_tmp;

    assign logit0_out = output_mem[0];
    assign logit1_out = output_mem[1];
    assign logit2_out = output_mem[2];

    assign post_active = (state == S_CONV1_POST) || (state == S_CONV2_POST);
    assign post_len = (state == S_CONV1_POST) ? (C1*T_IN) : (C2*T_IN);
    assign req_in_valid = post_active && (post_read_idx < post_len);
    assign req_acc_in = (state == S_CONV1_POST)
                      ? conv1_acc_mem[post_read_idx]
                      : conv2_acc_mem[post_read_idx];
    assign req_multiplier = (state == S_CONV1_POST)
                          ? conv1_requant_m
                          : conv2_requant_m;
    assign req_shift = (state == S_CONV1_POST)
                     ? conv1_requant_s
                     : conv2_requant_s;
    assign req_out_ready = 1'b1;
    assign relu_in_vec = req_y_out;

    function automatic signed [DATA_WIDTH-1:0] sat_int32_to_int8;
        input signed [ACC_WIDTH-1:0] x;
        begin
            if (x > 127) begin
                sat_int32_to_int8 = `INT8_SAT_MAX;
            end else if (x < -128) begin
                sat_int32_to_int8 = `INT8_SAT_MIN;
            end else begin
                sat_int32_to_int8 = x[DATA_WIDTH-1:0];
            end
        end
    endfunction

    conv1d_engine_mc #(
        .C_IN(C_IN),
        .C_OUT(C1),
        .T_LEN(T_IN),
        .K(K1),
        .PAD(PAD1),
        .STRIDE(1),
        .PAR_OUT(PAR_OUT),
        .PAR_MAC(PAR_MAC),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH)
    ) conv1_engine (
        .clk(clk),
        .rst(rst),
        .start(conv1_start),
        .busy(conv1_busy),
        .done(conv1_done),
        .act_mem(input_mem),
        .weight_mem(conv1_weight_mem),
        .bias_mem(conv1_bias_mem),
        .out_acc_mem(conv1_acc_mem)
    );

    conv1d_engine_mc #(
        .C_IN(C1),
        .C_OUT(C2),
        .T_LEN(T_IN),
        .K(K2),
        .PAD(PAD2),
        .STRIDE(1),
        .PAR_OUT(PAR_OUT),
        .PAR_MAC(PAR_MAC),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH)
    ) conv2_engine (
        .clk(clk),
        .rst(rst),
        .start(conv2_start),
        .busy(conv2_busy),
        .done(conv2_done),
        .act_mem(conv1_relu_mem),
        .weight_mem(conv2_weight_mem),
        .bias_mem(conv2_bias_mem),
        .out_acc_mem(conv2_acc_mem)
    );

    requantize_pipe #(
        .ACC_WIDTH(ACC_WIDTH),
        .DATA_WIDTH(DATA_WIDTH)
    ) requant_pipe (
        .clk(clk),
        .rst(rst),
        .in_valid(req_in_valid),
        .in_ready(req_in_ready),
        .acc_in(req_acc_in),
        .multiplier(req_multiplier),
        .shift(req_shift),
        .out_valid(req_out_valid),
        .out_ready(req_out_ready),
        .y_out(req_y_out)
    );

    relu_vec #(
        .LANES(1),
        .DATA_WIDTH(DATA_WIDTH)
    ) post_relu (
        .in_vec(relu_in_vec),
        .out_vec(relu_out_vec)
    );

    gap_engine_mc #(
        .C_IN(C2),
        .T_LEN(T_IN),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH)
    ) gap_engine (
        .clk(clk),
        .rst(rst),
        .start(gap_start),
        .busy(gap_busy),
        .done(gap_done),
        .act_mem(conv2_relu_mem),
        .gap_mem(gap_avg_mem)
    );

    fc_engine #(
        .IN_FEATURES(C2),
        .OUT_FEATURES(NUM_CLASSES),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH),
        .USE_EXTERNAL_MEM(1)
    ) fc_core (
        .clk(clk),
        .rst(rst),
        .start(fc_start),
        .done(fc_done),
        .external_input_mem(gap_int8_mem),
        .external_weight_mem(fc_weight_mem),
        .external_bias_mem(fc_bias_mem),
        .external_output_mem(fc_acc_mem)
    );

    always @(posedge clk) begin
        if (rst) begin
            state <= S_IDLE;
            conv1_start <= 1'b0;
            conv2_start <= 1'b0;
            gap_start <= 1'b0;
            fc_start <= 1'b0;
            fc_started <= 1'b0;
            done <= 1'b0;
            output_valid <= 1'b0;
            class_out <= 3'd0;
            post_read_idx <= 32'd0;
            post_write_idx <= 32'd0;
            prep_idx <= 32'd0;
            for (clear_idx = 0; clear_idx < C2; clear_idx = clear_idx + 1) begin
                gap_int8_mem[clear_idx] <= {DATA_WIDTH{1'b0}};
            end
            for (clear_idx = 0; clear_idx < NUM_CLASSES; clear_idx = clear_idx + 1) begin
                output_mem[clear_idx] <= {ACC_WIDTH{1'b0}};
            end
        end else begin
            conv1_start <= 1'b0;
            conv2_start <= 1'b0;
            gap_start <= 1'b0;
            fc_start <= 1'b0;

            if (cfg_we) begin
                case (cfg_target)
                    CFG_INPUT: begin
                        if (cfg_addr < C_IN*T_IN) begin
                            input_mem[cfg_addr] <= cfg_wdata[DATA_WIDTH-1:0];
                        end
                    end
                    CFG_CONV1_W: begin
                        if (cfg_addr < C1*C_IN*K1) begin
                            conv1_weight_mem[cfg_addr] <= cfg_wdata[DATA_WIDTH-1:0];
                        end
                    end
                    CFG_CONV1_B: begin
                        if (cfg_addr < C1) begin
                            conv1_bias_mem[cfg_addr] <= cfg_wdata;
                        end
                    end
                    CFG_CONV2_W: begin
                        if (cfg_addr < C2*C1*K2) begin
                            conv2_weight_mem[cfg_addr] <= cfg_wdata[DATA_WIDTH-1:0];
                        end
                    end
                    CFG_CONV2_B: begin
                        if (cfg_addr < C2) begin
                            conv2_bias_mem[cfg_addr] <= cfg_wdata;
                        end
                    end
                    CFG_FC_W: begin
                        if (cfg_addr < NUM_CLASSES*C2) begin
                            fc_weight_mem[cfg_addr] <= cfg_wdata[DATA_WIDTH-1:0];
                        end
                    end
                    CFG_FC_B: begin
                        if (cfg_addr < NUM_CLASSES) begin
                            fc_bias_mem[cfg_addr] <= cfg_wdata;
                        end
                    end
                    CFG_REQUANT: begin
                        case (cfg_addr[2:0])
                            3'd0: conv1_requant_m <= cfg_wdata;
                            3'd1: conv1_requant_s <= cfg_wdata[7:0];
                            3'd2: conv2_requant_m <= cfg_wdata;
                            3'd3: conv2_requant_s <= cfg_wdata[7:0];
                            3'd4: gap_requant_m <= cfg_wdata;
                            3'd5: gap_requant_s <= cfg_wdata[7:0];
                            3'd6: fc_requant_m <= cfg_wdata;
                            3'd7: fc_requant_s <= cfg_wdata[7:0];
                            default: ;
                        endcase
                    end
                    default: ;
                endcase
            end

            case (state)
                S_IDLE: begin
                    done <= 1'b0;
                    output_valid <= 1'b0;
                    if (start) begin
                        state <= S_LOAD_CFG;
                    end
                end

                S_LOAD_CFG: begin
                    state <= S_CONV1_PREP;
                end

                S_CONV1_PREP: begin
                    conv1_start <= 1'b1;
                    state <= S_CONV1_RUN;
                end

                S_CONV1_RUN: begin
                    if (conv1_done) begin
                        post_read_idx <= 32'd0;
                        post_write_idx <= 32'd0;
                        state <= S_CONV1_POST;
                    end
                end

                S_CONV1_POST: begin
                    if (req_in_ready && (post_read_idx < C1*T_IN)) begin
                        post_read_idx <= post_read_idx + 1'b1;
                    end
                    if (req_out_valid) begin
                        conv1_relu_mem[post_write_idx] <= relu_out_vec;
                        if (post_write_idx == (C1*T_IN)-1) begin
                            post_read_idx <= 32'd0;
                            post_write_idx <= 32'd0;
                            state <= S_CONV2_PREP;
                        end else begin
                            post_write_idx <= post_write_idx + 1'b1;
                        end
                    end
                end

                S_CONV2_PREP: begin
                    conv2_start <= 1'b1;
                    state <= S_CONV2_RUN;
                end

                S_CONV2_RUN: begin
                    if (conv2_done) begin
                        post_read_idx <= 32'd0;
                        post_write_idx <= 32'd0;
                        state <= S_CONV2_POST;
                    end
                end

                S_CONV2_POST: begin
                    if (req_in_ready && (post_read_idx < C2*T_IN)) begin
                        post_read_idx <= post_read_idx + 1'b1;
                    end
                    if (req_out_valid) begin
                        conv2_relu_mem[post_write_idx] <= relu_out_vec;
                        if (post_write_idx == (C2*T_IN)-1) begin
                            post_read_idx <= 32'd0;
                            post_write_idx <= 32'd0;
                            state <= S_GAP_PREP;
                        end else begin
                            post_write_idx <= post_write_idx + 1'b1;
                        end
                    end
                end

                S_GAP_PREP: begin
                    gap_start <= 1'b1;
                    state <= S_GAP_RUN;
                end

                S_GAP_RUN: begin
                    if (gap_done) begin
                        prep_idx <= 32'd0;
                        state <= S_FC_PREP;
                    end
                end

                S_FC_PREP: begin
                    gap_int8_mem[prep_idx] <= sat_int32_to_int8(gap_avg_mem[prep_idx]);
                    if (prep_idx == C2-1) begin
                        prep_idx <= 32'd0;
                        fc_started <= 1'b0;
                        state <= S_FC_RUN;
                    end else begin
                        prep_idx <= prep_idx + 1'b1;
                    end
                end

                S_FC_RUN: begin
                    if (!fc_started) begin
                        fc_start <= 1'b1;
                        fc_started <= 1'b1;
                    end else if (fc_done) begin
                        state <= S_ARGMAX;
                    end
                end

                S_ARGMAX: begin
                    best_tmp = fc_acc_mem[0];
                    best_idx_tmp = 32'd0;
                    for (arg_idx = 0; arg_idx < NUM_CLASSES; arg_idx = arg_idx + 1) begin
                        output_mem[arg_idx] <= fc_acc_mem[arg_idx];
                        if (fc_acc_mem[arg_idx] > best_tmp) begin
                            best_tmp = fc_acc_mem[arg_idx];
                            best_idx_tmp = arg_idx;
                        end
                    end
                    class_out <= best_idx_tmp[2:0];
                    done <= 1'b1;
                    output_valid <= 1'b1;
                    state <= S_DONE;
                end

                S_DONE: begin
                    done <= 1'b1;
                    output_valid <= 1'b1;
                    if (!start) begin
                        done <= 1'b0;
                        output_valid <= 1'b0;
                        state <= S_IDLE;
                    end
                end

                default: begin
                    state <= S_IDLE;
                    done <= 1'b0;
                    output_valid <= 1'b0;
                end
            endcase
        end
    end

endmodule
