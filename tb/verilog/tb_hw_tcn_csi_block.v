`timescale 1ns/1ps

module tb_hw_tcn_csi_block;

`ifdef QHAR_TB_BLOCK3
    localparam BLOCK_ID = 3;
    localparam C_IN = 48;
    localparam C_OUT = 64;
    localparam DILATION = 4;
    localparam IS_BLOCK1 = 0;
`elsif QHAR_TB_BLOCK2
    localparam BLOCK_ID = 2;
    localparam C_IN = 32;
    localparam C_OUT = 48;
    localparam DILATION = 2;
    localparam IS_BLOCK1 = 0;
`else
    localparam BLOCK_ID = 1;
    localparam C_IN = 32;
    localparam C_OUT = 32;
    localparam DILATION = 1;
    localparam IS_BLOCK1 = 1;
`endif

    localparam T_LEN = 250;
    localparam K = 3;
    localparam SAMPLE_COUNT = 4;
    localparam TIMEOUT_CYCLES = 4000000;

    localparam DW_ACT_DEPTH = C_IN * T_LEN;
    localparam DW_W_DEPTH = C_IN * K;
    localparam DW_B_DEPTH = C_IN;
    localparam DW_OUT_DEPTH = C_IN * T_LEN;
    localparam PW_ACT_DEPTH = C_IN * T_LEN;
    localparam PW_W_DEPTH = C_OUT * C_IN;
    localparam PW_B_DEPTH = C_OUT;
    localparam PW_OUT_DEPTH = C_OUT * T_LEN;

    localparam DW_ACT_ADDR_W = (DW_ACT_DEPTH <= 1) ? 1 : $clog2(DW_ACT_DEPTH);
    localparam DW_W_ADDR_W = (DW_W_DEPTH <= 1) ? 1 : $clog2(DW_W_DEPTH);
    localparam DW_B_ADDR_W = (DW_B_DEPTH <= 1) ? 1 : $clog2(DW_B_DEPTH);
    localparam DW_OUT_ADDR_W = (DW_OUT_DEPTH <= 1) ? 1 : $clog2(DW_OUT_DEPTH);
    localparam PW_ACT_ADDR_W = (PW_ACT_DEPTH <= 1) ? 1 : $clog2(PW_ACT_DEPTH);
    localparam PW_W_ADDR_W = (PW_W_DEPTH <= 1) ? 1 : $clog2(PW_W_DEPTH);
    localparam PW_B_ADDR_W = (PW_B_DEPTH <= 1) ? 1 : $clog2(PW_B_DEPTH);
    localparam PW_OUT_ADDR_W = (PW_OUT_DEPTH <= 1) ? 1 : $clog2(PW_OUT_DEPTH);

    reg clk;
    reg rst;
    reg dw_start;
    reg pw_start;
    wire dw_busy;
    wire dw_done;
    wire pw_busy;
    wire pw_done;

    wire [DW_ACT_ADDR_W-1:0] dw_act_rd_addr;
    wire signed [7:0] dw_act_rd_data;
    wire [DW_W_ADDR_W-1:0] dw_weight_rd_addr;
    wire signed [7:0] dw_weight_rd_data;
    wire [DW_B_ADDR_W-1:0] dw_bias_rd_addr;
    wire signed [31:0] dw_bias_rd_data;
    wire dw_out_wr_en;
    wire [DW_OUT_ADDR_W-1:0] dw_out_wr_addr;
    wire signed [31:0] dw_out_wr_data;

    wire [PW_ACT_ADDR_W-1:0] pw_act_rd_addr;
    wire signed [7:0] pw_act_rd_data;
    wire [PW_W_ADDR_W-1:0] pw_weight_rd_addr;
    wire signed [7:0] pw_weight_rd_data;
    wire [PW_B_ADDR_W-1:0] pw_bias_rd_addr;
    wire signed [31:0] pw_bias_rd_data;
    wire pw_out_wr_en;
    wire [PW_OUT_ADDR_W-1:0] pw_out_wr_addr;
    wire signed [31:0] pw_out_wr_data;

    reg load_dw_act_we;
    reg [DW_ACT_ADDR_W-1:0] load_dw_act_addr;
    reg signed [7:0] load_dw_act_data;
    reg load_dw_w_we;
    reg [DW_W_ADDR_W-1:0] load_dw_w_addr;
    reg signed [7:0] load_dw_w_data;
    reg load_dw_b_we;
    reg [DW_B_ADDR_W-1:0] load_dw_b_addr;
    reg signed [31:0] load_dw_b_data;

    reg load_pw_act_we;
    reg [PW_ACT_ADDR_W-1:0] load_pw_act_addr;
    reg signed [7:0] load_pw_act_data;
    reg load_pw_w_we;
    reg [PW_W_ADDR_W-1:0] load_pw_w_addr;
    reg signed [7:0] load_pw_w_data;
    reg load_pw_b_we;
    reg [PW_B_ADDR_W-1:0] load_pw_b_addr;
    reg signed [31:0] load_pw_b_data;

    reg signed [7:0] input_tb [0:DW_ACT_DEPTH-1];
    reg signed [7:0] dw_weight_tb [0:DW_W_DEPTH-1];
    reg signed [31:0] dw_bias_tb [0:DW_B_DEPTH-1];
    reg signed [7:0] pw_weight_tb [0:PW_W_DEPTH-1];
    reg signed [31:0] pw_bias_tb [0:PW_B_DEPTH-1];
    reg signed [7:0] dw_i8_actual [0:DW_OUT_DEPTH-1];
    reg signed [7:0] pw_i8_actual [0:PW_OUT_DEPTH-1];
    reg signed [7:0] residual_i8_actual [0:PW_OUT_DEPTH-1];
    reg signed [7:0] relu_i8_actual [0:PW_OUT_DEPTH-1];
    reg signed [7:0] dw_i8_expected [0:DW_OUT_DEPTH-1];
    reg signed [7:0] pw_i8_expected [0:PW_OUT_DEPTH-1];
    reg signed [7:0] residual_i8_expected [0:PW_OUT_DEPTH-1];
    reg signed [7:0] relu_i8_expected [0:PW_OUT_DEPTH-1];

    reg signed [31:0] dw_m;
    reg [7:0] dw_s;
    reg signed [31:0] pw_m;
    reg [7:0] pw_s;
    reg signed [31:0] relu_m;
    reg [7:0] relu_s;
    reg signed [31:0] residual_left_m;
    reg [7:0] residual_left_s;
    reg signed [31:0] residual_right_m;
    reg [7:0] residual_right_s;

    reg signed [31:0] rq_acc;
    reg signed [31:0] rq_multiplier;
    reg [7:0] rq_shift;
    wire signed [7:0] rq_y;

    reg signed [7:0] residual_left_in;
    reg signed [7:0] residual_right_in;
    wire signed [7:0] residual_y;

    reg [1023:0] block_label;
    reg [1023:0] input_file;
    reg [1023:0] dw_w_file;
    reg [1023:0] dw_b_file;
    reg [1023:0] pw_w_file;
    reg [1023:0] pw_b_file;
    reg [1023:0] dw_expected_file;
    reg [1023:0] pw_expected_file;
    reg [1023:0] residual_expected_file;
    reg [1023:0] relu_expected_file;
    reg [1023:0] dw_requant_file;
    reg [1023:0] pw_requant_file;
    reg [1023:0] relu_requant_file;
    reg [1023:0] residual_left_requant_file;
    reg [1023:0] residual_right_requant_file;

    integer errors;
    integer idx;
    integer sample_idx;
    integer read_count;
    integer timeout;
    integer layer_errors;
    reg [7:0] sample_char;

    bram_sp #(.DATA_WIDTH(8), .DEPTH(DW_ACT_DEPTH), .ADDR_WIDTH(DW_ACT_ADDR_W)) u_dw_act_bram (
        .clk(clk),
        .wr_en(load_dw_act_we),
        .wr_addr(load_dw_act_addr),
        .wr_data(load_dw_act_data),
        .rd_addr(dw_act_rd_addr),
        .rd_data(dw_act_rd_data)
    );

    bram_sp #(.DATA_WIDTH(8), .DEPTH(DW_W_DEPTH), .ADDR_WIDTH(DW_W_ADDR_W)) u_dw_w_bram (
        .clk(clk),
        .wr_en(load_dw_w_we),
        .wr_addr(load_dw_w_addr),
        .wr_data(load_dw_w_data),
        .rd_addr(dw_weight_rd_addr),
        .rd_data(dw_weight_rd_data)
    );

    bram_sp #(.DATA_WIDTH(32), .DEPTH(DW_B_DEPTH), .ADDR_WIDTH(DW_B_ADDR_W)) u_dw_b_bram (
        .clk(clk),
        .wr_en(load_dw_b_we),
        .wr_addr(load_dw_b_addr),
        .wr_data(load_dw_b_data),
        .rd_addr(dw_bias_rd_addr),
        .rd_data(dw_bias_rd_data)
    );

    bram_sp #(.DATA_WIDTH(32), .DEPTH(DW_OUT_DEPTH), .ADDR_WIDTH(DW_OUT_ADDR_W)) u_dw_acc_bram (
        .clk(clk),
        .wr_en(dw_out_wr_en),
        .wr_addr(dw_out_wr_addr),
        .wr_data(dw_out_wr_data),
        .rd_addr({DW_OUT_ADDR_W{1'b0}}),
        .rd_data()
    );

    bram_sp #(.DATA_WIDTH(8), .DEPTH(PW_ACT_DEPTH), .ADDR_WIDTH(PW_ACT_ADDR_W)) u_pw_act_bram (
        .clk(clk),
        .wr_en(load_pw_act_we),
        .wr_addr(load_pw_act_addr),
        .wr_data(load_pw_act_data),
        .rd_addr(pw_act_rd_addr),
        .rd_data(pw_act_rd_data)
    );

    bram_sp #(.DATA_WIDTH(8), .DEPTH(PW_W_DEPTH), .ADDR_WIDTH(PW_W_ADDR_W)) u_pw_w_bram (
        .clk(clk),
        .wr_en(load_pw_w_we),
        .wr_addr(load_pw_w_addr),
        .wr_data(load_pw_w_data),
        .rd_addr(pw_weight_rd_addr),
        .rd_data(pw_weight_rd_data)
    );

    bram_sp #(.DATA_WIDTH(32), .DEPTH(PW_B_DEPTH), .ADDR_WIDTH(PW_B_ADDR_W)) u_pw_b_bram (
        .clk(clk),
        .wr_en(load_pw_b_we),
        .wr_addr(load_pw_b_addr),
        .wr_data(load_pw_b_data),
        .rd_addr(pw_bias_rd_addr),
        .rd_data(pw_bias_rd_data)
    );

    bram_sp #(.DATA_WIDTH(32), .DEPTH(PW_OUT_DEPTH), .ADDR_WIDTH(PW_OUT_ADDR_W)) u_pw_acc_bram (
        .clk(clk),
        .wr_en(pw_out_wr_en),
        .wr_addr(pw_out_wr_addr),
        .wr_data(pw_out_wr_data),
        .rd_addr({PW_OUT_ADDR_W{1'b0}}),
        .rd_data()
    );

    depthwise_conv1d_engine_mc #(
        .C(C_IN),
        .T_LEN(T_LEN),
        .K(K),
        .DILATION(DILATION),
        .DATA_WIDTH(8),
        .ACC_WIDTH(32)
    ) u_depthwise (
        .clk(clk),
        .rst(rst),
        .start(dw_start),
        .busy(dw_busy),
        .done(dw_done),
        .act_rd_addr(dw_act_rd_addr),
        .act_rd_data(dw_act_rd_data),
        .weight_rd_addr(dw_weight_rd_addr),
        .weight_rd_data(dw_weight_rd_data),
        .bias_rd_addr(dw_bias_rd_addr),
        .bias_rd_data(dw_bias_rd_data),
        .out_wr_en(dw_out_wr_en),
        .out_wr_addr(dw_out_wr_addr),
        .out_wr_data(dw_out_wr_data)
    );

    pointwise_conv1d_engine_mc #(
        .C_IN(C_IN),
        .C_OUT(C_OUT),
        .T_LEN(T_LEN),
        .DATA_WIDTH(8),
        .ACC_WIDTH(32)
    ) u_pointwise (
        .clk(clk),
        .rst(rst),
        .start(pw_start),
        .busy(pw_busy),
        .done(pw_done),
        .act_rd_addr(pw_act_rd_addr),
        .act_rd_data(pw_act_rd_data),
        .weight_rd_addr(pw_weight_rd_addr),
        .weight_rd_data(pw_weight_rd_data),
        .bias_rd_addr(pw_bias_rd_addr),
        .bias_rd_data(pw_bias_rd_data),
        .out_wr_en(pw_out_wr_en),
        .out_wr_addr(pw_out_wr_addr),
        .out_wr_data(pw_out_wr_data)
    );

    requantize #(.ROUND(1)) u_requant (
        .acc_in(rq_acc),
        .multiplier(rq_multiplier),
        .shift(rq_shift),
        .y_out(rq_y)
    );

    residual_add_requant_int8 #(.ROUND(1)) u_residual (
        .clk(clk),
        .left_in(residual_left_in),
        .right_in(residual_right_in),
        .left_multiplier(residual_left_m),
        .left_shift(residual_left_s),
        .right_multiplier(residual_right_m),
        .right_shift(residual_right_s),
        .y_out(residual_y)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        errors = 0;
        rst = 1'b1;
        dw_start = 1'b0;
        pw_start = 1'b0;
        load_dw_act_we = 1'b0;
        load_dw_act_addr = {DW_ACT_ADDR_W{1'b0}};
        load_dw_act_data = 8'sd0;
        load_dw_w_we = 1'b0;
        load_dw_w_addr = {DW_W_ADDR_W{1'b0}};
        load_dw_w_data = 8'sd0;
        load_dw_b_we = 1'b0;
        load_dw_b_addr = {DW_B_ADDR_W{1'b0}};
        load_dw_b_data = 32'sd0;
        load_pw_act_we = 1'b0;
        load_pw_act_addr = {PW_ACT_ADDR_W{1'b0}};
        load_pw_act_data = 8'sd0;
        load_pw_w_we = 1'b0;
        load_pw_w_addr = {PW_W_ADDR_W{1'b0}};
        load_pw_w_data = 8'sd0;
        load_pw_b_we = 1'b0;
        load_pw_b_addr = {PW_B_ADDR_W{1'b0}};
        load_pw_b_data = 32'sd0;
        rq_acc = 32'sd0;
        rq_multiplier = 32'sd1;
        rq_shift = 8'd0;
        residual_left_in = 8'sd0;
        residual_right_in = 8'sd0;

        set_files;
        load_vectors;

        repeat (3) @(posedge clk);
        rst = 1'b0;

        write_static_brams;
        for (sample_idx = 0; sample_idx < SAMPLE_COUNT; sample_idx = sample_idx + 1) begin
            if (sample_idx != 0) begin
                set_sample_files(sample_idx);
                load_sample_vectors;
            end
            run_and_compare_sample;
        end

        if (errors == 0) begin
            $display("%0s PASS block=%0d samples=%0d", block_label, BLOCK_ID, SAMPLE_COUNT);
        end else begin
            $display("%0s FAIL errors=%0d", block_label, errors);
        end
        $finish;
    end

    function automatic signed [31:0] i8_to_i32;
        input signed [7:0] value;
        begin
            i8_to_i32 = {{24{value[7]}}, value};
        end
    endfunction

    task set_files;
        begin
`ifdef QHAR_TB_BLOCK3
            block_label = "tb_hw_tcn_csi_block3";
            input_file = "tb/vectors/hw_tcn_csi/block2_relu_int8_sample_0.hex";
            dw_w_file = "tb/vectors/hw_tcn_csi/weights/block3_dw_weight_int8.hex";
            dw_b_file = "tb/vectors/hw_tcn_csi/biases/block3_dw_bias_int32.hex";
            pw_w_file = "tb/vectors/hw_tcn_csi/weights/block3_pw_weight_int8.hex";
            pw_b_file = "tb/vectors/hw_tcn_csi/biases/block3_pw_bias_int32.hex";
            dw_expected_file = "tb/vectors/hw_tcn_csi/block3_dw_int8_sample_0.hex";
            pw_expected_file = "tb/vectors/hw_tcn_csi/block3_pw_int8_sample_0.hex";
            residual_expected_file = "";
            relu_expected_file = "tb/vectors/hw_tcn_csi/block3_relu_int8_sample_0.hex";
            dw_requant_file = "tb/vectors/hw_tcn_csi/requant/block3_dw_acc_to_block3_dw_m_s.hex";
            pw_requant_file = "tb/vectors/hw_tcn_csi/requant/block3_pw_acc_to_block3_pw_m_s.hex";
            relu_requant_file = "tb/vectors/hw_tcn_csi/requant/block3_pw_to_block3_relu_m_s.hex";
            residual_left_requant_file = "";
            residual_right_requant_file = "";
