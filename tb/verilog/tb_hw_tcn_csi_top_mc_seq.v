`timescale 1ns/1ps

// tb_hw_tcn_csi_top_mc_seq
// ------------------------
// End-to-end testbench for the sequenced HWTcnCSI top. Loads the same
// exported HWTcnCSI vectors as tb_hw_tcn_csi_top_mc and compares INT8
// logits and class_out on 4 sample inputs.

module tb_hw_tcn_csi_top_mc_seq;

    localparam C_IN = 90;
    localparam T_LEN = 250;
    localparam STEM_C = 32;
    localparam B1_C = 32;
    localparam B2_C = 48;
    localparam B3_C = 64;
    localparam NUM_CLASSES = 7;
    localparam SAMPLE_COUNT = 4;

    localparam INPUT_DEPTH = C_IN * T_LEN;
    localparam STEM_W_DEPTH = STEM_C * C_IN * 5;
    localparam B1_DW_W_DEPTH = B1_C * 3;
    localparam B1_PW_W_DEPTH = B1_C * B1_C;
    localparam B2_DW_W_DEPTH = B1_C * 3;
    localparam B2_PW_W_DEPTH = B2_C * B1_C;
    localparam B3_DW_W_DEPTH = B2_C * 3;
    localparam B3_PW_W_DEPTH = B3_C * B2_C;
    localparam FC_W_DEPTH = NUM_CLASSES * B3_C;

    // For seq top, latency is much larger than behavioral top, so allow
    // a generous timeout. Stem alone: 32*250*(90*5+overhead) ~= 3.6M
    // cycles. Plus the other stages. Set 30M as a safe upper bound.
    localparam TIMEOUT_CYCLES = 30_000_000;

    reg clk;
    reg rst;
    reg start;
    reg cfg_we;
    reg [4:0] cfg_target;
    reg [15:0] cfg_addr;
    reg signed [31:0] cfg_wdata;
    wire done;
    wire output_valid;
    wire [2:0] class_out;
    wire signed [7:0] logit0_out;
    wire signed [7:0] logit1_out;
    wire signed [7:0] logit2_out;
    wire signed [7:0] logit3_out;
    wire signed [7:0] logit4_out;
    wire signed [7:0] logit5_out;
    wire signed [7:0] logit6_out;

    reg signed [7:0] input_tb [0:INPUT_DEPTH-1];
    reg signed [7:0] stem_w_tb [0:STEM_W_DEPTH-1];
    reg signed [31:0] stem_b_tb [0:STEM_C-1];
    reg signed [7:0] b1_dw_w_tb [0:B1_DW_W_DEPTH-1];
    reg signed [31:0] b1_dw_b_tb [0:B1_C-1];
    reg signed [7:0] b1_pw_w_tb [0:B1_PW_W_DEPTH-1];
    reg signed [31:0] b1_pw_b_tb [0:B1_C-1];
    reg signed [7:0] b2_dw_w_tb [0:B2_DW_W_DEPTH-1];
    reg signed [31:0] b2_dw_b_tb [0:B1_C-1];
    reg signed [7:0] b2_pw_w_tb [0:B2_PW_W_DEPTH-1];
    reg signed [31:0] b2_pw_b_tb [0:B2_C-1];
    reg signed [7:0] b3_dw_w_tb [0:B3_DW_W_DEPTH-1];
    reg signed [31:0] b3_dw_b_tb [0:B2_C-1];
    reg signed [7:0] b3_pw_w_tb [0:B3_PW_W_DEPTH-1];
    reg signed [31:0] b3_pw_b_tb [0:B3_C-1];
    reg signed [7:0] fc_w_tb [0:FC_W_DEPTH-1];
    reg signed [31:0] fc_b_tb [0:NUM_CLASSES-1];
    reg signed [31:0] req_params [0:27];
    reg signed [7:0] expected_logits [0:NUM_CLASSES-1];

    reg [1023:0] input_file;
    reg [1023:0] logits_file;
    reg [7:0] sample_char;
    integer errors;
    integer idx;
    integer read_count;
    integer sample_idx;
    integer class_idx;
    integer expected_class;
    integer timeout;
    reg signed [7:0] actual_logit;
    reg signed [7:0] best_logit;

    hw_tcn_csi_top_mc_seq dut (
        .clk(clk),
        .rst(rst),
        .start(start),
        .cfg_we(cfg_we),
        .cfg_target(cfg_target),
        .cfg_addr(cfg_addr),
        .cfg_wdata(cfg_wdata),
        .done(done),
        .output_valid(output_valid),
        .class_out(class_out),
        .logit0_out(logit0_out),
        .logit1_out(logit1_out),
        .logit2_out(logit2_out),
        .logit3_out(logit3_out),
        .logit4_out(logit4_out),
        .logit5_out(logit5_out),
        .logit6_out(logit6_out)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        errors = 0;
        rst = 1'b1;
        start = 1'b0;
        cfg_we = 1'b0;
        cfg_target = 5'd0;
        cfg_addr = 16'd0;
        cfg_wdata = 32'sd0;

        load_static_vectors;

        repeat (3) @(posedge clk);
        rst = 1'b0;
        write_static_cfg;

        for (sample_idx = 0; sample_idx < SAMPLE_COUNT; sample_idx = sample_idx + 1) begin
            set_sample_files(sample_idx);
            load_int8(input_file, INPUT_DEPTH, 0);
            load_int8(logits_file, NUM_CLASSES, 15);
            write_input_cfg;
            run_sample;
            compare_sample;
        end

        if (errors == 0) begin
            $display("tb_hw_tcn_csi_top_mc_seq PASS samples=%0d", SAMPLE_COUNT);
        end else begin
            $display("tb_hw_tcn_csi_top_mc_seq FAIL errors=%0d", errors);
        end
        $finish;
    end

    task set_sample_files;
        input integer sample;
        begin
            sample_char = 8'd48 + sample[7:0];
            input_file = {"tb/vectors/hw_tcn_csi/input_int8_sample_", sample_char, ".hex"};
            logits_file = {"tb/vectors/hw_tcn_csi/logits_int8_sample_", sample_char, ".hex"};
        end
    endtask

    task load_static_vectors;
        begin
            load_int8("tb/vectors/hw_tcn_csi/weights/stem_weight_int8.hex", STEM_W_DEPTH, 1);
            load_int32("tb/vectors/hw_tcn_csi/biases/stem_bias_int32.hex", STEM_C, 1);
            load_int8("tb/vectors/hw_tcn_csi/weights/block1_dw_weight_int8.hex", B1_DW_W_DEPTH, 2);
            load_int32("tb/vectors/hw_tcn_csi/biases/block1_dw_bias_int32.hex", B1_C, 2);
            load_int8("tb/vectors/hw_tcn_csi/weights/block1_pw_weight_int8.hex", B1_PW_W_DEPTH, 3);
            load_int32("tb/vectors/hw_tcn_csi/biases/block1_pw_bias_int32.hex", B1_C, 3);
            load_int8("tb/vectors/hw_tcn_csi/weights/block2_dw_weight_int8.hex", B2_DW_W_DEPTH, 4);
            load_int32("tb/vectors/hw_tcn_csi/biases/block2_dw_bias_int32.hex", B1_C, 4);
            load_int8("tb/vectors/hw_tcn_csi/weights/block2_pw_weight_int8.hex", B2_PW_W_DEPTH, 5);
            load_int32("tb/vectors/hw_tcn_csi/biases/block2_pw_bias_int32.hex", B2_C, 5);
            load_int8("tb/vectors/hw_tcn_csi/weights/block3_dw_weight_int8.hex", B3_DW_W_DEPTH, 6);
            load_int32("tb/vectors/hw_tcn_csi/biases/block3_dw_bias_int32.hex", B2_C, 6);
            load_int8("tb/vectors/hw_tcn_csi/weights/block3_pw_weight_int8.hex", B3_PW_W_DEPTH, 7);
            load_int32("tb/vectors/hw_tcn_csi/biases/block3_pw_bias_int32.hex", B3_C, 7);
            load_int8("tb/vectors/hw_tcn_csi/weights/fc_weight_int8.hex", FC_W_DEPTH, 8);
            load_int32("tb/vectors/hw_tcn_csi/biases/fc_bias_int32.hex", NUM_CLASSES, 8);

            load_m_s("tb/vectors/hw_tcn_csi/requant/stem_acc_to_stem_m_s.hex", 0);
            load_m_s("tb/vectors/hw_tcn_csi/requant/block1_dw_acc_to_block1_dw_m_s.hex", 1);
            load_m_s("tb/vectors/hw_tcn_csi/requant/block1_pw_acc_to_block1_pw_m_s.hex", 2);
            load_m_s("tb/vectors/hw_tcn_csi/requant/block1_pw_to_block1_residual_m_s.hex", 3);
            load_m_s("tb/vectors/hw_tcn_csi/requant/stem_to_block1_residual_m_s.hex", 4);
            load_m_s("tb/vectors/hw_tcn_csi/requant/block1_residual_to_block1_relu_m_s.hex", 5);
            load_m_s("tb/vectors/hw_tcn_csi/requant/block2_dw_acc_to_block2_dw_m_s.hex", 6);
            load_m_s("tb/vectors/hw_tcn_csi/requant/block2_pw_acc_to_block2_pw_m_s.hex", 7);
            load_m_s("tb/vectors/hw_tcn_csi/requant/block2_pw_to_block2_relu_m_s.hex", 8);
            load_m_s("tb/vectors/hw_tcn_csi/requant/block3_dw_acc_to_block3_dw_m_s.hex", 9);
            load_m_s("tb/vectors/hw_tcn_csi/requant/block3_pw_acc_to_block3_pw_m_s.hex", 10);
            load_m_s("tb/vectors/hw_tcn_csi/requant/block3_pw_to_block3_relu_m_s.hex", 11);
            load_m_s("tb/vectors/hw_tcn_csi/requant/gap_sum_to_gap_m_s.hex", 12);
            load_m_s("tb/vectors/hw_tcn_csi/requant/fc_acc_to_logits_m_s.hex", 13);
        end
    endtask

    task write_static_cfg;
        begin
            for (idx = 0; idx < STEM_W_DEPTH; idx = idx + 1) cfg_write(5'd1, idx, stem_w_tb[idx]);
            for (idx = 0; idx < STEM_C; idx = idx + 1) cfg_write(5'd2, idx, stem_b_tb[idx]);
            for (idx = 0; idx < B1_DW_W_DEPTH; idx = idx + 1) cfg_write(5'd3, idx, b1_dw_w_tb[idx]);
            for (idx = 0; idx < B1_C; idx = idx + 1) cfg_write(5'd4, idx, b1_dw_b_tb[idx]);
            for (idx = 0; idx < B1_PW_W_DEPTH; idx = idx + 1) cfg_write(5'd5, idx, b1_pw_w_tb[idx]);
            for (idx = 0; idx < B1_C; idx = idx + 1) cfg_write(5'd6, idx, b1_pw_b_tb[idx]);
            for (idx = 0; idx < B2_DW_W_DEPTH; idx = idx + 1) cfg_write(5'd7, idx, b2_dw_w_tb[idx]);
            for (idx = 0; idx < B1_C; idx = idx + 1) cfg_write(5'd8, idx, b2_dw_b_tb[idx]);
            for (idx = 0; idx < B2_PW_W_DEPTH; idx = idx + 1) cfg_write(5'd9, idx, b2_pw_w_tb[idx]);
            for (idx = 0; idx < B2_C; idx = idx + 1) cfg_write(5'd10, idx, b2_pw_b_tb[idx]);
            for (idx = 0; idx < B3_DW_W_DEPTH; idx = idx + 1) cfg_write(5'd11, idx, b3_dw_w_tb[idx]);
            for (idx = 0; idx < B2_C; idx = idx + 1) cfg_write(5'd12, idx, b3_dw_b_tb[idx]);
            for (idx = 0; idx < B3_PW_W_DEPTH; idx = idx + 1) cfg_write(5'd13, idx, b3_pw_w_tb[idx]);
            for (idx = 0; idx < B3_C; idx = idx + 1) cfg_write(5'd14, idx, b3_pw_b_tb[idx]);
            for (idx = 0; idx < FC_W_DEPTH; idx = idx + 1) cfg_write(5'd15, idx, fc_w_tb[idx]);
            for (idx = 0; idx < NUM_CLASSES; idx = idx + 1) cfg_write(5'd16, idx, fc_b_tb[idx]);
            for (idx = 0; idx < 28; idx = idx + 1) cfg_write(5'd17, idx, req_params[idx]);
        end
    endtask

    task write_input_cfg;
        begin
            for (idx = 0; idx < INPUT_DEPTH; idx = idx + 1) begin
                cfg_write(5'd0, idx, input_tb[idx]);
            end
        end
    endtask

    task run_sample;
        begin
            timeout = 0;
            @(posedge clk);
            start = 1'b1;
            @(posedge clk);
            start = 1'b0;
            while ((done !== 1'b1) && (timeout < TIMEOUT_CYCLES)) begin
                @(posedge clk);
                timeout = timeout + 1;
            end
            if (done !== 1'b1) begin
                $display("FAIL tb_hw_tcn_csi_top_mc_seq sample=%0d done timeout (%0d cycles)",
                         sample_idx, timeout);
                errors = errors + 1;
            end
            if (output_valid !== 1'b1) begin
                $display("FAIL tb_hw_tcn_csi_top_mc_seq sample=%0d output_valid=0", sample_idx);
                errors = errors + 1;
            end
            @(posedge clk);
        end
    endtask

    task compare_sample;
        begin
            expected_class = 0;
            best_logit = expected_logits[0];
            for (class_idx = 1; class_idx < NUM_CLASSES; class_idx = class_idx + 1) begin
                if (expected_logits[class_idx] > best_logit) begin
                    best_logit = expected_logits[class_idx];
                    expected_class = class_idx;
                end
            end

            for (class_idx = 0; class_idx < NUM_CLASSES; class_idx = class_idx + 1) begin
                case (class_idx)
                    0: actual_logit = logit0_out;
                    1: actual_logit = logit1_out;
                    2: actual_logit = logit2_out;
                    3: actual_logit = logit3_out;
                    4: actual_logit = logit4_out;
                    5: actual_logit = logit5_out;
                    6: actual_logit = logit6_out;
                    default: actual_logit = 8'sd0;
                endcase
                if (actual_logit !== expected_logits[class_idx]) begin
                    $display("FAIL tb_hw_tcn_csi_top_mc_seq sample=%0d logit%0d expected=%0d actual=%0d",
                             sample_idx, class_idx, expected_logits[class_idx], actual_logit);
                    errors = errors + 1;
                end
            end
            if (class_out !== expected_class[2:0]) begin
                $display("FAIL tb_hw_tcn_csi_top_mc_seq sample=%0d class expected=%0d actual=%0d",
                         sample_idx, expected_class, class_out);
                errors = errors + 1;
            end
            $display("tb_hw_tcn_csi_top_mc_seq sample=%0d checked class=%0d cycles=%0d",
                     sample_idx, class_out, timeout);
        end
    endtask

    task cfg_write;
        input [4:0] target;
        input integer addr;
        input signed [31:0] value;
        begin
            @(posedge clk);
            cfg_target = target;
            cfg_addr = addr[15:0];
            cfg_wdata = value;
            cfg_we = 1'b1;
            @(posedge clk);
            cfg_we = 1'b0;
        end
    endtask

    task load_m_s;
        input [1023:0] filename;
        input integer target;
        integer fd;
        integer code;
        integer m_value;
        integer s_value;
        begin
            fd = $fopen(filename, "r");
            if (fd == 0) begin
                $display("FAIL tb_hw_tcn_csi_top_mc_seq could not open %0s", filename);
                $finish;
            end
            code = $fscanf(fd, "%d\n", m_value);
            if (code != 1) begin
                $display("FAIL tb_hw_tcn_csi_top_mc_seq read M %0s", filename);
                $finish;
            end
            code = $fscanf(fd, "%d\n", s_value);
            if (code != 1) begin
                $display("FAIL tb_hw_tcn_csi_top_mc_seq read S %0s", filename);
                $finish;
            end
            req_params[(target*2)+0] = m_value;
            req_params[(target*2)+1] = s_value;
            $fclose(fd);
        end
    endtask

    task load_int8;
        input [1023:0] filename;
        input integer count;
        input integer target;
        integer fd;
        integer code;
        integer value;
        begin
            fd = $fopen(filename, "r");
            if (fd == 0) begin
                $display("FAIL tb_hw_tcn_csi_top_mc_seq could not open %0s", filename);
                $finish;
            end
            for (read_count = 0; read_count < count; read_count = read_count + 1) begin
                code = $fscanf(fd, "%d\n", value);
                if (code != 1) begin
                    $display("FAIL tb_hw_tcn_csi_top_mc_seq read_int8 %0s idx=%0d",
                             filename, read_count);
                    $finish;
                end
                case (target)
                    0: input_tb[read_count] = value[7:0];
                    1: stem_w_tb[read_count] = value[7:0];
                    2: b1_dw_w_tb[read_count] = value[7:0];
                    3: b1_pw_w_tb[read_count] = value[7:0];
                    4: b2_dw_w_tb[read_count] = value[7:0];
                    5: b2_pw_w_tb[read_count] = value[7:0];
                    6: b3_dw_w_tb[read_count] = value[7:0];
                    7: b3_pw_w_tb[read_count] = value[7:0];
                    8: fc_w_tb[read_count] = value[7:0];
                    15: expected_logits[read_count] = value[7:0];
                    default: ;
                endcase
            end
            $fclose(fd);
        end
    endtask

    task load_int32;
        input [1023:0] filename;
        input integer count;
        input integer target;
        integer fd;
        integer code;
        integer value;
        begin
            fd = $fopen(filename, "r");
            if (fd == 0) begin
                $display("FAIL tb_hw_tcn_csi_top_mc_seq could not open %0s", filename);
                $finish;
            end
            for (read_count = 0; read_count < count; read_count = read_count + 1) begin
                code = $fscanf(fd, "%d\n", value);
                if (code != 1) begin
                    $display("FAIL tb_hw_tcn_csi_top_mc_seq read_int32 %0s idx=%0d",
                             filename, read_count);
                    $finish;
                end
                case (target)
                    1: stem_b_tb[read_count] = value;
                    2: b1_dw_b_tb[read_count] = value;
                    3: b1_pw_b_tb[read_count] = value;
                    4: b2_dw_b_tb[read_count] = value;
                    5: b2_pw_b_tb[read_count] = value;
                    6: b3_dw_b_tb[read_count] = value;
                    7: b3_pw_b_tb[read_count] = value;
                    8: fc_b_tb[read_count] = value;
                    default: ;
                endcase
            end
            $fclose(fd);
        end
    endtask

endmodule
