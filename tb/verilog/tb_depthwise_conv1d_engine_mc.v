`timescale 1ns/1ps

module tb_depthwise_conv1d_engine_mc;

    localparam C = 2;
    localparam T_LEN = 6;
    localparam K = 3;
    localparam DILATION = 2;

    localparam ACT_DEPTH = C * T_LEN;
    localparam W_DEPTH = C * K;
    localparam B_DEPTH = C;
    localparam OUT_DEPTH = C * T_LEN;

    localparam ACT_ADDR_W = (ACT_DEPTH <= 1) ? 1 : $clog2(ACT_DEPTH);
    localparam W_ADDR_W = (W_DEPTH <= 1) ? 1 : $clog2(W_DEPTH);
    localparam B_ADDR_W = (B_DEPTH <= 1) ? 1 : $clog2(B_DEPTH);
    localparam OUT_ADDR_W = (OUT_DEPTH <= 1) ? 1 : $clog2(OUT_DEPTH);

    reg clk;
    reg rst;
    reg start;
    wire busy;
    wire done;

    wire [ACT_ADDR_W-1:0] act_rd_addr;
    wire signed [7:0] act_rd_data;
    wire [W_ADDR_W-1:0] weight_rd_addr;
    wire signed [7:0] weight_rd_data;
    wire [B_ADDR_W-1:0] bias_rd_addr;
    wire signed [31:0] bias_rd_data;
    wire out_wr_en;
    wire [OUT_ADDR_W-1:0] out_wr_addr;
    wire signed [31:0] out_wr_data;

    reg load_act_we;
    reg [ACT_ADDR_W-1:0] load_act_addr;
    reg signed [7:0] load_act_data;
    reg load_w_we;
    reg [W_ADDR_W-1:0] load_w_addr;
    reg signed [7:0] load_w_data;
    reg load_b_we;
    reg [B_ADDR_W-1:0] load_b_addr;
    reg signed [31:0] load_b_data;

    reg [OUT_ADDR_W-1:0] scan_addr;
    wire signed [31:0] scan_data;

    reg signed [7:0] act_ref [0:ACT_DEPTH-1];
    reg signed [7:0] w_ref [0:W_DEPTH-1];
    reg signed [31:0] b_ref [0:B_DEPTH-1];
    reg signed [31:0] expected [0:OUT_DEPTH-1];

    integer errors;
    integer idx;
    integer ch;
    integer t_idx;
    integer k_idx;
    integer in_t;
    integer acc;
    integer timeout;

    bram_sp #(.DATA_WIDTH(8), .DEPTH(ACT_DEPTH), .ADDR_WIDTH(ACT_ADDR_W)) u_act_bram (
        .clk(clk),
        .wr_en(load_act_we),
        .wr_addr(load_act_addr),
        .wr_data(load_act_data),
        .rd_addr(act_rd_addr),
        .rd_data(act_rd_data)
    );

    bram_sp #(.DATA_WIDTH(8), .DEPTH(W_DEPTH), .ADDR_WIDTH(W_ADDR_W)) u_w_bram (
        .clk(clk),
        .wr_en(load_w_we),
        .wr_addr(load_w_addr),
        .wr_data(load_w_data),
        .rd_addr(weight_rd_addr),
        .rd_data(weight_rd_data)
    );

    bram_sp #(.DATA_WIDTH(32), .DEPTH(B_DEPTH), .ADDR_WIDTH(B_ADDR_W)) u_b_bram (
        .clk(clk),
        .wr_en(load_b_we),
        .wr_addr(load_b_addr),
        .wr_data(load_b_data),
        .rd_addr(bias_rd_addr),
        .rd_data(bias_rd_data)
    );

    bram_sp #(.DATA_WIDTH(32), .DEPTH(OUT_DEPTH), .ADDR_WIDTH(OUT_ADDR_W)) u_out_bram (
        .clk(clk),
        .wr_en(out_wr_en),
        .wr_addr(out_wr_addr),
        .wr_data(out_wr_data),
        .rd_addr(scan_addr),
        .rd_data(scan_data)
    );

    depthwise_conv1d_engine_mc #(
        .C(C),
        .T_LEN(T_LEN),
        .K(K),
        .DILATION(DILATION),
        .DATA_WIDTH(8),
        .ACC_WIDTH(32)
    ) dut (
        .clk(clk),
        .rst(rst),
        .start(start),
        .busy(busy),
        .done(done),
        .act_rd_addr(act_rd_addr),
        .act_rd_data(act_rd_data),
        .weight_rd_addr(weight_rd_addr),
        .weight_rd_data(weight_rd_data),
        .bias_rd_addr(bias_rd_addr),
        .bias_rd_data(bias_rd_data),
        .out_wr_en(out_wr_en),
        .out_wr_addr(out_wr_addr),
        .out_wr_data(out_wr_data)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        errors = 0;
        timeout = 0;
        rst = 1'b1;
        start = 1'b0;
        load_act_we = 1'b0;
        load_act_addr = {ACT_ADDR_W{1'b0}};
        load_act_data = 8'sd0;
        load_w_we = 1'b0;
        load_w_addr = {W_ADDR_W{1'b0}};
        load_w_data = 8'sd0;
        load_b_we = 1'b0;
        load_b_addr = {B_ADDR_W{1'b0}};
        load_b_data = 32'sd0;
        scan_addr = {OUT_ADDR_W{1'b0}};

        act_ref[0] = 8'sd1;
        act_ref[1] = -8'sd2;
        act_ref[2] = 8'sd3;
        act_ref[3] = 8'sd4;
        act_ref[4] = -8'sd5;
        act_ref[5] = 8'sd6;
        act_ref[6] = -8'sd1;
        act_ref[7] = 8'sd2;
        act_ref[8] = 8'sd0;
        act_ref[9] = -8'sd3;
        act_ref[10] = 8'sd5;
        act_ref[11] = -8'sd7;

        w_ref[0] = 8'sd1;
        w_ref[1] = 8'sd2;
        w_ref[2] = -8'sd3;
        w_ref[3] = -8'sd2;
        w_ref[4] = 8'sd1;
        w_ref[5] = 8'sd4;

        b_ref[0] = 32'sd7;
        b_ref[1] = -32'sd5;

        compute_expected;

        repeat (2) @(posedge clk);
        rst = 1'b0;
        @(posedge clk);

        for (idx = 0; idx < ACT_DEPTH; idx = idx + 1) begin
            write_act(idx, act_ref[idx]);
        end
        for (idx = 0; idx < W_DEPTH; idx = idx + 1) begin
            write_weight(idx, w_ref[idx]);
        end
        for (idx = 0; idx < B_DEPTH; idx = idx + 1) begin
            write_bias(idx, b_ref[idx]);
        end

        @(negedge clk);
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;

        while ((done !== 1'b1) && (timeout < 1000)) begin
            @(posedge clk);
            timeout = timeout + 1;
        end

        if (done !== 1'b1) begin
            $display("FAIL tb_depthwise_conv1d_engine_mc done timeout busy=%0b", busy);
            errors = errors + 1;
        end

        @(posedge clk);
        for (idx = 0; idx < OUT_DEPTH; idx = idx + 1) begin
            @(negedge clk);
            scan_addr = idx[OUT_ADDR_W-1:0];
            @(posedge clk);
            #1;
            if (scan_data !== expected[idx]) begin
                $display("FAIL tb_depthwise_conv1d_engine_mc idx=%0d expected=%0d actual=%0d",
                         idx, expected[idx], scan_data);
                errors = errors + 1;
            end
        end

        if (errors == 0) begin
            $display("tb_depthwise_conv1d_engine_mc PASS");
        end else begin
            $display("tb_depthwise_conv1d_engine_mc FAIL errors=%0d", errors);
        end
        $finish;
    end

    task compute_expected;
        begin
            for (ch = 0; ch < C; ch = ch + 1) begin
                for (t_idx = 0; t_idx < T_LEN; t_idx = t_idx + 1) begin
                    acc = b_ref[ch];
                    for (k_idx = 0; k_idx < K; k_idx = k_idx + 1) begin
                        in_t = t_idx + ((k_idx - (K / 2)) * DILATION);
                        if ((in_t >= 0) && (in_t < T_LEN)) begin
                            acc = acc
                                + act_ref[(ch*T_LEN)+in_t]
                                * w_ref[(ch*K)+k_idx];
                        end
                    end
                    expected[(ch*T_LEN)+t_idx] = acc;
                end
            end
        end
    endtask

    task write_act;
        input integer addr;
        input signed [7:0] value;
        begin
            @(negedge clk);
            load_act_we = 1'b1;
            load_act_addr = addr[ACT_ADDR_W-1:0];
            load_act_data = value;
            @(negedge clk);
            load_act_we = 1'b0;
        end
    endtask

    task write_weight;
        input integer addr;
        input signed [7:0] value;
        begin
            @(negedge clk);
            load_w_we = 1'b1;
            load_w_addr = addr[W_ADDR_W-1:0];
            load_w_data = value;
            @(negedge clk);
            load_w_we = 1'b0;
        end
    endtask

    task write_bias;
        input integer addr;
        input signed [31:0] value;
        begin
            @(negedge clk);
            load_b_we = 1'b1;
            load_b_addr = addr[B_ADDR_W-1:0];
            load_b_data = value;
            @(negedge clk);
            load_b_we = 1'b0;
        end
    endtask

endmodule