`elsif QHAR_TB_BLOCK2
            block_label = "tb_hw_tcn_csi_block2";
            input_file = "tb/vectors/hw_tcn_csi/block1_relu_int8_sample_0.hex";
            dw_w_file = "tb/vectors/hw_tcn_csi/weights/block2_dw_weight_int8.hex";
            dw_b_file = "tb/vectors/hw_tcn_csi/biases/block2_dw_bias_int32.hex";
            pw_w_file = "tb/vectors/hw_tcn_csi/weights/block2_pw_weight_int8.hex";
            pw_b_file = "tb/vectors/hw_tcn_csi/biases/block2_pw_bias_int32.hex";
            dw_expected_file = "tb/vectors/hw_tcn_csi/block2_dw_int8_sample_0.hex";
            pw_expected_file = "tb/vectors/hw_tcn_csi/block2_pw_int8_sample_0.hex";
            residual_expected_file = "";
            relu_expected_file = "tb/vectors/hw_tcn_csi/block2_relu_int8_sample_0.hex";
            dw_requant_file = "tb/vectors/hw_tcn_csi/requant/block2_dw_acc_to_block2_dw_m_s.hex";
            pw_requant_file = "tb/vectors/hw_tcn_csi/requant/block2_pw_acc_to_block2_pw_m_s.hex";
            relu_requant_file = "tb/vectors/hw_tcn_csi/requant/block2_pw_to_block2_relu_m_s.hex";
            residual_left_requant_file = "";
            residual_right_requant_file = "";
`else
            block_label = "tb_hw_tcn_csi_block1";
            input_file = "tb/vectors/hw_tcn_csi/stem_int8_sample_0.hex";
            dw_w_file = "tb/vectors/hw_tcn_csi/weights/block1_dw_weight_int8.hex";
            dw_b_file = "tb/vectors/hw_tcn_csi/biases/block1_dw_bias_int32.hex";
            pw_w_file = "tb/vectors/hw_tcn_csi/weights/block1_pw_weight_int8.hex";
            pw_b_file = "tb/vectors/hw_tcn_csi/biases/block1_pw_bias_int32.hex";
            dw_expected_file = "tb/vectors/hw_tcn_csi/block1_dw_int8_sample_0.hex";
            pw_expected_file = "tb/vectors/hw_tcn_csi/block1_pw_int8_sample_0.hex";
            residual_expected_file = "tb/vectors/hw_tcn_csi/block1_residual_int8_sample_0.hex";
            relu_expected_file = "tb/vectors/hw_tcn_csi/block1_relu_int8_sample_0.hex";
            dw_requant_file = "tb/vectors/hw_tcn_csi/requant/block1_dw_acc_to_block1_dw_m_s.hex";
            pw_requant_file = "tb/vectors/hw_tcn_csi/requant/block1_pw_acc_to_block1_pw_m_s.hex";
            relu_requant_file = "tb/vectors/hw_tcn_csi/requant/block1_residual_to_block1_relu_m_s.hex";
            residual_left_requant_file = "tb/vectors/hw_tcn_csi/requant/block1_pw_to_block1_residual_m_s.hex";
            residual_right_requant_file = "tb/vectors/hw_tcn_csi/requant/stem_to_block1_residual_m_s.hex";
