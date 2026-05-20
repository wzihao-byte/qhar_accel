`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// hw_tcn_csi_top_mc
// -----------------
// First full HWTcnCSI runtime-loadable top for end-to-end golden-vector
// verification. This version keeps the external IP-style cfg/start/done/output
// contract stable while using behavioral layer loops internally. It is intended
// as the Phase-3 functional closure target before replacing each stage with the
// BRAM-port engines already verified at block level.

module hw_tcn_csi_top_mc #(
    parameter C_IN        = 90,
    parameter T_LEN       = 250,
    parameter STEM_C      = 32,
    parameter BLOCK1_C    = 32,
    parameter BLOCK2_C    = 48,
    parameter BLOCK3_C    = 64,
    parameter NUM_CLASSES = 7,
    parameter DATA_WIDTH  = `INT8_WIDTH,
    parameter ACC_WIDTH   = `INT32_WIDTH,
    parameter CFG_ADDR_WIDTH = 16
) (
    input  wire                              clk,
    input  wire                              rst,
    input  wire                              start,

    input  wire                              cfg_we,
    input  wire [4:0]                        cfg_target,
    input  wire [CFG_ADDR_WIDTH-1:0]         cfg_addr,
    input  wire signed [ACC_WIDTH-1:0]       cfg_wdata,

    output reg                               done,
    output reg                               output_valid,
    output reg  [2:0]                        class_out,
    output reg  signed [DATA_WIDTH-1:0]      logit0_out,
    output reg  signed [DATA_WIDTH-1:0]      logit1_out,
    output reg  signed [DATA_WIDTH-1:0]      logit2_out,
    output reg  signed [DATA_WIDTH-1:0]      logit3_out,
    output reg  signed [DATA_WIDTH-1:0]      logit4_out,
    output reg  signed [DATA_WIDTH-1:0]      logit5_out,
    output reg  signed [DATA_WIDTH-1:0]      logit6_out
);

    localparam INPUT_DEPTH     = C_IN * T_LEN;
    localparam STEM_W_DEPTH    = STEM_C * C_IN * 5;
    localparam STEM_DEPTH      = STEM_C * T_LEN;
    localparam B1_DW_W_DEPTH   = BLOCK1_C * 3;
    localparam B1_PW_W_DEPTH   = BLOCK1_C * BLOCK1_C;
    localparam B1_DEPTH        = BLOCK1_C * T_LEN;
    localparam B2_DW_W_DEPTH   = BLOCK1_C * 3;
    localparam B2_PW_W_DEPTH   = BLOCK2_C * BLOCK1_C;
    localparam B2_DW_DEPTH     = BLOCK1_C * T_LEN;
    localparam B2_DEPTH        = BLOCK2_C * T_LEN;
    localparam B3_DW_W_DEPTH   = BLOCK2_C * 3;
    localparam B3_PW_W_DEPTH   = BLOCK3_C * BLOCK2_C;
    localparam B3_DW_DEPTH     = BLOCK2_C * T_LEN;
    localparam B3_DEPTH        = BLOCK3_C * T_LEN;
    localparam FC_W_DEPTH      = NUM_CLASSES * BLOCK3_C;

    localparam [4:0] CFG_INPUT     = 5'd0;
    localparam [4:0] CFG_STEM_W    = 5'd1;
    localparam [4:0] CFG_STEM_B    = 5'd2;
    localparam [4:0] CFG_B1_DW_W   = 5'd3;
    localparam [4:0] CFG_B1_DW_B   = 5'd4;
    localparam [4:0] CFG_B1_PW_W   = 5'd5;
    localparam [4:0] CFG_B1_PW_B   = 5'd6;
    localparam [4:0] CFG_B2_DW_W   = 5'd7;
    localparam [4:0] CFG_B2_DW_B   = 5'd8;
    localparam [4:0] CFG_B2_PW_W   = 5'd9;
    localparam [4:0] CFG_B2_PW_B   = 5'd10;
    localparam [4:0] CFG_B3_DW_W   = 5'd11;
    localparam [4:0] CFG_B3_DW_B   = 5'd12;
    localparam [4:0] CFG_B3_PW_W   = 5'd13;
    localparam [4:0] CFG_B3_PW_B   = 5'd14;
    localparam [4:0] CFG_FC_W      = 5'd15;
    localparam [4:0] CFG_FC_B      = 5'd16;
    localparam [4:0] CFG_REQUANT   = 5'd17;

    reg signed [DATA_WIDTH-1:0] input_mem [0:INPUT_DEPTH-1];
    reg signed [DATA_WIDTH-1:0] stem_w_mem [0:STEM_W_DEPTH-1];
    reg signed [ACC_WIDTH-1:0]  stem_b_mem [0:STEM_C-1];
    reg signed [DATA_WIDTH-1:0] b1_dw_w_mem [0:B1_DW_W_DEPTH-1];
    reg signed [ACC_WIDTH-1:0]  b1_dw_b_mem [0:BLOCK1_C-1];
    reg signed [DATA_WIDTH-1:0] b1_pw_w_mem [0:B1_PW_W_DEPTH-1];
    reg signed [ACC_WIDTH-1:0]  b1_pw_b_mem [0:BLOCK1_C-1];
    reg signed [DATA_WIDTH-1:0] b2_dw_w_mem [0:B2_DW_W_DEPTH-1];
    reg signed [ACC_WIDTH-1:0]  b2_dw_b_mem [0:BLOCK1_C-1];
    reg signed [DATA_WIDTH-1:0] b2_pw_w_mem [0:B2_PW_W_DEPTH-1];
    reg signed [ACC_WIDTH-1:0]  b2_pw_b_mem [0:BLOCK2_C-1];
    reg signed [DATA_WIDTH-1:0] b3_dw_w_mem [0:B3_DW_W_DEPTH-1];
    reg signed [ACC_WIDTH-1:0]  b3_dw_b_mem [0:BLOCK2_C-1];
    reg signed [DATA_WIDTH-1:0] b3_pw_w_mem [0:B3_PW_W_DEPTH-1];
    reg signed [ACC_WIDTH-1:0]  b3_pw_b_mem [0:BLOCK3_C-1];
    reg signed [DATA_WIDTH-1:0] fc_w_mem [0:FC_W_DEPTH-1];
    reg signed [ACC_WIDTH-1:0]  fc_b_mem [0:NUM_CLASSES-1];

    reg signed [ACC_WIDTH-1:0] req_m [0:13];
    reg [7:0]                  req_s [0:13];

    reg signed [DATA_WIDTH-1:0] stem_act [0:STEM_DEPTH-1];
    reg signed [DATA_WIDTH-1:0] b1_dw_act [0:B1_DEPTH-1];
    reg signed [DATA_WIDTH-1:0] b1_pw_act [0:B1_DEPTH-1];
    reg signed [DATA_WIDTH-1:0] b1_res_act [0:B1_DEPTH-1];
    reg signed [DATA_WIDTH-1:0] b1_relu_act [0:B1_DEPTH-1];
    reg signed [DATA_WIDTH-1:0] b2_dw_act [0:B2_DW_DEPTH-1];
    reg signed [DATA_WIDTH-1:0] b2_pw_act [0:B2_DEPTH-1];
    reg signed [DATA_WIDTH-1:0] b2_relu_act [0:B2_DEPTH-1];
    reg signed [DATA_WIDTH-1:0] b3_dw_act [0:B3_DW_DEPTH-1];
    reg signed [DATA_WIDTH-1:0] b3_pw_act [0:B3_DEPTH-1];
    reg signed [DATA_WIDTH-1:0] b3_relu_act [0:B3_DEPTH-1];
    reg signed [DATA_WIDTH-1:0] gap_act [0:BLOCK3_C-1];
    reg signed [DATA_WIDTH-1:0] logits [0:NUM_CLASSES-1];

    reg busy;
    integer out_ch;
    integer in_ch;
    integer t_idx;
    integer k_idx;
    integer in_t;
    integer idx;
    integer class_idx;
    integer feat_idx;
    reg signed [ACC_WIDTH-1:0] acc;
    reg signed [ACC_WIDTH-1:0] best_val;
    reg [2:0] best_idx;

    always @(posedge clk) begin
        if (rst) begin
            done <= 1'b0;
            output_valid <= 1'b0;
            class_out <= 3'd0;
            logit0_out <= {DATA_WIDTH{1'b0}};
            logit1_out <= {DATA_WIDTH{1'b0}};
            logit2_out <= {DATA_WIDTH{1'b0}};
            logit3_out <= {DATA_WIDTH{1'b0}};
            logit4_out <= {DATA_WIDTH{1'b0}};
            logit5_out <= {DATA_WIDTH{1'b0}};
            logit6_out <= {DATA_WIDTH{1'b0}};
            busy <= 1'b0;
            for (idx = 0; idx < 14; idx = idx + 1) begin
                req_m[idx] <= {ACC_WIDTH{1'b0}};
                req_s[idx] <= 8'd0;
            end
        end else begin
            if (cfg_we) begin
                case (cfg_target)
                    CFG_INPUT:   input_mem[cfg_addr] <= cfg_wdata[DATA_WIDTH-1:0];
                    CFG_STEM_W:  stem_w_mem[cfg_addr] <= cfg_wdata[DATA_WIDTH-1:0];
                    CFG_STEM_B:  stem_b_mem[cfg_addr] <= cfg_wdata;
                    CFG_B1_DW_W: b1_dw_w_mem[cfg_addr] <= cfg_wdata[DATA_WIDTH-1:0];
                    CFG_B1_DW_B: b1_dw_b_mem[cfg_addr] <= cfg_wdata;
                    CFG_B1_PW_W: b1_pw_w_mem[cfg_addr] <= cfg_wdata[DATA_WIDTH-1:0];
                    CFG_B1_PW_B: b1_pw_b_mem[cfg_addr] <= cfg_wdata;
                    CFG_B2_DW_W: b2_dw_w_mem[cfg_addr] <= cfg_wdata[DATA_WIDTH-1:0];
                    CFG_B2_DW_B: b2_dw_b_mem[cfg_addr] <= cfg_wdata;
                    CFG_B2_PW_W: b2_pw_w_mem[cfg_addr] <= cfg_wdata[DATA_WIDTH-1:0];
                    CFG_B2_PW_B: b2_pw_b_mem[cfg_addr] <= cfg_wdata;
                    CFG_B3_DW_W: b3_dw_w_mem[cfg_addr] <= cfg_wdata[DATA_WIDTH-1:0];
                    CFG_B3_DW_B: b3_dw_b_mem[cfg_addr] <= cfg_wdata;
                    CFG_B3_PW_W: b3_pw_w_mem[cfg_addr] <= cfg_wdata[DATA_WIDTH-1:0];
                    CFG_B3_PW_B: b3_pw_b_mem[cfg_addr] <= cfg_wdata;
                    CFG_FC_W:    fc_w_mem[cfg_addr] <= cfg_wdata[DATA_WIDTH-1:0];
                    CFG_FC_B:    fc_b_mem[cfg_addr] <= cfg_wdata;
                    CFG_REQUANT: begin
                        if (cfg_addr[0] == 1'b0) begin
                            req_m[cfg_addr[4:1]] <= cfg_wdata;
                        end else begin
                            req_s[cfg_addr[4:1]] <= cfg_wdata[7:0];
                        end
                    end
                    default: ;
                endcase
            end

            if (start && !busy) begin
                busy <= 1'b1;
                done <= 1'b0;
                output_valid <= 1'b0;

                run_stem;
                run_block1;
                run_block2;
                run_block3;
                run_gap_fc;

                logit0_out <= logits[0];
                logit1_out <= logits[1];
                logit2_out <= logits[2];
                logit3_out <= logits[3];
                logit4_out <= logits[4];
                logit5_out <= logits[5];
                logit6_out <= logits[6];
                class_out <= best_idx;
                done <= 1'b1;
                output_valid <= 1'b1;
            end else if (!start) begin
                busy <= 1'b0;
                if (done) begin
                    done <= 1'b0;
                    output_valid <= 1'b0;
                end
            end
        end
    end

    function automatic signed [DATA_WIDTH-1:0] requant_i8_round;
        input signed [ACC_WIDTH-1:0] acc_in;
        input signed [ACC_WIDTH-1:0] multiplier;
        input [7:0] shift;
        reg signed [(2*ACC_WIDTH)-1:0] scaled;
        reg signed [(2*ACC_WIDTH)-1:0] rounded;
        reg signed [(2*ACC_WIDTH)-1:0] shifted;
        begin
            scaled = acc_in * multiplier;
            if (shift != 8'd0) begin
                rounded = scaled + ($signed({{((2*ACC_WIDTH)-1){1'b0}}, 1'b1}) <<< (shift - 8'd1));
            end else begin
                rounded = scaled;
            end
            shifted = rounded >>> shift;
            if (shifted > 127) begin
                requant_i8_round = `INT8_SAT_MAX;
            end else if (shifted < -128) begin
                requant_i8_round = `INT8_SAT_MIN;
            end else begin
                requant_i8_round = shifted[DATA_WIDTH-1:0];
            end
        end
    endfunction

    function automatic signed [DATA_WIDTH-1:0] relu_i8;
        input signed [DATA_WIDTH-1:0] x;
        begin
            relu_i8 = x < 0 ? {DATA_WIDTH{1'b0}} : x;
        end
    endfunction

    function automatic signed [ACC_WIDTH-1:0] i8_to_acc;
        input signed [DATA_WIDTH-1:0] x;
        begin
            i8_to_acc = {{(ACC_WIDTH-DATA_WIDTH){x[DATA_WIDTH-1]}}, x};
        end
    endfunction

    function automatic signed [DATA_WIDTH-1:0] residual_round_i8;
        input signed [DATA_WIDTH-1:0] left_in;
        input signed [DATA_WIDTH-1:0] right_in;
        input signed [ACC_WIDTH-1:0] left_m;
        input [7:0] left_s;
        input signed [ACC_WIDTH-1:0] right_m;
        input [7:0] right_s;
        reg signed [(2*ACC_WIDTH)-1:0] left_scaled;
        reg signed [(2*ACC_WIDTH)-1:0] right_scaled;
        reg signed [(2*ACC_WIDTH)-1:0] left_shifted;
        reg signed [(2*ACC_WIDTH)-1:0] right_shifted;
        reg signed [(2*ACC_WIDTH):0] sum_shifted;
        begin
            left_scaled = i8_to_acc(left_in) * left_m;
            right_scaled = i8_to_acc(right_in) * right_m;
            if (left_s != 8'd0) begin
                left_scaled = left_scaled + ($signed({{((2*ACC_WIDTH)-1){1'b0}}, 1'b1}) <<< (left_s - 8'd1));
            end
            if (right_s != 8'd0) begin
                right_scaled = right_scaled + ($signed({{((2*ACC_WIDTH)-1){1'b0}}, 1'b1}) <<< (right_s - 8'd1));
            end
            left_shifted = left_scaled >>> left_s;
            right_shifted = right_scaled >>> right_s;
            sum_shifted = {left_shifted[(2*ACC_WIDTH)-1], left_shifted}
                        + {right_shifted[(2*ACC_WIDTH)-1], right_shifted};
            if (sum_shifted > 127) begin
                residual_round_i8 = `INT8_SAT_MAX;
            end else if (sum_shifted < -128) begin
                residual_round_i8 = `INT8_SAT_MIN;
            end else begin
                residual_round_i8 = sum_shifted[DATA_WIDTH-1:0];
            end
        end
    endfunction

    task run_stem;
        begin
            for (out_ch = 0; out_ch < STEM_C; out_ch = out_ch + 1) begin
                for (t_idx = 0; t_idx < T_LEN; t_idx = t_idx + 1) begin
                    acc = stem_b_mem[out_ch];
                    for (in_ch = 0; in_ch < C_IN; in_ch = in_ch + 1) begin
                        for (k_idx = 0; k_idx < 5; k_idx = k_idx + 1) begin
                            in_t = t_idx + k_idx - 2;
                            if ((in_t >= 0) && (in_t < T_LEN)) begin
                                acc = acc
                                    + input_mem[(in_ch*T_LEN)+in_t]
                                    * stem_w_mem[((out_ch*C_IN+in_ch)*5)+k_idx];
                            end
                        end
                    end
                    stem_act[(out_ch*T_LEN)+t_idx] =
                        relu_i8(requant_i8_round(acc, req_m[0], req_s[0]));
                end
            end
        end
    endtask

    task run_block1;
        begin
            for (out_ch = 0; out_ch < BLOCK1_C; out_ch = out_ch + 1) begin
                for (t_idx = 0; t_idx < T_LEN; t_idx = t_idx + 1) begin
                    acc = b1_dw_b_mem[out_ch];
                    for (k_idx = 0; k_idx < 3; k_idx = k_idx + 1) begin
                        in_t = t_idx + k_idx - 1;
                        if ((in_t >= 0) && (in_t < T_LEN)) begin
                            acc = acc
                                + stem_act[(out_ch*T_LEN)+in_t]
                                * b1_dw_w_mem[(out_ch*3)+k_idx];
                        end
                    end
                    b1_dw_act[(out_ch*T_LEN)+t_idx] =
                        requant_i8_round(acc, req_m[1], req_s[1]);
                end
            end

            for (out_ch = 0; out_ch < BLOCK1_C; out_ch = out_ch + 1) begin
                for (t_idx = 0; t_idx < T_LEN; t_idx = t_idx + 1) begin
                    acc = b1_pw_b_mem[out_ch];
                    for (in_ch = 0; in_ch < BLOCK1_C; in_ch = in_ch + 1) begin
                        acc = acc
                            + b1_dw_act[(in_ch*T_LEN)+t_idx]
                            * b1_pw_w_mem[(out_ch*BLOCK1_C)+in_ch];
                    end
                    b1_pw_act[(out_ch*T_LEN)+t_idx] =
                        requant_i8_round(acc, req_m[2], req_s[2]);
                    b1_res_act[(out_ch*T_LEN)+t_idx] =
                        residual_round_i8(
                            b1_pw_act[(out_ch*T_LEN)+t_idx],
                            stem_act[(out_ch*T_LEN)+t_idx],
                            req_m[3],
                            req_s[3],
                            req_m[4],
                            req_s[4]
                        );
                    b1_relu_act[(out_ch*T_LEN)+t_idx] =
                        requant_i8_round(i8_to_acc(relu_i8(b1_res_act[(out_ch*T_LEN)+t_idx])),
                                         req_m[5],
                                         req_s[5]);
                end
            end
        end
    endtask

    task run_block2;
        begin
            for (out_ch = 0; out_ch < BLOCK1_C; out_ch = out_ch + 1) begin
                for (t_idx = 0; t_idx < T_LEN; t_idx = t_idx + 1) begin
                    acc = b2_dw_b_mem[out_ch];
                    for (k_idx = 0; k_idx < 3; k_idx = k_idx + 1) begin
                        in_t = t_idx + ((k_idx - 1) * 2);
                        if ((in_t >= 0) && (in_t < T_LEN)) begin
                            acc = acc
                                + b1_relu_act[(out_ch*T_LEN)+in_t]
                                * b2_dw_w_mem[(out_ch*3)+k_idx];
                        end
                    end
                    b2_dw_act[(out_ch*T_LEN)+t_idx] =
                        requant_i8_round(acc, req_m[6], req_s[6]);
                end
            end

            for (out_ch = 0; out_ch < BLOCK2_C; out_ch = out_ch + 1) begin
                for (t_idx = 0; t_idx < T_LEN; t_idx = t_idx + 1) begin
                    acc = b2_pw_b_mem[out_ch];
                    for (in_ch = 0; in_ch < BLOCK1_C; in_ch = in_ch + 1) begin
                        acc = acc
                            + b2_dw_act[(in_ch*T_LEN)+t_idx]
                            * b2_pw_w_mem[(out_ch*BLOCK1_C)+in_ch];
                    end
                    b2_pw_act[(out_ch*T_LEN)+t_idx] =
                        requant_i8_round(acc, req_m[7], req_s[7]);
                    b2_relu_act[(out_ch*T_LEN)+t_idx] =
                        requant_i8_round(i8_to_acc(relu_i8(b2_pw_act[(out_ch*T_LEN)+t_idx])),
                                         req_m[8],
                                         req_s[8]);
                end
            end
        end
    endtask

    task run_block3;
        begin
            for (out_ch = 0; out_ch < BLOCK2_C; out_ch = out_ch + 1) begin
                for (t_idx = 0; t_idx < T_LEN; t_idx = t_idx + 1) begin
                    acc = b3_dw_b_mem[out_ch];
                    for (k_idx = 0; k_idx < 3; k_idx = k_idx + 1) begin
                        in_t = t_idx + ((k_idx - 1) * 4);
                        if ((in_t >= 0) && (in_t < T_LEN)) begin
                            acc = acc
                                + b2_relu_act[(out_ch*T_LEN)+in_t]
                                * b3_dw_w_mem[(out_ch*3)+k_idx];
                        end
                    end
                    b3_dw_act[(out_ch*T_LEN)+t_idx] =
                        requant_i8_round(acc, req_m[9], req_s[9]);
                end
            end

            for (out_ch = 0; out_ch < BLOCK3_C; out_ch = out_ch + 1) begin
                for (t_idx = 0; t_idx < T_LEN; t_idx = t_idx + 1) begin
                    acc = b3_pw_b_mem[out_ch];
                    for (in_ch = 0; in_ch < BLOCK2_C; in_ch = in_ch + 1) begin
                        acc = acc
                            + b3_dw_act[(in_ch*T_LEN)+t_idx]
                            * b3_pw_w_mem[(out_ch*BLOCK2_C)+in_ch];
                    end
                    b3_pw_act[(out_ch*T_LEN)+t_idx] =
                        requant_i8_round(acc, req_m[10], req_s[10]);
                    b3_relu_act[(out_ch*T_LEN)+t_idx] =
                        requant_i8_round(i8_to_acc(relu_i8(b3_pw_act[(out_ch*T_LEN)+t_idx])),
                                         req_m[11],
                                         req_s[11]);
                end
            end
        end
    endtask

    task run_gap_fc;
        begin
            for (out_ch = 0; out_ch < BLOCK3_C; out_ch = out_ch + 1) begin
                acc = 32'sd0;
                for (t_idx = 0; t_idx < T_LEN; t_idx = t_idx + 1) begin
                    acc = acc + i8_to_acc(b3_relu_act[(out_ch*T_LEN)+t_idx]);
                end
                gap_act[out_ch] = requant_i8_round(acc, req_m[12], req_s[12]);
            end

            for (class_idx = 0; class_idx < NUM_CLASSES; class_idx = class_idx + 1) begin
                acc = fc_b_mem[class_idx];
                for (feat_idx = 0; feat_idx < BLOCK3_C; feat_idx = feat_idx + 1) begin
                    acc = acc
                        + gap_act[feat_idx]
                        * fc_w_mem[(class_idx*BLOCK3_C)+feat_idx];
                end
                logits[class_idx] = requant_i8_round(acc, req_m[13], req_s[13]);
            end

            best_idx = 3'd0;
            best_val = i8_to_acc(logits[0]);
            for (class_idx = 1; class_idx < NUM_CLASSES; class_idx = class_idx + 1) begin
                if (i8_to_acc(logits[class_idx]) > best_val) begin
                    best_val = i8_to_acc(logits[class_idx]);
                    best_idx = class_idx[2:0];
                end
            end
        end
    endtask

endmodule
