`timescale 1ns/1ps

module tb_conv1d_engine_mc_pack4;

    localparam C_IN = 2;
    localparam C_OUT = 2;
    localparam T_LEN = 4;
    localparam K = 3;
    localparam PAD = 1;
    localparam LANES = 4;
    localparam TOTAL_TAPS = C_IN * K;
    localparam TAP_GROUPS = (TOTAL_TAPS + LANES - 1) / LANES;

    localparam ACT_PACK_DEPTH = T_LEN * TAP_GROUPS;
    localparam W_PACK_DEPTH   = C_OUT * TAP_GROUPS;
    localparam B_DEPTH        = C_OUT;
    localparam OUT_DEPTH      = C_OUT * T_LEN;

    localparam ACT_PACK_AW = (ACT_PACK_DEPTH <= 1) ? 1 : $clog2(ACT_PACK_DEPTH);
    localparam W_PACK_AW   = (W_PACK_DEPTH   <= 1) ? 1 : $clog2(W_PACK_DEPTH);
    localparam B_ADDR_W    = (B_DEPTH        <= 1) ? 1 : $clog2(B_DEPTH);
    localparam OUT_ADDR_W  = (OUT_DEPTH      <= 1) ? 1 : $clog2(OUT_DEPTH);

    reg  clk;
    reg  rst;
    reg  start;
    wire busy;
    wire done;

    wire [ACT_PACK_AW-1:0] act_pack_rd_addr;
    wire [31:0]            act_pack_rd_data;
    wire [W_PACK_AW-1:0]   weight_pack_rd_addr;
    wire [31:0]            weight_pack_rd_data;
    wire [B_ADDR_W-1:0]    bias_rd_addr;
    wire signed [31:0]     bias_rd_data;
    wire                   out_wr_en;
    wire [OUT_ADDR_W-1:0]  out_wr_addr;
    wire signed [31:0]     out_wr_data;

    reg                    load_act_we;
    reg [ACT_PACK_AW-1:0]  load_act_addr;
    reg [31:0]             load_act_data;
    reg                    load_w_we;
    reg [W_PACK_AW-1:0]    load_w_addr;
    reg [31:0]             load_w_data;
    reg                    load_b_we;
    reg [B_ADDR_W-1:0]     load_b_addr;
    reg signed [31:0]      load_b_data;
    reg [OUT_ADDR_W-1:0]   scan_addr;
    wire signed [31:0]     scan_data;

    reg signed [7:0]  act_ref [0:(C_IN*T_LEN)-1];
    reg signed [7:0]  w_ref   [0:(C_OUT*C_IN*K)-1];
    reg signed [31:0] b_ref   [0:B_DEPTH-1];
    reg signed [31:0] expected [0:OUT_DEPTH-1];
    reg [31:0] act_pack_ref [0:ACT_PACK_DEPTH-1];
    reg [31:0] w_pack_ref [0:W_PACK_DEPTH-1];

    integer errors;
    integer idx;
    integer out_ch_g;
    integer t_idx_g;
    integer in_ch_g;
    integer k_idx_g;
    integer in_t_g;
    integer group_g;
    integer lane_g;
    integer tap_idx_g;
    integer acc_g;
    integer timeout;

    bram_sp #(.DATA_WIDTH(32), .DEPTH(ACT_PACK_DEPTH), .ADDR_WIDTH(ACT_PACK_AW)) act_pack_bram (
        .clk(clk),
        .wr_en(load_act_we),
        .wr_addr(load_act_addr),
        .wr_data(load_act_data),
        .rd_addr(act_pack_rd_addr),
        .rd_data(act_pack_rd_data)
    );

    bram_sp #(.DATA_WIDTH(32), .DEPTH(W_PACK_DEPTH), .ADDR_WIDTH(W_PACK_AW)) w_pack_bram (
        .clk(clk),
        .wr_en(load_w_we),
        .wr_addr(load_w_addr),
        .wr_data(load_w_data),
        .rd_addr(weight_pack_rd_addr),
        .rd_data(weight_pack_rd_data)
    );

    bram_sp #(.DATA_WIDTH(32), .DEPTH(B_DEPTH), .ADDR_WIDTH(B_ADDR_W)) b_bram (
        .clk(clk),
        .wr_en(load_b_we),
        .wr_addr(load_b_addr),
        .wr_data(load_b_data),
        .rd_addr(bias_rd_addr),
        .rd_data(bias_rd_data)
    );

    bram_sp #(.DATA_WIDTH(32), .DEPTH(OUT_DEPTH), .ADDR_WIDTH(OUT_ADDR_W)) out_bram (
        .clk(clk),
        .wr_en(out_wr_en),
        .wr_addr(out_wr_addr),
        .wr_data(out_wr_data),
        .rd_addr(scan_addr),
        .rd_data(scan_data)
    );

    conv1d_engine_mc_pack4 #(
        .C_IN(C_IN),
        .C_OUT(C_OUT),
        .T_LEN(T_LEN),
        .K(K),
        .LANES(LANES),
        .DATA_WIDTH(8),
        .ACC_WIDTH(32)
    ) dut (
        .clk(clk),
        .rst(rst),
        .start(start),
        .busy(busy),
        .done(done),
        .act_pack_rd_addr(act_pack_rd_addr),
        .act_pack_rd_data(act_pack_rd_data),
        .weight_pack_rd_addr(weight_pack_rd_addr),
        .weight_pack_rd_data(weight_pack_rd_data),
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
        load_act_addr = {ACT_PACK_AW{1'b0}};
        load_act_data = 32'd0;
        load_w_we = 1'b0;
        load_w_addr = {W_PACK_AW{1'b0}};
        load_w_data = 32'd0;
        load_b_we = 1'b0;
        load_b_addr = {B_ADDR_W{1'b0}};
        load_b_data = 32'sd0;
        scan_addr = {OUT_ADDR_W{1'b0}};

        act_ref[0] =  8'sd1;
        act_ref[1] = -8'sd2;
        act_ref[2] =  8'sd3;
        act_ref[3] =  8'sd4;
        act_ref[4] = -8'sd1;
        act_ref[5] =  8'sd2;
        act_ref[6] = -8'sd3;
        act_ref[7] =  8'sd1;

        for (idx = 0; idx < C_OUT*C_IN*K; idx = idx + 1) begin
            w_ref[idx] = idx - 4;
        end
        b_ref[0] =  32'sd5;
        b_ref[1] = -32'sd7;

        compute_expected;
        pack_inputs;
        pack_weights;

        repeat (2) @(posedge clk);
        rst = 1'b0;
        @(posedge clk);

        for (idx = 0; idx < ACT_PACK_DEPTH; idx = idx + 1) begin
            @(negedge clk);
            load_act_we = 1'b1;
            load_act_addr = idx[ACT_PACK_AW-1:0];
            load_act_data = act_pack_ref[idx];
        end
        @(negedge clk);
        load_act_we = 1'b0;

        for (idx = 0; idx < W_PACK_DEPTH; idx = idx + 1) begin
            @(negedge clk);
            load_w_we = 1'b1;
            load_w_addr = idx[W_PACK_AW-1:0];
            load_w_data = w_pack_ref[idx];
        end
        @(negedge clk);
        load_w_we = 1'b0;

        for (idx = 0; idx < B_DEPTH; idx = idx + 1) begin
            @(negedge clk);
            load_b_we = 1'b1;
            load_b_addr = idx[B_ADDR_W-1:0];
            load_b_data = b_ref[idx];
        end
        @(negedge clk);
        load_b_we = 1'b0;

        @(negedge clk);
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;

        timeout = 0;
        while ((done !== 1'b1) && (timeout < 5000)) begin
            @(posedge clk);
            timeout = timeout + 1;
        end

        if (done !== 1'b1) begin
            $display("FAIL tb_conv1d_engine_mc_pack4 done not asserted within timeout");
            errors = errors + 1;
        end

        @(posedge clk);
        for (idx = 0; idx < OUT_DEPTH; idx = idx + 1) begin
            @(negedge clk);
            scan_addr = idx[OUT_ADDR_W-1:0];
            @(posedge clk);
            #1;
            if (scan_data !== expected[idx]) begin
                $display("FAIL tb_conv1d_engine_mc_pack4 idx=%0d expected=%0d actual=%0d",
                         idx, expected[idx], scan_data);
                errors = errors + 1;
            end
        end

        if (errors == 0) begin
            $display("tb_conv1d_engine_mc_pack4 PASS");
        end else begin
            $display("tb_conv1d_engine_mc_pack4 FAIL errors=%0d", errors);
        end
        $finish;
    end

    task compute_expected;
        begin
            for (out_ch_g = 0; out_ch_g < C_OUT; out_ch_g = out_ch_g + 1) begin
                for (t_idx_g = 0; t_idx_g < T_LEN; t_idx_g = t_idx_g + 1) begin
                    acc_g = b_ref[out_ch_g];
                    for (in_ch_g = 0; in_ch_g < C_IN; in_ch_g = in_ch_g + 1) begin
                        for (k_idx_g = 0; k_idx_g < K; k_idx_g = k_idx_g + 1) begin
                            in_t_g = t_idx_g + k_idx_g - PAD;
                            if ((in_t_g >= 0) && (in_t_g < T_LEN)) begin
                                acc_g = acc_g
                                    + act_ref[(in_ch_g*T_LEN)+in_t_g]
                                    * w_ref[((out_ch_g*C_IN+in_ch_g)*K)+k_idx_g];
                            end
                        end
                    end
                    expected[(out_ch_g*T_LEN)+t_idx_g] = acc_g;
                end
            end
        end
    endtask

    task pack_inputs;
        begin
            for (t_idx_g = 0; t_idx_g < T_LEN; t_idx_g = t_idx_g + 1) begin
                for (group_g = 0; group_g < TAP_GROUPS; group_g = group_g + 1) begin
                    idx = (t_idx_g * TAP_GROUPS) + group_g;
                    act_pack_ref[idx] = 32'd0;
                    for (lane_g = 0; lane_g < LANES; lane_g = lane_g + 1) begin
                        tap_idx_g = (group_g * LANES) + lane_g;
                        if (tap_idx_g < TOTAL_TAPS) begin
                            in_ch_g = tap_idx_g / K;
                            k_idx_g = tap_idx_g % K;
                            in_t_g = t_idx_g + k_idx_g - PAD;
                            if ((in_t_g >= 0) && (in_t_g < T_LEN)) begin
                                act_pack_ref[idx][lane_g*8 +: 8] =
                                    act_ref[(in_ch_g*T_LEN)+in_t_g];
                            end
                        end
                    end
                end
            end
        end
    endtask

    task pack_weights;
        begin
            for (out_ch_g = 0; out_ch_g < C_OUT; out_ch_g = out_ch_g + 1) begin
                for (group_g = 0; group_g < TAP_GROUPS; group_g = group_g + 1) begin
                    idx = (out_ch_g * TAP_GROUPS) + group_g;
                    w_pack_ref[idx] = 32'd0;
                    for (lane_g = 0; lane_g < LANES; lane_g = lane_g + 1) begin
                        tap_idx_g = (group_g * LANES) + lane_g;
                        if (tap_idx_g < TOTAL_TAPS) begin
                            in_ch_g = tap_idx_g / K;
                            k_idx_g = tap_idx_g % K;
                            w_pack_ref[idx][lane_g*8 +: 8] =
                                w_ref[((out_ch_g*C_IN+in_ch_g)*K)+k_idx_g];
                        end
                    end
                end
            end
        end
    endtask

endmodule