`endif
        end
    endtask

    task set_sample_files;
        input integer sample;
        begin
            sample_char = 8'd48 + sample[7:0];
`ifdef QHAR_TB_BLOCK3
            input_file = {"tb/vectors/hw_tcn_csi/block2_relu_int8_sample_", sample_char, ".hex"};
            dw_expected_file = {"tb/vectors/hw_tcn_csi/block3_dw_int8_sample_", sample_char, ".hex"};
            pw_expected_file = {"tb/vectors/hw_tcn_csi/block3_pw_int8_sample_", sample_char, ".hex"};
            residual_expected_file = "";
            relu_expected_file = {"tb/vectors/hw_tcn_csi/block3_relu_int8_sample_", sample_char, ".hex"};
`elsif QHAR_TB_BLOCK2
            input_file = {"tb/vectors/hw_tcn_csi/block1_relu_int8_sample_", sample_char, ".hex"};
            dw_expected_file = {"tb/vectors/hw_tcn_csi/block2_dw_int8_sample_", sample_char, ".hex"};
            pw_expected_file = {"tb/vectors/hw_tcn_csi/block2_pw_int8_sample_", sample_char, ".hex"};
            residual_expected_file = "";
            relu_expected_file = {"tb/vectors/hw_tcn_csi/block2_relu_int8_sample_", sample_char, ".hex"};
`else
            input_file = {"tb/vectors/hw_tcn_csi/stem_int8_sample_", sample_char, ".hex"};
            dw_expected_file = {"tb/vectors/hw_tcn_csi/block1_dw_int8_sample_", sample_char, ".hex"};
            pw_expected_file = {"tb/vectors/hw_tcn_csi/block1_pw_int8_sample_", sample_char, ".hex"};
            residual_expected_file = {"tb/vectors/hw_tcn_csi/block1_residual_int8_sample_", sample_char, ".hex"};
            relu_expected_file = {"tb/vectors/hw_tcn_csi/block1_relu_int8_sample_", sample_char, ".hex"};
