`timescale 1ns/1ps

// tb_hw_tcn_csi_top_axi
// ---------------------
// End-to-end smoke test for the AXI shell around hw_tcn_csi_top_mc_seq.
// Static cfg and sample input are streamed through AXI4-Stream; control and
// result readback use AXI4-Lite. One full sample is checked bit-exact.

module tb_hw_tcn_csi_top_axi;

    localparam C_IN = 90;
    localparam T_LEN = 250;
    localparam STEM_C = 32;
    localparam B1_C = 32;
    localparam B2_C = 48;
    localparam B3_C = 64;
    localparam NUM_CLASSES = 7;
    localparam SAMPLE_COUNT = 1;

    localparam INPUT_DEPTH = C_IN * T_LEN;
    localparam STEM_W_DEPTH = STEM_C * C_IN * 5;
    localparam B1_DW_W_DEPTH = B1_C * 3;
    localparam B1_PW_W_DEPTH = B1_C * B1_C;
    localparam B2_DW_W_DEPTH = B1_C * 3;
    localparam B2_PW_W_DEPTH = B2_C * B1_C;
    localparam B3_DW_W_DEPTH = B2_C * 3;
    localparam B3_PW_W_DEPTH = B3_C * B2_C;
    localparam FC_W_DEPTH = NUM_CLASSES * B3_C;

    localparam TIMEOUT_CYCLES = 30_000_000;

    localparam [7:0] ADDR_CTRL       = 8'h00;
    localparam [7:0] ADDR_STATUS     = 8'h04;
    localparam [7:0] ADDR_CLASS_OUT  = 8'h08;
    localparam [7:0] ADDR_LOGIT0     = 8'h10;
    localparam [7:0] ADDR_IRQ_EN     = 8'h30;
    localparam [7:0] ADDR_IRQ_STATUS = 8'h34;

    reg clk;
    reg rst;
    wire irq;

    wire [7:0] s_axi_awaddr;
    wire s_axi_awvalid;
    wire s_axi_awready;
    wire [31:0] s_axi_wdata;
    wire [3:0] s_axi_wstrb;
    wire s_axi_wvalid;
    wire s_axi_wready;
    wire [1:0] s_axi_bresp;
    wire s_axi_bvalid;
    wire s_axi_bready;
    wire [7:0] s_axi_araddr;
    wire s_axi_arvalid;
    wire s_axi_arready;
    wire [31:0] s_axi_rdata;
    wire [1:0] s_axi_rresp;
    wire s_axi_rvalid;
    wire s_axi_rready;

    wire [31:0] s_axis_input_tdata;
    wire [4:0] s_axis_input_tid_unused;
    wire s_axis_input_tvalid;
    wire s_axis_input_tready;
    wire s_axis_input_tlast;
    wire [31:0] s_axis_weight_tdata;
    wire [4:0] s_axis_weight_tid;
    wire s_axis_weight_tvalid;
    wire s_axis_weight_tready;
    wire s_axis_weight_tlast;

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
    reg [31:0] read_data;
    reg signed [7:0] actual_logit;
    reg signed [7:0] best_logit;

    hw_tcn_csi_top_axi dut (
        .clk(clk),
        .rst(rst),
        .s_axi_awaddr(s_axi_awaddr),
        .s_axi_awvalid(s_axi_awvalid),
        .s_axi_awready(s_axi_awready),
        .s_axi_wdata(s_axi_wdata),
        .s_axi_wstrb(s_axi_wstrb),
        .s_axi_wvalid(s_axi_wvalid),
        .s_axi_wready(s_axi_wready),
        .s_axi_bresp(s_axi_bresp),
        .s_axi_bvalid(s_axi_bvalid),
        .s_axi_bready(s_axi_bready),
        .s_axi_araddr(s_axi_araddr),
        .s_axi_arvalid(s_axi_arvalid),
        .s_axi_arready(s_axi_arready),
        .s_axi_rdata(s_axi_rdata),
        .s_axi_rresp(s_axi_rresp),
        .s_axi_rvalid(s_axi_rvalid),
        .s_axi_rready(s_axi_rready),
        .s_axis_input_tdata(s_axis_input_tdata),
        .s_axis_input_tvalid(s_axis_input_tvalid),
        .s_axis_input_tready(s_axis_input_tready),
        .s_axis_input_tlast(s_axis_input_tlast),
        .s_axis_weight_tdata(s_axis_weight_tdata),
        .s_axis_weight_tid(s_axis_weight_tid),
        .s_axis_weight_tvalid(s_axis_weight_tvalid),
        .s_axis_weight_tready(s_axis_weight_tready),
        .s_axis_weight_tlast(s_axis_weight_tlast),
        .irq(irq)
    );

    tb_axi_lite_bfm u_axi_lite (
        .clk(clk),
        .rst(rst),
        .m_axi_awaddr(s_axi_awaddr),
        .m_axi_awvalid(s_axi_awvalid),
        .m_axi_awready(s_axi_awready),
        .m_axi_wdata(s_axi_wdata),
        .m_axi_wstrb(s_axi_wstrb),
        .m_axi_wvalid(s_axi_wvalid),
        .m_axi_wready(s_axi_wready),
        .m_axi_bresp(s_axi_bresp),
        .m_axi_bvalid(s_axi_bvalid),
        .m_axi_bready(s_axi_bready),
        .m_axi_araddr(s_axi_araddr),
        .m_axi_arvalid(s_axi_arvalid),
        .m_axi_arready(s_axi_arready),
        .m_axi_rdata(s_axi_rdata),
        .m_axi_rresp(s_axi_rresp),
        .m_axi_rvalid(s_axi_rvalid),
        .m_axi_rready(s_axi_rready)
    );

    tb_axi_stream_bfm u_input_stream (
        .clk(clk),
        .rst(rst),
        .m_axis_tdata(s_axis_input_tdata),
        .m_axis_tid(s_axis_input_tid_unused),
        .m_axis_tvalid(s_axis_input_tvalid),
        .m_axis_tready(s_axis_input_tready),
        .m_axis_tlast(s_axis_input_tlast)
    );

    tb_axi_stream_bfm u_weight_stream (
        .clk(clk),
        .rst(rst),
        .m_axis_tdata(s_axis_weight_tdata),
        .m_axis_tid(s_axis_weight_tid),
        .m_axis_tvalid(s_axis_weight_tvalid),
        .m_axis_tready(s_axis_weight_tready),
        .m_axis_tlast(s_axis_weight_tlast)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        errors = 0;
        rst = 1'b1;
        load_static_vectors;

        repeat (5) @(posedge clk);
        rst = 1'b0;
        repeat (2) @(posedge clk);

        u_axi_lite.write(ADDR_IRQ_EN, 32'd1);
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
            $display("tb_hw_tcn_csi_top_axi PASS samples=%0d", SAMPLE_COUNT);
        end else begin
            $display("tb_hw_tcn_csi_top_axi FAIL errors=%0d", errors);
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
            for (idx = 0; idx < STEM_W_DEPTH; idx = idx + 1) send_weight_i8(5'd1, stem_w_tb[idx], idx == (STEM_W_DEPTH-1));
            for (idx = 0; idx < STEM_C; idx = idx + 1) send_weight_i32(5'd2, stem_b_tb[idx], idx == (STEM_C-1));
            for (idx = 0; idx < B1_DW_W_DEPTH; idx = idx + 1) send_weight_i8(5'd3, b1_dw_w_tb[idx], idx == (B1_DW_W_DEPTH-1));
            for (idx = 0; idx < B1_C; idx = idx + 1) send_weight_i32(5'd4, b1_dw_b_tb[idx], idx == (B1_C-1));
            for (idx = 0; idx < B1_PW_W_DEPTH; idx = idx + 1) send_weight_i8(5'd5, b1_pw_w_tb[idx], idx == (B1_PW_W_DEPTH-1));
            for (idx = 0; idx < B1_C; idx = idx + 1) send_weight_i32(5'd6, b1_pw_b_tb[idx], idx == (B1_C-1));
            for (idx = 0; idx < B2_DW_W_DEPTH; idx = idx + 1) send_weight_i8(5'd7, b2_dw_w_tb[idx], idx == (B2_DW_W_DEPTH-1));
            for (idx = 0; idx < B1_C; idx = idx + 1) send_weight_i32(5'd8, b2_dw_b_tb[idx], idx == (B1_C-1));
            for (idx = 0; idx < B2_PW_W_DEPTH; idx = idx + 1) send_weight_i8(5'd9, b2_pw_w_tb[idx], idx == (B2_PW_W_DEPTH-1));
            for (idx = 0; idx < B2_C; idx = idx + 1) send_weight_i32(5'd10, b2_pw_b_tb[idx], idx == (B2_C-1));
            for (idx = 0; idx < B3_DW_W_DEPTH; idx = idx + 1) send_weight_i8(5'd11, b3_dw_w_tb[idx], idx == (B3_DW_W_DEPTH-1));
            for (idx = 0; idx < B2_C; idx = idx + 1) send_weight_i32(5'd12, b3_dw_b_tb[idx], idx == (B2_C-1));
            for (idx = 0; idx < B3_PW_W_DEPTH; idx = idx + 1) send_weight_i8(5'd13, b3_pw_w_tb[idx], idx == (B3_PW_W_DEPTH-1));
            for (idx = 0; idx < B3_C; idx = idx + 1) send_weight_i32(5'd14, b3_pw_b_tb[idx], idx == (B3_C-1));
            for (idx = 0; idx < FC_W_DEPTH; idx = idx + 1) send_weight_i8(5'd15, fc_w_tb[idx], idx == (FC_W_DEPTH-1));
            for (idx = 0; idx < NUM_CLASSES; idx = idx + 1) send_weight_i32(5'd16, fc_b_tb[idx], idx == (NUM_CLASSES-1));
            for (idx = 0; idx < 28; idx = idx + 1) send_weight_i32(5'd17, req_params[idx], idx == 27);
        end
    endtask

    task write_input_cfg;
        begin
            for (idx = 0; idx < INPUT_DEPTH; idx = idx + 1) begin
                u_input_stream.send({{24{input_tb[idx][7]}}, input_tb[idx]}, 5'd0, idx == (INPUT_DEPTH-1));
            end
        end
    endtask

    task send_weight_i8;
        input [4:0] target;
        input signed [7:0] value;
        input last;
        begin
            u_weight_stream.send({{24{value[7]}}, value}, target, last);
        end
    endtask

    task send_weight_i32;
        input [4:0] target;
        input signed [31:0] value;
        input last;
        begin
            u_weight_stream.send(value, target, last);
        end
    endtask

    task run_sample;
        begin
            timeout = 0;
            u_axi_lite.write(ADDR_IRQ_STATUS, 32'd1);
            u_axi_lite.write(ADDR_CTRL, 32'd1);
            while ((irq !== 1'b1) && (timeout < TIMEOUT_CYCLES)) begin
                @(posedge clk);
                timeout = timeout + 1;
            end
            if (irq !== 1'b1) begin
                $display("FAIL tb_hw_tcn_csi_top_axi sample=%0d irq timeout (%0d cycles)",
                         sample_idx, timeout);
                errors = errors + 1;
            end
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

            u_axi_lite.read(ADDR_STATUS, read_data);
            if (read_data[1:0] !== 2'b11) begin
                $display("FAIL tb_hw_tcn_csi_top_axi sample=%0d status expected=0x3 actual=0x%0h",
                         sample_idx, read_data);
                errors = errors + 1;
            end

            u_axi_lite.read(ADDR_CLASS_OUT, read_data);
            if (read_data[2:0] !== expected_class[2:0]) begin
                $display("FAIL tb_hw_tcn_csi_top_axi sample=%0d class expected=%0d actual=%0d",
                         sample_idx, expected_class, read_data[2:0]);
                errors = errors + 1;
            end

            for (class_idx = 0; class_idx < NUM_CLASSES; class_idx = class_idx + 1) begin
                u_axi_lite.read(ADDR_LOGIT0 + (class_idx * 4), read_data);
                actual_logit = read_data[7:0];
                if (actual_logit !== expected_logits[class_idx]) begin
                    $display("FAIL tb_hw_tcn_csi_top_axi sample=%0d logit%0d expected=%0d actual=%0d",
                             sample_idx, class_idx, expected_logits[class_idx], actual_logit);
                    errors = errors + 1;
                end
            end

            $display("tb_hw_tcn_csi_top_axi sample=%0d checked class=%0d cycles=%0d",
                     sample_idx, expected_class, timeout);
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
                $display("FAIL tb_hw_tcn_csi_top_axi could not open %0s", filename);
                $finish;
            end
            code = $fscanf(fd, "%d\n", m_value);
            if (code != 1) begin
                $display("FAIL tb_hw_tcn_csi_top_axi read M %0s", filename);
                $finish;
            end
            code = $fscanf(fd, "%d\n", s_value);
            if (code != 1) begin
                $display("FAIL tb_hw_tcn_csi_top_axi read S %0s", filename);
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
                $display("FAIL tb_hw_tcn_csi_top_axi could not open %0s", filename);
                $finish;
            end
            for (read_count = 0; read_count < count; read_count = read_count + 1) begin
                code = $fscanf(fd, "%d\n", value);
                if (code != 1) begin
                    $display("FAIL tb_hw_tcn_csi_top_axi read_int8 %0s idx=%0d",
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
                $display("FAIL tb_hw_tcn_csi_top_axi could not open %0s", filename);
                $finish;
            end
            for (read_count = 0; read_count < count; read_count = read_count + 1) begin
                code = $fscanf(fd, "%d\n", value);
                if (code != 1) begin
                    $display("FAIL tb_hw_tcn_csi_top_axi read_int32 %0s idx=%0d",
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
