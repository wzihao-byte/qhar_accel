`timescale 1ns/1ps

module tb_gap_engine_mc;

    localparam C_IN  = 3;
    localparam T_LEN = 4;

    localparam ACT_DEPTH = C_IN * T_LEN;
    localparam OUT_DEPTH = C_IN;
    localparam ACT_ADDR_W = (ACT_DEPTH <= 1) ? 1 : $clog2(ACT_DEPTH);
    localparam OUT_ADDR_W = (OUT_DEPTH <= 1) ? 1 : $clog2(OUT_DEPTH);

    reg  clk;
    reg  rst;
    reg  start;
    wire busy;
    wire done;

    wire [ACT_ADDR_W-1:0] act_rd_addr;
    wire signed [7:0]     act_rd_data;
    wire                  out_wr_en;
    wire [OUT_ADDR_W-1:0] out_wr_addr;
    wire signed [31:0]    out_wr_data;

    reg                  load_act_we;
    reg [ACT_ADDR_W-1:0] load_act_addr;
    reg signed [7:0]     load_act_data;

    reg [OUT_ADDR_W-1:0] scan_addr;
    wire signed [31:0]   scan_data;

    reg signed [7:0]  act_ref [0:ACT_DEPTH-1];
    reg signed [31:0] expected [0:OUT_DEPTH-1];

    integer errors;
    integer idx;
    integer timeout;

    bram_sp #(.DATA_WIDTH(8),  .DEPTH(ACT_DEPTH), .ADDR_WIDTH(ACT_ADDR_W)) act_bram (
        .clk(clk),
        .wr_en(load_act_we),
        .wr_addr(load_act_addr),
        .wr_data(load_act_data),
        .rd_addr(act_rd_addr),
        .rd_data(act_rd_data)
    );

    bram_sp #(.DATA_WIDTH(32), .DEPTH(OUT_DEPTH), .ADDR_WIDTH(OUT_ADDR_W)) out_bram (
        .clk(clk),
        .wr_en(out_wr_en),
        .wr_addr(out_wr_addr),
        .wr_data(out_wr_data),
        .rd_addr(scan_addr),
        .rd_data(scan_data)
    );

    gap_engine_mc #(
        .C_IN(C_IN),
        .T_LEN(T_LEN),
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
        load_act_we   = 1'b0;
        load_act_addr = {ACT_ADDR_W{1'b0}};
        load_act_data = 8'sd0;
        scan_addr     = {OUT_ADDR_W{1'b0}};

        act_ref[0]  =  8'sd1;
        act_ref[1]  =  8'sd3;
        act_ref[2]  =  8'sd5;
        act_ref[3]  =  8'sd7;
        act_ref[4]  = -8'sd1;
        act_ref[5]  = -8'sd2;
        act_ref[6]  =  8'sd3;
        act_ref[7]  =  8'sd4;
        act_ref[8]  = -8'sd5;
        act_ref[9]  = -8'sd6;
        act_ref[10] = -8'sd7;
        act_ref[11] = -8'sd8;

        expected[0] =  32'sd4;
        expected[1] =  32'sd1;
        expected[2] = -32'sd6;

        repeat (2) @(posedge clk);
        rst = 1'b0;
        @(posedge clk);

        for (idx = 0; idx < ACT_DEPTH; idx = idx + 1) begin
            @(negedge clk);
            load_act_we   = 1'b1;
            load_act_addr = idx[ACT_ADDR_W-1:0];
            load_act_data = act_ref[idx];
        end
        @(negedge clk);
        load_act_we = 1'b0;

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
            $display("FAIL tb_gap_engine_mc done not asserted within timeout");
            errors = errors + 1;
        end

        @(posedge clk);
        for (idx = 0; idx < OUT_DEPTH; idx = idx + 1) begin
            @(negedge clk);
            scan_addr = idx[OUT_ADDR_W-1:0];
            @(posedge clk);
            #1;
            if (scan_data !== expected[idx]) begin
                $display("FAIL tb_gap_engine_mc idx=%0d expected=%0d actual=%0d",
                         idx, expected[idx], scan_data);
                errors = errors + 1;
            end
        end

        if (errors == 0) begin
            $display("tb_gap_engine_mc PASS");
        end else begin
            $display("tb_gap_engine_mc FAIL errors=%0d", errors);
        end
        $finish;
    end

endmodule
