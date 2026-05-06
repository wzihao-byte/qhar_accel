`timescale 1ns/1ps

// tb_qhar_tiny_int8_top_mc
// ------------------------
// Loads the existing tiny INT8 vector files through the new cfg_* write path,
// computes a testbench golden reference, and verifies the multi-cycle top.
// GAP in the MC architecture is average-over-time followed by INT8 saturation
// before FC, matching gap_engine_mc.

module tb_qhar_tiny_int8_top_mc;

    localparam C_IN        = 2;
    localparam T_IN        = 16;
    localparam C1          = 4;
    localparam K1          = 3;
    localparam C2          = 5;
    localparam K2          = 3;
    localparam NUM_CLASSES = 3;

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
    wire conv1_w_stream_req_valid;
    wire [15:0] conv1_w_stream_req_addr;
    wire conv1_w_stream_req_ready;
    reg signed [7:0] conv1_w_stream_rsp_data;
    reg conv1_w_stream_rsp_valid;

    reg signed [7:0] input_mem_tb [0:(C_IN*T_IN)-1];
    reg signed [7:0] conv1_weight_tb [0:(C1*C_IN*K1)-1];
    reg signed [31:0] conv1_bias_tb [0:C1-1];
    reg signed [7:0] conv2_weight_tb [0:(C2*C1*K2)-1];
    reg signed [31:0] conv2_bias_tb [0:C2-1];
    reg signed [7:0] fc_weight_tb [0:(NUM_CLASSES*C2)-1];
    reg signed [31:0] fc_bias_tb [0:NUM_CLASSES-1];

    reg signed [31:0] expected_conv1_acc [0:(C1*T_IN)-1];
    reg signed [7:0] expected_conv1_relu [0:(C1*T_IN)-1];
    reg signed [31:0] expected_conv2_acc [0:(C2*T_IN)-1];
    reg signed [7:0] expected_conv2_relu [0:(C2*T_IN)-1];
    reg signed [31:0] expected_gap_avg [0:C2-1];
    reg signed [7:0] expected_gap_int8 [0:C2-1];
    reg signed [31:0] expected_logits [0:NUM_CLASSES-1];

    integer requant_params [0:7];
    integer errors;
    integer idx;
    integer out_ch;
    integer in_ch;
    integer t_idx;
    integer k_idx;
    integer in_t;
    integer class_idx;
    integer mid_idx;
    integer read_count;
    integer timeout;
    integer acc;
    integer gap_sum;
    integer best_class;
    integer best_logit;
    reg signed [7:0] actual_conv1_relu;

    reg [1023:0] input_file;
    reg [1023:0] conv1_w_file;
    reg [1023:0] conv1_b_file;
    reg [1023:0] conv2_w_file;
    reg [1023:0] conv2_b_file;
    reg [1023:0] fc_w_file;
    reg [1023:0] fc_b_file;
    reg [1023:0] requant_params_file;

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
        .PAR_OUT(1),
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
        .conv1_w_stream_req_valid(conv1_w_stream_req_valid),
        .conv1_w_stream_req_addr(conv1_w_stream_req_addr),
        .conv1_w_stream_req_ready(conv1_w_stream_req_ready),
        .conv1_w_stream_rsp_data(conv1_w_stream_rsp_data),
        .conv1_w_stream_rsp_valid(conv1_w_stream_rsp_valid),
        .done(done),
        .output_valid(output_valid),
        .class_out(class_out),
        .logit0_out(logit0_out),
        .logit1_out(logit1_out),
        .logit2_out(logit2_out)
    );

    assign conv1_w_stream_req_ready = 1'b1;

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    always @(posedge clk) begin
        if (rst) begin
            input_act_rd_data <= 8'sd0;
            conv1_w_stream_rsp_data <= 8'sd0;
            conv1_w_stream_rsp_valid <= 1'b0;
        end else begin
            conv1_w_stream_rsp_valid <= 1'b0;
            if (input_act_rd_valid) begin
                input_act_rd_data <= input_mem_tb[input_act_rd_addr];
            end
            if (conv1_w_stream_req_valid && conv1_w_stream_req_ready) begin
                conv1_w_stream_rsp_data <= conv1_weight_tb[conv1_w_stream_req_addr];
                conv1_w_stream_rsp_valid <= 1'b1;
            end
        end
    end

    initial begin
        errors = 0;
        timeout = 0;
        rst = 1'b1;
        start = 1'b0;
        cfg_we = 1'b0;
        cfg_target = 3'd0;
        cfg_addr = 16'd0;
        cfg_wdata = 32'sd0;
        input_act_rd_data = 8'sd0;
        conv1_w_stream_rsp_data = 8'sd0;
        conv1_w_stream_rsp_valid = 1'b0;

        input_file          = "tb/vectors/tiny_int8_top/input_int8.hex";
        conv1_w_file        = "tb/vectors/tiny_int8_top/conv1_weight_int8.hex";
        conv1_b_file        = "tb/vectors/tiny_int8_top/conv1_bias_int32.hex";
        conv2_w_file        = "tb/vectors/tiny_int8_top/conv2_weight_int8.hex";
        conv2_b_file        = "tb/vectors/tiny_int8_top/conv2_bias_int32.hex";
        fc_w_file           = "tb/vectors/tiny_int8_top/fc_weight_int8.hex";
        fc_b_file           = "tb/vectors/tiny_int8_top/fc_bias_int32.hex";
        requant_params_file = "tb/vectors/tiny_int8_top/requant_params.hex";

        load_int8(input_file, C_IN*T_IN, 0);
        load_int8(conv1_w_file, C1*C_IN*K1, 1);
        load_int32(conv1_b_file, C1, 2);
        load_int8(conv2_w_file, C2*C1*K2, 3);
        load_int32(conv2_b_file, C2, 4);
        load_int8(fc_w_file, NUM_CLASSES*C2, 5);
        load_int32(fc_b_file, NUM_CLASSES, 6);
        load_int32(requant_params_file, 8, 7);

        compute_expected;

        repeat (3) @(posedge clk);
        rst = 1'b0;

        write_all_cfg;

        @(posedge clk);
        start = 1'b1;
        @(posedge clk);
        start = 1'b0;

        wait(done == 1'b1);
        #1;

        if (!output_valid) begin
            $display("FAIL tb_qhar_tiny_int8_top_mc invalid output_valid done=%0b output_valid=%0b",
                     done, output_valid);
            errors = errors + 1;
        end

        compare_internal;

        if (logit0_out !== expected_logits[0]) begin
            $display("FAIL tb_qhar_tiny_int8_top_mc logit0 expected=%0d actual=%0d",
                     expected_logits[0], logit0_out);
            errors = errors + 1;
        end
        if (logit1_out !== expected_logits[1]) begin
            $display("FAIL tb_qhar_tiny_int8_top_mc logit1 expected=%0d actual=%0d",
                     expected_logits[1], logit1_out);
            errors = errors + 1;
        end
        if (logit2_out !== expected_logits[2]) begin
            $display("FAIL tb_qhar_tiny_int8_top_mc logit2 expected=%0d actual=%0d",
                     expected_logits[2], logit2_out);
            errors = errors + 1;
        end
        if (class_out !== best_class[2:0]) begin
            $display("FAIL tb_qhar_tiny_int8_top_mc class expected=%0d actual=%0d",
                     best_class, class_out);
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("tb_qhar_tiny_int8_top_mc PASS");
        end else begin
            $display("tb_qhar_tiny_int8_top_mc FAIL errors=%0d", errors);
        end
        $finish;
    end

    function integer mul_i8;
        input signed [7:0] a;
        input signed [7:0] b;
        begin
            mul_i8 = a * b;
        end
    endfunction

    function automatic signed [7:0] requant_i8;
        input signed [31:0] acc_in;
        input signed [31:0] mult;
        input [7:0] sh;
        reg signed [63:0] scaled;
        reg signed [63:0] shifted;
        begin
            scaled = acc_in * mult;
            shifted = scaled >>> sh;
            if (shifted > 64'sd127) begin
                requant_i8 = 8'sd127;
            end else if (shifted < -64'sd128) begin
                requant_i8 = -8'sd128;
            end else begin
                requant_i8 = shifted[7:0];
            end
        end
    endfunction

    function automatic signed [7:0] relu_i8;
        input signed [7:0] x;
        begin
            relu_i8 = (x < 0) ? 8'sd0 : x;
        end
    endfunction

    function automatic signed [7:0] sat_i8;
        input signed [31:0] x;
        begin
            if (x > 32'sd127) begin
                sat_i8 = 8'sd127;
            end else if (x < -32'sd128) begin
                sat_i8 = -8'sd128;
            end else begin
                sat_i8 = x[7:0];
            end
        end
    endfunction

    task compute_expected;
        begin
            for (out_ch = 0; out_ch < C1; out_ch = out_ch + 1) begin
                for (t_idx = 0; t_idx < T_IN; t_idx = t_idx + 1) begin
                    acc = conv1_bias_tb[out_ch];
                    for (in_ch = 0; in_ch < C_IN; in_ch = in_ch + 1) begin
                        for (k_idx = 0; k_idx < K1; k_idx = k_idx + 1) begin
                            in_t = t_idx + k_idx - (K1/2);
                            if ((in_t >= 0) && (in_t < T_IN)) begin
                                acc = acc + mul_i8(
                                    input_mem_tb[(in_ch*T_IN)+in_t],
                                    conv1_weight_tb[((out_ch*C_IN+in_ch)*K1)+k_idx]
                                );
                            end
                        end
                    end
                    expected_conv1_acc[(out_ch*T_IN)+t_idx] = acc;
                    expected_conv1_relu[(out_ch*T_IN)+t_idx] =
                        relu_i8(requant_i8(acc, requant_params[0], requant_params[1][7:0]));
                end
            end

            for (out_ch = 0; out_ch < C2; out_ch = out_ch + 1) begin
                for (t_idx = 0; t_idx < T_IN; t_idx = t_idx + 1) begin
                    acc = conv2_bias_tb[out_ch];
                    for (in_ch = 0; in_ch < C1; in_ch = in_ch + 1) begin
                        for (k_idx = 0; k_idx < K2; k_idx = k_idx + 1) begin
                            in_t = t_idx + k_idx - (K2/2);
                            if ((in_t >= 0) && (in_t < T_IN)) begin
                                acc = acc + mul_i8(
                                    expected_conv1_relu[(in_ch*T_IN)+in_t],
                                    conv2_weight_tb[((out_ch*C1+in_ch)*K2)+k_idx]
                                );
                            end
                        end
                    end
                    expected_conv2_acc[(out_ch*T_IN)+t_idx] = acc;
                    expected_conv2_relu[(out_ch*T_IN)+t_idx] =
                        relu_i8(requant_i8(acc, requant_params[2], requant_params[3][7:0]));
                end
            end

            for (out_ch = 0; out_ch < C2; out_ch = out_ch + 1) begin
                gap_sum = 0;
                for (t_idx = 0; t_idx < T_IN; t_idx = t_idx + 1) begin
                    gap_sum = gap_sum + expected_conv2_relu[(out_ch*T_IN)+t_idx];
                end
                expected_gap_avg[out_ch] = gap_sum / T_IN;
                expected_gap_int8[out_ch] = sat_i8(expected_gap_avg[out_ch]);
            end

            for (class_idx = 0; class_idx < NUM_CLASSES; class_idx = class_idx + 1) begin
                acc = fc_bias_tb[class_idx];
                for (mid_idx = 0; mid_idx < C2; mid_idx = mid_idx + 1) begin
                    acc = acc + mul_i8(
                        expected_gap_int8[mid_idx],
                        fc_weight_tb[(class_idx*C2)+mid_idx]
                    );
                end
                expected_logits[class_idx] = acc;
            end

            best_class = 0;
            best_logit = expected_logits[0];
            for (class_idx = 1; class_idx < NUM_CLASSES; class_idx = class_idx + 1) begin
                if (expected_logits[class_idx] > best_logit) begin
                    best_logit = expected_logits[class_idx];
                    best_class = class_idx;
                end
            end
        end
    endtask

    task compare_internal;
        begin
            for (idx = 0; idx < C1*T_IN; idx = idx + 1) begin
`ifdef QHAR_PROFILE_COST
                actual_conv1_relu = dut.g_act_external.u_conv1_relu_bram.mem[idx];
