`timescale 1ns/1ps

module tb_gap_engine_mc;

    localparam C_IN = 3;
    localparam T_LEN = 4;

    reg clk;
    reg rst;
    reg start;
    wire busy;
    wire done;

    reg signed [7:0] act_mem [0:(C_IN*T_LEN)-1];
    wire signed [31:0] gap_mem [0:C_IN-1];
    reg signed [31:0] expected [0:C_IN-1];

    integer errors;
    integer idx;
    integer timeout;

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
        .act_mem(act_mem),
        .gap_mem(gap_mem)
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

        act_mem[0]  = 8'sd1;
        act_mem[1]  = 8'sd3;
        act_mem[2]  = 8'sd5;
        act_mem[3]  = 8'sd7;
        act_mem[4]  = -8'sd1;
        act_mem[5]  = -8'sd2;
        act_mem[6]  = 8'sd3;
        act_mem[7]  = 8'sd4;
        act_mem[8]  = -8'sd5;
        act_mem[9]  = -8'sd6;
        act_mem[10] = -8'sd7;
        act_mem[11] = -8'sd8;

        expected[0] = 32'sd4;
        expected[1] = 32'sd1;
        expected[2] = -32'sd6;

        repeat (2) @(posedge clk);
        rst = 1'b0;
        @(posedge clk);
        start = 1'b1;
        @(posedge clk);
        start = 1'b0;

        wait(done == 1'b1);
        #1;

        for (idx = 0; idx < C_IN; idx = idx + 1) begin
            if (gap_mem[idx] !== expected[idx]) begin
                $display("FAIL tb_gap_engine_mc idx=%0d expected=%0d actual=%0d",
                         idx, expected[idx], gap_mem[idx]);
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