`endif
        end
    endtask

    task load_vectors;
        begin
            load_int8(input_file, DW_ACT_DEPTH, 0);
            load_int8(dw_w_file, DW_W_DEPTH, 1);
            load_int32(dw_b_file, DW_B_DEPTH, 0);
            load_int8(pw_w_file, PW_W_DEPTH, 2);
            load_int32(pw_b_file, PW_B_DEPTH, 1);
            load_int8(dw_expected_file, DW_OUT_DEPTH, 3);
            load_int8(pw_expected_file, PW_OUT_DEPTH, 4);
            if (IS_BLOCK1) begin
                load_int8(residual_expected_file, PW_OUT_DEPTH, 5);
                load_m_s(residual_left_requant_file, 3);
                load_m_s(residual_right_requant_file, 4);
            end
            load_int8(relu_expected_file, PW_OUT_DEPTH, 6);
            load_m_s(dw_requant_file, 0);
            load_m_s(pw_requant_file, 1);
            load_m_s(relu_requant_file, 2);
        end
    endtask

    task load_sample_vectors;
        begin
            load_int8(input_file, DW_ACT_DEPTH, 0);
            load_int8(dw_expected_file, DW_OUT_DEPTH, 3);
            load_int8(pw_expected_file, PW_OUT_DEPTH, 4);
            if (IS_BLOCK1) begin
                load_int8(residual_expected_file, PW_OUT_DEPTH, 5);
            end
            load_int8(relu_expected_file, PW_OUT_DEPTH, 6);
        end
    endtask

    task write_static_brams;
        begin
            for (idx = 0; idx < DW_W_DEPTH; idx = idx + 1) begin
                write_i8_bram(1, idx, dw_weight_tb[idx]);
            end
            for (idx = 0; idx < DW_B_DEPTH; idx = idx + 1) begin
                write_i32_bram(0, idx, dw_bias_tb[idx]);
            end
            for (idx = 0; idx < PW_W_DEPTH; idx = idx + 1) begin
                write_i8_bram(3, idx, pw_weight_tb[idx]);
            end
            for (idx = 0; idx < PW_B_DEPTH; idx = idx + 1) begin
                write_i32_bram(1, idx, pw_bias_tb[idx]);
            end
        end
    endtask

    task write_depthwise_activation;
        begin
            for (idx = 0; idx < DW_ACT_DEPTH; idx = idx + 1) begin
                write_i8_bram(0, idx, input_tb[idx]);
            end
        end
    endtask

    task write_pointwise_activation;
        begin
            for (idx = 0; idx < PW_ACT_DEPTH; idx = idx + 1) begin
                write_i8_bram(2, idx, dw_i8_actual[idx]);
            end
        end
    endtask

    task run_and_compare_sample;
        begin
            write_depthwise_activation;
            run_depthwise;
            build_depthwise_int8;
            compare_depthwise;

            write_pointwise_activation;
            run_pointwise;
            build_pointwise_int8;
            compare_pointwise;

            build_block_output;
            compare_block_output;
        end
    endtask

    task run_depthwise;
        begin
            timeout = 0;
            @(negedge clk);
            dw_start = 1'b1;
            @(negedge clk);
            dw_start = 1'b0;
            while ((dw_done !== 1'b1) && (timeout < TIMEOUT_CYCLES)) begin
                @(posedge clk);
                timeout = timeout + 1;
            end
            if (dw_done !== 1'b1) begin
                $display("FAIL %0s sample=%0d depthwise done timeout busy=%0b",
                         block_label, sample_idx, dw_busy);
                errors = errors + 1;
            end
            @(posedge clk);
        end
    endtask

    task run_pointwise;
        begin
            timeout = 0;
            @(negedge clk);
            pw_start = 1'b1;
            @(negedge clk);
            pw_start = 1'b0;
            while ((pw_done !== 1'b1) && (timeout < TIMEOUT_CYCLES)) begin
                @(posedge clk);
                timeout = timeout + 1;
            end
            if (pw_done !== 1'b1) begin
                $display("FAIL %0s sample=%0d pointwise done timeout busy=%0b",
                         block_label, sample_idx, pw_busy);
                errors = errors + 1;
            end
            @(posedge clk);
        end
    endtask

    task build_depthwise_int8;
        begin
            rq_multiplier = dw_m;
            rq_shift = dw_s;
            for (idx = 0; idx < DW_OUT_DEPTH; idx = idx + 1) begin
                rq_acc = u_dw_acc_bram.mem[idx];
                #1;
                dw_i8_actual[idx] = rq_y;
            end
        end
    endtask

    task build_pointwise_int8;
        begin
            rq_multiplier = pw_m;
            rq_shift = pw_s;
            for (idx = 0; idx < PW_OUT_DEPTH; idx = idx + 1) begin
                rq_acc = u_pw_acc_bram.mem[idx];
                #1;
                pw_i8_actual[idx] = rq_y;
            end
        end
    endtask

    task build_block_output;
        begin
            if (IS_BLOCK1) begin
                for (idx = 0; idx < PW_OUT_DEPTH; idx = idx + 1) begin
                    residual_left_in = pw_i8_actual[idx];
                    residual_right_in = input_tb[idx];
                    #1;
                    residual_i8_actual[idx] = residual_y;
                    rq_acc = (residual_y < 0) ? 32'sd0 : i8_to_i32(residual_y);
                    rq_multiplier = relu_m;
                    rq_shift = relu_s;
                    #1;
                    relu_i8_actual[idx] = rq_y;
                end
            end else begin
                for (idx = 0; idx < PW_OUT_DEPTH; idx = idx + 1) begin
                    rq_acc = (pw_i8_actual[idx] < 0) ? 32'sd0 : i8_to_i32(pw_i8_actual[idx]);
                    rq_multiplier = relu_m;
                    rq_shift = relu_s;
                    #1;
                    relu_i8_actual[idx] = rq_y;
                end
            end
        end
    endtask

    task compare_depthwise;
        begin
            layer_errors = 0;
            for (idx = 0; idx < DW_OUT_DEPTH; idx = idx + 1) begin
                if (dw_i8_actual[idx] !== dw_i8_expected[idx]) begin
                    if (layer_errors < 16) begin
                        $display("FAIL %0s sample=%0d depthwise idx=%0d expected=%0d actual=%0d",
                                 block_label, sample_idx, idx,
                                 dw_i8_expected[idx], dw_i8_actual[idx]);
                    end
                    layer_errors = layer_errors + 1;
                    errors = errors + 1;
                end
            end
            $display("%0s sample=%0d depthwise mismatches=%0d",
                     block_label, sample_idx, layer_errors);
        end
    endtask

    task compare_pointwise;
        begin
            layer_errors = 0;
            for (idx = 0; idx < PW_OUT_DEPTH; idx = idx + 1) begin
                if (pw_i8_actual[idx] !== pw_i8_expected[idx]) begin
                    if (layer_errors < 16) begin
                        $display("FAIL %0s sample=%0d pointwise idx=%0d expected=%0d actual=%0d",
                                 block_label, sample_idx, idx,
                                 pw_i8_expected[idx], pw_i8_actual[idx]);
                    end
                    layer_errors = layer_errors + 1;
                    errors = errors + 1;
                end
            end
            $display("%0s sample=%0d pointwise mismatches=%0d",
                     block_label, sample_idx, layer_errors);
        end
    endtask

    task compare_block_output;
        begin
            if (IS_BLOCK1) begin
                layer_errors = 0;
                for (idx = 0; idx < PW_OUT_DEPTH; idx = idx + 1) begin
                    if (residual_i8_actual[idx] !== residual_i8_expected[idx]) begin
                        if (layer_errors < 16) begin
                            $display("FAIL %0s sample=%0d residual idx=%0d expected=%0d actual=%0d",
                                     block_label, sample_idx, idx,
                                     residual_i8_expected[idx], residual_i8_actual[idx]);
                        end
                        layer_errors = layer_errors + 1;
                        errors = errors + 1;
                    end
                end
                $display("%0s sample=%0d residual mismatches=%0d",
                         block_label, sample_idx, layer_errors);
            end

            layer_errors = 0;
            for (idx = 0; idx < PW_OUT_DEPTH; idx = idx + 1) begin
                if (relu_i8_actual[idx] !== relu_i8_expected[idx]) begin
                    if (layer_errors < 16) begin
                        $display("FAIL %0s sample=%0d relu idx=%0d expected=%0d actual=%0d",
                                 block_label, sample_idx, idx,
                                 relu_i8_expected[idx], relu_i8_actual[idx]);
                    end
                    layer_errors = layer_errors + 1;
                    errors = errors + 1;
                end
            end
            $display("%0s sample=%0d relu mismatches=%0d",
                     block_label, sample_idx, layer_errors);
        end
    endtask

    task write_i8_bram;
        input integer target;
        input integer addr;
        input signed [7:0] value;
        begin
            @(negedge clk);
            load_dw_act_we = 1'b0;
            load_dw_w_we = 1'b0;
            load_pw_act_we = 1'b0;
            load_pw_w_we = 1'b0;
            case (target)
                0: begin
                    load_dw_act_we = 1'b1;
                    load_dw_act_addr = addr[DW_ACT_ADDR_W-1:0];
                    load_dw_act_data = value;
                end
                1: begin
                    load_dw_w_we = 1'b1;
                    load_dw_w_addr = addr[DW_W_ADDR_W-1:0];
                    load_dw_w_data = value;
                end
                2: begin
                    load_pw_act_we = 1'b1;
                    load_pw_act_addr = addr[PW_ACT_ADDR_W-1:0];
                    load_pw_act_data = value;
                end
                3: begin
                    load_pw_w_we = 1'b1;
                    load_pw_w_addr = addr[PW_W_ADDR_W-1:0];
                    load_pw_w_data = value;
                end
                default: ;
            endcase
            @(negedge clk);
            load_dw_act_we = 1'b0;
            load_dw_w_we = 1'b0;
            load_pw_act_we = 1'b0;
            load_pw_w_we = 1'b0;
        end
    endtask

    task write_i32_bram;
        input integer target;
        input integer addr;
        input signed [31:0] value;
        begin
            @(negedge clk);
            load_dw_b_we = 1'b0;
            load_pw_b_we = 1'b0;
            case (target)
                0: begin
                    load_dw_b_we = 1'b1;
                    load_dw_b_addr = addr[DW_B_ADDR_W-1:0];
                    load_dw_b_data = value;
                end
                1: begin
                    load_pw_b_we = 1'b1;
                    load_pw_b_addr = addr[PW_B_ADDR_W-1:0];
                    load_pw_b_data = value;
                end
                default: ;
            endcase
            @(negedge clk);
            load_dw_b_we = 1'b0;
            load_pw_b_we = 1'b0;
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
                $display("FAIL %0s could not open %0s", block_label, filename);
                $finish;
            end
            for (read_count = 0; read_count < count; read_count = read_count + 1) begin
                code = $fscanf(fd, "%d\n", value);
                if (code != 1) begin
                    $display("FAIL %0s read_int8 %0s idx=%0d", block_label, filename, read_count);
                    $finish;
                end
                case (target)
                    0: input_tb[read_count] = value[7:0];
                    1: dw_weight_tb[read_count] = value[7:0];
                    2: pw_weight_tb[read_count] = value[7:0];
                    3: dw_i8_expected[read_count] = value[7:0];
                    4: pw_i8_expected[read_count] = value[7:0];
                    5: residual_i8_expected[read_count] = value[7:0];
                    6: relu_i8_expected[read_count] = value[7:0];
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
                $display("FAIL %0s could not open %0s", block_label, filename);
                $finish;
            end
            for (read_count = 0; read_count < count; read_count = read_count + 1) begin
                code = $fscanf(fd, "%d\n", value);
                if (code != 1) begin
                    $display("FAIL %0s read_int32 %0s idx=%0d", block_label, filename, read_count);
                    $finish;
                end
                case (target)
                    0: dw_bias_tb[read_count] = value;
                    1: pw_bias_tb[read_count] = value;
                    default: ;
                endcase
            end
            $fclose(fd);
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
                $display("FAIL %0s could not open %0s", block_label, filename);
                $finish;
            end
            code = $fscanf(fd, "%d\n", m_value);
            if (code != 1) begin
                $display("FAIL %0s read multiplier %0s", block_label, filename);
                $finish;
            end
            code = $fscanf(fd, "%d\n", s_value);
            if (code != 1) begin
                $display("FAIL %0s read shift %0s", block_label, filename);
                $finish;
            end
            case (target)
                0: begin
                    dw_m = m_value;
                    dw_s = s_value[7:0];
                end
                1: begin
                    pw_m = m_value;
                    pw_s = s_value[7:0];
                end
                2: begin
                    relu_m = m_value;
                    relu_s = s_value[7:0];
                end
                3: begin
                    residual_left_m = m_value;
                    residual_left_s = s_value[7:0];
                end
                4: begin
                    residual_right_m = m_value;
                    residual_right_s = s_value[7:0];
                end
                default: ;
            endcase
            $fclose(fd);
        end
    endtask

endmodule
