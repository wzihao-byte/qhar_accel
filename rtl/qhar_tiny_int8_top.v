`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// qhar_tiny_int8_top
// -----------------
// A small INT8 inference datapath that mirrors a quantized TinyCSIConvNet:
//
//   input_int8
//     -> Conv1 (INT8 x INT8 -> INT32 acc + bias_int32)
//     -> requant (acc * M1) >>> S1, saturated to INT8
//     -> ReLU on INT8
//     -> Conv2 (INT8 x INT8 -> INT32 acc + bias_int32)
//     -> requant (acc * M2) >>> S2, saturated to INT8
//     -> ReLU on INT8
//     -> GAP (sum over time, divided to int32)
//     -> requant (gap_acc * Mg) >>> Sg, saturated to INT8
//     -> FC (INT8 x INT8 -> INT32 acc + bias_int32)
//     -> (optional) requant (acc * Mf) >>> Sf, saturated to INT8
//
// The module exposes internal arrays so testbenches can load deterministic
// vectors with $fopen + $fscanf, matching the existing tb_qhar_top pattern.
//
// Saturation, multiplier-shift requantization, signed multiplication, and
// arithmetic right shift use the same policy as rtl/requantize.v and
// rtl/sat_int8.v. The Python exporter
// python/export_test_vectors.py --tiny_int8_top
// generates bit-exact reference vectors using the same arithmetic.

module qhar_tiny_int8_top #(
    parameter C_IN        = 2,
    parameter T_IN        = 16,
    parameter C1          = 4,
    parameter K1          = 3,
    parameter C2          = 5,
    parameter K2          = 3,
    parameter NUM_CLASSES = 3,
    parameter DATA_WIDTH  = `INT8_WIDTH,
    parameter ACC_WIDTH   = `INT32_WIDTH,
    parameter REQUANT_FC  = 0,
    parameter REQUANT_ROUND = 0
) (
    input  wire clk,
    input  wire rst,
    input  wire start,
    input  wire cfg_we,
    input  wire [2:0] cfg_target,
    input  wire [7:0] cfg_addr,
    input  wire signed [ACC_WIDTH-1:0] cfg_wdata,
    output reg  done,
    output wire output_valid,
    output wire [2:0] class_out,
    output wire signed [ACC_WIDTH-1:0] logit0_out,
    output wire signed [ACC_WIDTH-1:0] logit1_out,
    output wire signed [ACC_WIDTH-1:0] logit2_out
);

    localparam PAD1 = K1 / 2;
    localparam PAD2 = K2 / 2;
    localparam signed [(2*ACC_WIDTH)-1:0] INT8_MAX_WIDE = 127;
    localparam signed [(2*ACC_WIDTH)-1:0] INT8_MIN_WIDE = -128;
    localparam [2:0] CFG_INPUT      = 3'd0;
    localparam [2:0] CFG_CONV1_W    = 3'd1;
    localparam [2:0] CFG_CONV1_B    = 3'd2;
    localparam [2:0] CFG_CONV2_W    = 3'd3;
    localparam [2:0] CFG_CONV2_B    = 3'd4;
    localparam [2:0] CFG_FC_W       = 3'd5;
    localparam [2:0] CFG_FC_B       = 3'd6;
    localparam [2:0] CFG_REQUANT    = 3'd7;

    // Inputs and weights (all signed INT8)
    reg signed [DATA_WIDTH-1:0] input_mem        [0:(C_IN*T_IN)-1];
    reg signed [DATA_WIDTH-1:0] conv1_weight_mem [0:(C1*C_IN*K1)-1];
    reg signed [ACC_WIDTH-1:0]  conv1_bias_mem   [0:C1-1];
    reg signed [DATA_WIDTH-1:0] conv2_weight_mem [0:(C2*C1*K2)-1];
    reg signed [ACC_WIDTH-1:0]  conv2_bias_mem   [0:C2-1];
    reg signed [DATA_WIDTH-1:0] fc_weight_mem    [0:(NUM_CLASSES*C2)-1];
    reg signed [ACC_WIDTH-1:0]  fc_bias_mem      [0:NUM_CLASSES-1];

    // Per-layer requantization parameters (M is signed INT32, S is unsigned)
    reg signed [ACC_WIDTH-1:0]  conv1_requant_m;
    reg [7:0]                   conv1_requant_s;
    reg signed [ACC_WIDTH-1:0]  conv2_requant_m;
    reg [7:0]                   conv2_requant_s;
    reg signed [ACC_WIDTH-1:0]  gap_requant_m;
    reg [7:0]                   gap_requant_s;
    reg signed [ACC_WIDTH-1:0]  fc_requant_m;
    reg [7:0]                   fc_requant_s;

    // Internal debug and activation memories
    reg signed [ACC_WIDTH-1:0]  conv1_acc_mem     [0:(C1*T_IN)-1];
    reg signed [DATA_WIDTH-1:0] conv1_requant_mem [0:(C1*T_IN)-1];
    reg signed [DATA_WIDTH-1:0] conv1_relu_mem    [0:(C1*T_IN)-1];
    reg signed [ACC_WIDTH-1:0]  conv2_acc_mem     [0:(C2*T_IN)-1];
    reg signed [DATA_WIDTH-1:0] conv2_requant_mem [0:(C2*T_IN)-1];
    reg signed [DATA_WIDTH-1:0] conv2_relu_mem    [0:(C2*T_IN)-1];
    reg signed [ACC_WIDTH-1:0]  gap_sum_mem       [0:C2-1];
    reg signed [DATA_WIDTH-1:0] gap_mem           [0:C2-1];
    reg signed [DATA_WIDTH-1:0] gap_int8_mem      [0:C2-1];
    reg signed [ACC_WIDTH-1:0]  fc_acc_mem        [0:NUM_CLASSES-1];
    reg signed [ACC_WIDTH-1:0]  logits_mem        [0:NUM_CLASSES-1];
    reg signed [ACC_WIDTH-1:0]  output_mem        [0:NUM_CLASSES-1];

    integer out_ch, in_ch, t_idx, k_idx, class_idx, mid_idx, in_t, clear_idx;
    reg signed [ACC_WIDTH-1:0]            acc_tmp;
    reg signed [(2*DATA_WIDTH)-1:0]       prod_tmp;
    reg signed [(2*ACC_WIDTH)-1:0]        scaled_tmp;
    reg signed [(2*ACC_WIDTH)-1:0]        shifted_tmp;
    reg signed [DATA_WIDTH-1:0]           sat_tmp;
    reg signed [ACC_WIDTH-1:0]            gap_acc;

    assign output_valid = done;
    assign logit0_out = output_mem[0];
    assign logit1_out = output_mem[1];
    assign logit2_out = output_mem[2];
    assign class_out =
        ((output_mem[0] >= output_mem[1]) && (output_mem[0] >= output_mem[2])) ? 3'd0 :
        ((output_mem[1] >= output_mem[2]) ? 3'd1 : 3'd2);

    // Apply (acc * M) >>> S, optionally with pre-shift rounding, then saturate.
    function automatic signed [DATA_WIDTH-1:0] requant_acc_to_int8;
        input signed [ACC_WIDTH-1:0]  acc_in;
        input signed [ACC_WIDTH-1:0]  multiplier;
        input [7:0]                   shift;
        reg   signed [(2*ACC_WIDTH)-1:0] scaled_local;
        reg   signed [(2*ACC_WIDTH)-1:0] shifted_local;
        begin
            scaled_local  = acc_in * multiplier;
            if ((REQUANT_ROUND != 0) && (shift != 8'd0)) begin
                scaled_local = scaled_local +
                    ($signed({{((2*ACC_WIDTH)-1){1'b0}}, 1'b1}) <<< (shift - 8'd1));
            end
            shifted_local = scaled_local >>> shift;
            if (shifted_local > INT8_MAX_WIDE) begin
                requant_acc_to_int8 = `INT8_SAT_MAX;
            end else if (shifted_local < INT8_MIN_WIDE) begin
                requant_acc_to_int8 = `INT8_SAT_MIN;
            end else begin
                requant_acc_to_int8 = shifted_local[DATA_WIDTH-1:0];
            end
        end
    endfunction

    // ReLU on signed INT8
    function automatic signed [DATA_WIDTH-1:0] relu_int8;
        input signed [DATA_WIDTH-1:0] x;
        begin
            relu_int8 = (x < 0) ? {DATA_WIDTH{1'b0}} : x;
        end
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            done <= 1'b0;
            for (clear_idx = 0; clear_idx < C1*T_IN; clear_idx = clear_idx + 1) begin
                conv1_acc_mem[clear_idx] <= {ACC_WIDTH{1'b0}};
                conv1_requant_mem[clear_idx] <= {DATA_WIDTH{1'b0}};
                conv1_relu_mem[clear_idx] <= {DATA_WIDTH{1'b0}};
            end
            for (clear_idx = 0; clear_idx < C2*T_IN; clear_idx = clear_idx + 1) begin
                conv2_acc_mem[clear_idx] <= {ACC_WIDTH{1'b0}};
                conv2_requant_mem[clear_idx] <= {DATA_WIDTH{1'b0}};
                conv2_relu_mem[clear_idx] <= {DATA_WIDTH{1'b0}};
            end
            for (clear_idx = 0; clear_idx < C2; clear_idx = clear_idx + 1) begin
                gap_sum_mem[clear_idx] <= {ACC_WIDTH{1'b0}};
                gap_mem[clear_idx] <= {DATA_WIDTH{1'b0}};
                gap_int8_mem[clear_idx] <= {DATA_WIDTH{1'b0}};
            end
            for (clear_idx = 0; clear_idx < NUM_CLASSES; clear_idx = clear_idx + 1) begin
                fc_acc_mem[clear_idx] <= {ACC_WIDTH{1'b0}};
                logits_mem[clear_idx] <= {ACC_WIDTH{1'b0}};
                output_mem[clear_idx] <= {ACC_WIDTH{1'b0}};
            end
        end else begin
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

            if (start && !done) begin
                // ----- Conv1: INT8 -> INT32 -> requant -> INT8 -> ReLU -----
                for (out_ch = 0; out_ch < C1; out_ch = out_ch + 1) begin
                    for (t_idx = 0; t_idx < T_IN; t_idx = t_idx + 1) begin
                        acc_tmp = conv1_bias_mem[out_ch];
                        for (in_ch = 0; in_ch < C_IN; in_ch = in_ch + 1) begin
                            for (k_idx = 0; k_idx < K1; k_idx = k_idx + 1) begin
                                in_t = t_idx + k_idx - PAD1;
                                if ((in_t >= 0) && (in_t < T_IN)) begin
                                    prod_tmp = input_mem[(in_ch*T_IN)+in_t]
                                             * conv1_weight_mem[((out_ch*C_IN+in_ch)*K1)+k_idx];
                                    acc_tmp = acc_tmp +
                                        {{(ACC_WIDTH-(2*DATA_WIDTH)){prod_tmp[(2*DATA_WIDTH)-1]}},
                                         prod_tmp};
                                end
                            end
                        end
                        conv1_acc_mem[(out_ch*T_IN)+t_idx] = acc_tmp;
                        sat_tmp = requant_acc_to_int8(acc_tmp, conv1_requant_m, conv1_requant_s);
                        conv1_requant_mem[(out_ch*T_IN)+t_idx] = sat_tmp;
                        conv1_relu_mem[(out_ch*T_IN)+t_idx] = relu_int8(sat_tmp);
                    end
                end

                // ----- Conv2: INT8 -> INT32 -> requant -> INT8 -> ReLU -----
                for (out_ch = 0; out_ch < C2; out_ch = out_ch + 1) begin
                    for (t_idx = 0; t_idx < T_IN; t_idx = t_idx + 1) begin
                        acc_tmp = conv2_bias_mem[out_ch];
                        for (in_ch = 0; in_ch < C1; in_ch = in_ch + 1) begin
                            for (k_idx = 0; k_idx < K2; k_idx = k_idx + 1) begin
                                in_t = t_idx + k_idx - PAD2;
                                if ((in_t >= 0) && (in_t < T_IN)) begin
                                    prod_tmp = conv1_relu_mem[(in_ch*T_IN)+in_t]
                                             * conv2_weight_mem[((out_ch*C1+in_ch)*K2)+k_idx];
                                    acc_tmp = acc_tmp +
                                        {{(ACC_WIDTH-(2*DATA_WIDTH)){prod_tmp[(2*DATA_WIDTH)-1]}},
                                         prod_tmp};
                                end
                            end
                        end
                        conv2_acc_mem[(out_ch*T_IN)+t_idx] = acc_tmp;
                        sat_tmp = requant_acc_to_int8(acc_tmp, conv2_requant_m, conv2_requant_s);
                        conv2_requant_mem[(out_ch*T_IN)+t_idx] = sat_tmp;
                        conv2_relu_mem[(out_ch*T_IN)+t_idx] = relu_int8(sat_tmp);
                    end
                end

                // ----- GAP: sum over time, then requant to INT8 -----
                for (out_ch = 0; out_ch < C2; out_ch = out_ch + 1) begin
                    gap_acc = {ACC_WIDTH{1'b0}};
                    for (t_idx = 0; t_idx < T_IN; t_idx = t_idx + 1) begin
                        gap_acc = gap_acc +
                            {{(ACC_WIDTH-DATA_WIDTH){conv2_relu_mem[(out_ch*T_IN)+t_idx][DATA_WIDTH-1]}},
                             conv2_relu_mem[(out_ch*T_IN)+t_idx]};
                    end
                    gap_sum_mem[out_ch] = gap_acc;
                    sat_tmp = requant_acc_to_int8(gap_acc, gap_requant_m, gap_requant_s);
                    gap_mem[out_ch] = sat_tmp;
                    gap_int8_mem[out_ch] = sat_tmp;
                end

                // ----- FC: INT8 -> INT32 -> (optional requant) -----
                for (class_idx = 0; class_idx < NUM_CLASSES; class_idx = class_idx + 1) begin
                    acc_tmp = fc_bias_mem[class_idx];
                    for (mid_idx = 0; mid_idx < C2; mid_idx = mid_idx + 1) begin
                        prod_tmp = gap_int8_mem[mid_idx] *
                                   fc_weight_mem[(class_idx*C2)+mid_idx];
                        acc_tmp = acc_tmp +
                            {{(ACC_WIDTH-(2*DATA_WIDTH)){prod_tmp[(2*DATA_WIDTH)-1]}},
                             prod_tmp};
                    end
                    fc_acc_mem[class_idx] = acc_tmp;
                    if (REQUANT_FC != 0) begin
                        sat_tmp = requant_acc_to_int8(acc_tmp, fc_requant_m, fc_requant_s);
                        logits_mem[class_idx] =
                            {{(ACC_WIDTH-DATA_WIDTH){sat_tmp[DATA_WIDTH-1]}}, sat_tmp};
                    end else begin
                        logits_mem[class_idx] = acc_tmp;
                    end
                    output_mem[class_idx] = logits_mem[class_idx];
                end

                done <= 1'b1;
            end else if (!start) begin
                done <= 1'b0;
            end
        end
    end

endmodule
