`timescale 1ns/1ps

// 200-sample PERF baseline bit-exact regression.
//
// The input corpus lives under tests/golden/perf_baseline and is flattened
// sample-major. This TB keeps weights constant, rewrites the input BRAM for
// each sample, and checks layer-boundary state that remains observable in the
// fused multi-cycle top.

module tb_qhar_tiny_int8_top_mc_golden;

    localparam SAMPLE_COUNT = 200;
    localparam C_IN        = 2;
    localparam T_IN        = 16;
    localparam C1          = 4;
    localparam K1          = 3;
    localparam C2          = 5;
    localparam K2          = 3;
    localparam NUM_CLASSES = 3;

    localparam INPUT_DEPTH     = C_IN * T_IN;
    localparam CONV1_W_DEPTH   = C1 * C_IN * K1;
    localparam CONV1_ACT_DEPTH = C1 * T_IN;
    localparam CONV2_W_DEPTH   = C2 * C1 * K2;
    localparam CONV2_ACT_DEPTH = C2 * T_IN;
    localparam FC_W_DEPTH      = NUM_CLASSES * C2;

    reg clk;
    reg rst;
    reg start;
    reg cfg_we;
    reg [2:0] cfg_target;
    reg [15:0] cfg_addr;
    reg signed [31:0] cfg_wdata;
    wire done;
    wire output_valid;
    wire [2:0] class_out;
    wire signed [31:0] logit0_out;
    wire signed [31:0] logit1_out;
    wire signed [31:0] logit2_out;
    wire input_act_rd_valid;
    wire [15:0] input_act_rd_addr;
    reg signed [7:0] input_act_rd_data;

    reg signed [7:0] input_all [0:(SAMPLE_COUNT*INPUT_DEPTH)-1];
    reg signed [7:0] conv1_weight_tb [0:CONV1_W_DEPTH-1];
    reg signed [31:0] conv1_bias_tb [0:C1-1];
    reg signed [7:0] conv2_weight_tb [0:CONV2_W_DEPTH-1];
    reg signed [31:0] conv2_bias_tb [0:C2-1];
    reg signed [7:0] fc_weight_tb [0:FC_W_DEPTH-1];
    reg signed [31:0] fc_bias_tb [0:NUM_CLASSES-1];
    reg signed [31:0] requant_params [0:7];

    reg signed [7:0] expected_conv1_relu [0:(SAMPLE_COUNT*CONV1_ACT_DEPTH)-1];
    reg signed [31:0] expected_gap_sum [0:(SAMPLE_COUNT*C2)-1];
    reg signed [7:0] expected_gap_int8 [0:(SAMPLE_COUNT*C2)-1];
    reg signed [31:0] expected_logits [0:(SAMPLE_COUNT*NUM_CLASSES)-1];
    reg [2:0] expected_class [0:SAMPLE_COUNT-1];

    integer errors;
    integer sample_idx;
    integer idx;
    integer read_count;
    integer sample_base;

    reg [1023:0] input_file;
    reg [1023:0] conv1_w_file;
    reg [1023:0] conv1_b_file;
    reg [1023:0] conv2_w_file;
    reg [1023:0] conv2_b_file;
    reg [1023:0] fc_w_file;
    reg [1023:0] fc_b_file;
    reg [1023:0] requant_file;
    reg [1023:0] conv1_relu_file;
    reg [1023:0] gap_sum_file;
    reg [1023:0] gap_int8_file;
    reg [1023:0] logits_file;
    reg [1023:0] class_file;

    qhar_tiny_int8_top_mc #(
        .C_IN(C_IN),
        .T_IN(T_IN),
        .C1(C1),
        .K1(K1),
        .C2(C2),
        .K2(K2),
        .NUM_CLASSES(NUM_CLASSES),
        .DATA_WIDTH(8),
        .ACC_WIDTH(32),
        .CONV1_ACC_WIDTH(32),
        .CONV2_ACC_WIDTH(32),
        .FC_ACC_WIDTH(32),
        .GAP_ACC_WIDTH(32),
        .PAR_OUT(1),
        .PAR_MAC(4),
        .CFG_ADDR_WIDTH(16)
    ) dut (
        .clk(clk),
        .rst(rst),
        .start(start),
        .cfg_we(cfg_we),
        .cfg_target(cfg_target),
        .cfg_addr(cfg_addr),
        .cfg_wdata(cfg_wdata),
        .input_act_rd_valid(input_act_rd_valid),
        .input_act_rd_addr(input_act_rd_addr),
        .input_act_rd_data(input_act_rd_data),
        .done(done),
        .output_valid(output_valid),
        .class_out(class_out),
        .logit0_out(logit0_out),
        .logit1_out(logit1_out),
        .logit2_out(logit2_out)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    always @(posedge clk) begin
        if (rst) begin
            input_act_rd_data <= 8'sd0;
        end else if (input_act_rd_valid) begin
            input_act_rd_data <= input_all[(sample_idx * INPUT_DEPTH) + input_act_rd_addr];
        end
    end

    initial begin
        errors = 0;
        rst = 1'b1;
        start = 1'b0;
        cfg_we = 1'b0;
        cfg_target = 3'd0;
        cfg_addr = 16'd0;
        cfg_wdata = 32'sd0;
        input_act_rd_data = 8'sd0;

        input_file      = "tests/golden/perf_baseline/tensors/input_int8_samples.hex";
        conv1_w_file    = "tests/golden/perf_baseline/weights/conv1_weight_int8.hex";
        conv1_b_file    = "tests/golden/perf_baseline/weights/conv1_bias_int32.hex";
        conv2_w_file    = "tests/golden/perf_baseline/weights/conv2_weight_int8.hex";
        conv2_b_file    = "tests/golden/perf_baseline/weights/conv2_bias_int32.hex";
        fc_w_file       = "tests/golden/perf_baseline/weights/fc_weight_int8.hex";
        fc_b_file       = "tests/golden/perf_baseline/weights/fc_bias_int32.hex";
        requant_file    = "tests/golden/perf_baseline/weights/requant_params.hex";
        conv1_relu_file = "tests/golden/perf_baseline/tensors/conv1_relu_int8_expected.hex";
        gap_sum_file    = "tests/golden/perf_baseline/tensors/gap_sum_int32_expected.hex";
        gap_int8_file   = "tests/golden/perf_baseline/tensors/gap_int8_expected.hex";
        logits_file     = "tests/golden/perf_baseline/tensors/logits_expected.hex";
        class_file      = "tests/golden/perf_baseline/tensors/class_out_expected.hex";

        load_int8(input_file, SAMPLE_COUNT*INPUT_DEPTH, 0);
        load_int8(conv1_w_file, CONV1_W_DEPTH, 1);
        load_int32(conv1_b_file, C1, 2);
        load_int8(conv2_w_file, CONV2_W_DEPTH, 3);
        load_int32(conv2_b_file, C2, 4);
        load_int8(fc_w_file, FC_W_DEPTH, 5);
        load_int32(fc_b_file, NUM_CLASSES, 6);
        load_int32(requant_file, 8, 7);
        load_int8(conv1_relu_file, SAMPLE_COUNT*CONV1_ACT_DEPTH, 8);
        load_int32(gap_sum_file, SAMPLE_COUNT*C2, 9);
        load_int8(gap_int8_file, SAMPLE_COUNT*C2, 10);
        load_int32(logits_file, SAMPLE_COUNT*NUM_CLASSES, 11);
        load_int32(class_file, SAMPLE_COUNT, 12);

        repeat (3) @(posedge clk);
        rst = 1'b0;

        write_static_cfg;

        for (sample_idx = 0; sample_idx < SAMPLE_COUNT; sample_idx = sample_idx + 1) begin
            write_input_cfg(sample_idx);
            run_sample(sample_idx);
            compare_sample(sample_idx);
            if ((sample_idx % 50) == 49) begin
                $display("tb_qhar_tiny_int8_top_mc_golden checked samples=%0d", sample_idx + 1);
            end
        end

        if (errors == 0) begin
            $display("tb_qhar_tiny_int8_top_mc_golden PASS samples=%0d", SAMPLE_COUNT);
        end else begin
            $display("tb_qhar_tiny_int8_top_mc_golden FAIL errors=%0d", errors);
        end
        $finish;
    end

    task run_sample;
        input integer sample;
        begin
            @(posedge clk);
            start = 1'b1;
            @(posedge clk);
            start = 1'b0;

            wait(done == 1'b1);
            #1;

            if (!output_valid) begin
                $display("FAIL tb_qhar_tiny_int8_top_mc_golden invalid output_valid sample=%0d", sample);
                errors = errors + 1;
            end
        end
    endtask

    task compare_sample;
        input integer sample;
        begin
            sample_base = sample * CONV1_ACT_DEPTH;
            for (idx = 0; idx < CONV1_ACT_DEPTH; idx = idx + 1) begin
                if (dut.g_act_local.u_act_buf.u_bank1.mem[idx] !== expected_conv1_relu[sample_base + idx]) begin
                    $display("FAIL tb_qhar_tiny_int8_top_mc_golden sample=%0d conv1_relu idx=%0d expected=%0d actual=%0d",
                             sample, idx, expected_conv1_relu[sample_base + idx],
                             dut.g_act_local.u_act_buf.u_bank1.mem[idx]);
                    errors = errors + 1;
                end
            end

            sample_base = sample * C2;
            for (idx = 0; idx < C2; idx = idx + 1) begin
                if (dut.gap_sum_mem[idx] !== expected_gap_sum[sample_base + idx]) begin
                    $display("FAIL tb_qhar_tiny_int8_top_mc_golden sample=%0d gap_sum idx=%0d expected=%0d actual=%0d",
                             sample, idx, expected_gap_sum[sample_base + idx],
                             dut.gap_sum_mem[idx]);
                    errors = errors + 1;
                end
                if (dut.u_gap_int8_bram.mem[idx] !== expected_gap_int8[sample_base + idx]) begin
                    $display("FAIL tb_qhar_tiny_int8_top_mc_golden sample=%0d gap_int8 idx=%0d expected=%0d actual=%0d",
                             sample, idx, expected_gap_int8[sample_base + idx],
                             dut.u_gap_int8_bram.mem[idx]);
                    errors = errors + 1;
                end
            end

            sample_base = sample * NUM_CLASSES;
            if (logit0_out !== expected_logits[sample_base + 0]) begin
                $display("FAIL tb_qhar_tiny_int8_top_mc_golden sample=%0d logit0 expected=%0d actual=%0d",
                         sample, expected_logits[sample_base + 0], logit0_out);
                errors = errors + 1;
            end
            if (logit1_out !== expected_logits[sample_base + 1]) begin
                $display("FAIL tb_qhar_tiny_int8_top_mc_golden sample=%0d logit1 expected=%0d actual=%0d",
                         sample, expected_logits[sample_base + 1], logit1_out);
                errors = errors + 1;
            end
            if (logit2_out !== expected_logits[sample_base + 2]) begin
                $display("FAIL tb_qhar_tiny_int8_top_mc_golden sample=%0d logit2 expected=%0d actual=%0d",
                         sample, expected_logits[sample_base + 2], logit2_out);
                errors = errors + 1;
            end
            if (class_out !== expected_class[sample]) begin
                $display("FAIL tb_qhar_tiny_int8_top_mc_golden sample=%0d class expected=%0d actual=%0d",
                         sample, expected_class[sample], class_out);
                errors = errors + 1;
            end
        end
    endtask

    task write_static_cfg;
        begin
            for (idx = 0; idx < CONV1_W_DEPTH; idx = idx + 1) begin
                cfg_write(3'd1, idx, conv1_weight_tb[idx]);
            end
            for (idx = 0; idx < C1; idx = idx + 1) begin
                cfg_write(3'd2, idx, conv1_bias_tb[idx]);
            end
            for (idx = 0; idx < CONV2_W_DEPTH; idx = idx + 1) begin
                cfg_write(3'd3, idx, conv2_weight_tb[idx]);
            end
            for (idx = 0; idx < C2; idx = idx + 1) begin
                cfg_write(3'd4, idx, conv2_bias_tb[idx]);
            end
            for (idx = 0; idx < FC_W_DEPTH; idx = idx + 1) begin
                cfg_write(3'd5, idx, fc_weight_tb[idx]);
            end
            for (idx = 0; idx < NUM_CLASSES; idx = idx + 1) begin
                cfg_write(3'd6, idx, fc_bias_tb[idx]);
            end
            for (idx = 0; idx < 8; idx = idx + 1) begin
                cfg_write(3'd7, idx, requant_params[idx]);
            end
        end
    endtask

    task write_input_cfg;
        input integer sample;
        begin
            sample_base = sample * INPUT_DEPTH;
            for (idx = 0; idx < INPUT_DEPTH; idx = idx + 1) begin
                cfg_write(3'd0, idx, input_all[sample_base + idx]);
            end
        end
    endtask

    task cfg_write;
        input [2:0] target;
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
                $display("FAIL tb_qhar_tiny_int8_top_mc_golden could not open %0s", filename);
                $finish;
            end
            for (read_count = 0; read_count < count; read_count = read_count + 1) begin
                code = $fscanf(fd, "%d\n", value);
                if (code != 1) begin
                    $display("FAIL tb_qhar_tiny_int8_top_mc_golden read_int8 %0s idx=%0d",
                             filename, read_count);
                    $finish;
                end
                case (target)
                    0: input_all[read_count] = value[7:0];
                    1: conv1_weight_tb[read_count] = value[7:0];
                    3: conv2_weight_tb[read_count] = value[7:0];
                    5: fc_weight_tb[read_count] = value[7:0];
                    8: expected_conv1_relu[read_count] = value[7:0];
                    10: expected_gap_int8[read_count] = value[7:0];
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
                $display("FAIL tb_qhar_tiny_int8_top_mc_golden could not open %0s", filename);
                $finish;
            end
            for (read_count = 0; read_count < count; read_count = read_count + 1) begin
                code = $fscanf(fd, "%d\n", value);
                if (code != 1) begin
                    $display("FAIL tb_qhar_tiny_int8_top_mc_golden read_int32 %0s idx=%0d",
                             filename, read_count);
                    $finish;
                end
                case (target)
                    2: conv1_bias_tb[read_count] = value;
                    4: conv2_bias_tb[read_count] = value;
                    6: fc_bias_tb[read_count] = value;
                    7: requant_params[read_count] = value;
                    9: expected_gap_sum[read_count] = value;
                    11: expected_logits[read_count] = value;
                    12: expected_class[read_count] = value[2:0];
                    default: ;
                endcase
            end
            $fclose(fd);
        end
    endtask

endmodule