`elsif QHAR_PROFILE_COST_MIN
                actual_conv1_relu = dut.g_act_external.u_conv1_relu_bram.mem[idx];
`else
                actual_conv1_relu = dut.g_act_local.u_act_buf.u_bank1.mem[idx];
`endif
                if (actual_conv1_relu !== expected_conv1_relu[idx]) begin
                    $display("FAIL tb_qhar_tiny_int8_top_mc conv1_relu idx=%0d expected=%0d actual=%0d",
                             idx, expected_conv1_relu[idx], actual_conv1_relu);
                    errors = errors + 1;
                end
            end
            for (idx = 0; idx < C2; idx = idx + 1) begin
                if ((dut.gap_sum_mem[idx] / T_IN) !== expected_gap_avg[idx]) begin
                    $display("FAIL tb_qhar_tiny_int8_top_mc gap_avg idx=%0d expected=%0d actual=%0d",
                             idx, expected_gap_avg[idx], dut.gap_sum_mem[idx] / T_IN);
                    errors = errors + 1;
                end
                if (dut.u_gap_int8_bram.mem[idx] !== expected_gap_int8[idx]) begin
                    $display("FAIL tb_qhar_tiny_int8_top_mc gap_int8 idx=%0d expected=%0d actual=%0d",
                             idx, expected_gap_int8[idx], dut.u_gap_int8_bram.mem[idx]);
                    errors = errors + 1;
                end
            end
            for (idx = 0; idx < NUM_CLASSES; idx = idx + 1) begin
                if (dut.u_fc_acc_bram.mem[idx] !== expected_logits[idx]) begin
                    $display("FAIL tb_qhar_tiny_int8_top_mc fc idx=%0d expected=%0d actual=%0d",
                             idx, expected_logits[idx], dut.u_fc_acc_bram.mem[idx]);
                    errors = errors + 1;
                end
            end
        end
    endtask

    task write_all_cfg;
        begin
            for (idx = 0; idx < C_IN*T_IN; idx = idx + 1) begin
                cfg_write(3'd0, idx, input_mem_tb[idx]);
            end
            for (idx = 0; idx < C1*C_IN*K1; idx = idx + 1) begin
                cfg_write(3'd1, idx, conv1_weight_tb[idx]);
            end
            for (idx = 0; idx < C1; idx = idx + 1) begin
                cfg_write(3'd2, idx, conv1_bias_tb[idx]);
            end
            for (idx = 0; idx < C2*C1*K2; idx = idx + 1) begin
                cfg_write(3'd3, idx, conv2_weight_tb[idx]);
            end
            for (idx = 0; idx < C2; idx = idx + 1) begin
                cfg_write(3'd4, idx, conv2_bias_tb[idx]);
            end
            for (idx = 0; idx < NUM_CLASSES*C2; idx = idx + 1) begin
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
                $display("FAIL tb_qhar_tiny_int8_top_mc could not open %0s", filename);
                $finish;
            end
            for (read_count = 0; read_count < count; read_count = read_count + 1) begin
                code = $fscanf(fd, "%d\n", value);
                if (code != 1) begin
                    $display("FAIL tb_qhar_tiny_int8_top_mc read_int8 %0s idx=%0d",
                             filename, read_count);
                    $finish;
                end
                case (target)
                    0: input_mem_tb[read_count] = value[7:0];
                    1: conv1_weight_tb[read_count] = value[7:0];
                    3: conv2_weight_tb[read_count] = value[7:0];
                    5: fc_weight_tb[read_count] = value[7:0];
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
                $display("FAIL tb_qhar_tiny_int8_top_mc could not open %0s", filename);
                $finish;
            end
            for (read_count = 0; read_count < count; read_count = read_count + 1) begin
                code = $fscanf(fd, "%d\n", value);
                if (code != 1) begin
                    $display("FAIL tb_qhar_tiny_int8_top_mc read_int32 %0s idx=%0d",
                             filename, read_count);
                    $finish;
                end
                case (target)
                    2: conv1_bias_tb[read_count] = value;
                    4: conv2_bias_tb[read_count] = value;
                    6: fc_bias_tb[read_count] = value;
                    7: requant_params[read_count] = value;
                    default: ;
                endcase
            end
            $fclose(fd);
        end
    endtask

endmodule
