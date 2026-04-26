`timescale 1ns/1ps

module tb_depthwise_conv1d;

    localparam C = 2;
    localparam T = 8;
    localparam K = 3;
    localparam DILATION = 2;

    reg clk;
    reg rst;
    reg start;
    wire done;

    integer errors;
    integer idx;

    reg signed [31:0] expected [0:(C*T)-1];

    depthwise_conv1d #(
        .C(C),
        .T(T),
        .K(K),
        .DILATION(DILATION),
        .DATA_WIDTH(8),
        .ACC_WIDTH(32)
    ) dut (
        .clk(clk),
        .rst(rst),
        .start(start),
        .done(done)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        errors = 0;
        rst = 1'b1;
        start = 1'b0;

        dut.input_mem[0]  = 8'sd1;
        dut.input_mem[1]  = 8'sd2;
        dut.input_mem[2]  = 8'sd3;
        dut.input_mem[3]  = 8'sd4;
        dut.input_mem[4]  = 8'sd5;
        dut.input_mem[5]  = 8'sd6;
        dut.input_mem[6]  = 8'sd7;
        dut.input_mem[7]  = 8'sd8;
        dut.input_mem[8]  = -8'sd1;
        dut.input_mem[9]  = 8'sd0;
        dut.input_mem[10] = 8'sd2;
        dut.input_mem[11] = -8'sd2;
        dut.input_mem[12] = 8'sd3;
        dut.input_mem[13] = -8'sd3;
        dut.input_mem[14] = 8'sd4;
        dut.input_mem[15] = -8'sd4;

        dut.weight_mem[0] = 8'sd1;
        dut.weight_mem[1] = 8'sd2;
        dut.weight_mem[2] = -8'sd1;
        dut.weight_mem[3] = -8'sd2;
        dut.weight_mem[4] = 8'sd1;
        dut.weight_mem[5] = 8'sd3;

        dut.bias_mem[0] = 32'sd1;
        dut.bias_mem[1] = -32'sd1;

        expected[0]  = 32'sd0;
        expected[1]  = 32'sd1;
        expected[2]  = 32'sd3;
        expected[3]  = 32'sd5;
        expected[4]  = 32'sd7;
        expected[5]  = 32'sd9;
        expected[6]  = 32'sd20;
        expected[7]  = 32'sd23;
        expected[8]  = 32'sd4;
        expected[9]  = -32'sd7;
        expected[10] = 32'sd12;
        expected[11] = -32'sd12;
        expected[12] = 32'sd10;
        expected[13] = -32'sd12;
        expected[14] = -32'sd3;
        expected[15] = 32'sd1;

        repeat (2) @(posedge clk);
        rst = 1'b0;
        @(posedge clk);
        start = 1'b1;

        wait(done == 1'b1);
        #1;

        for (idx = 0; idx < C*T; idx = idx + 1) begin
            if (dut.output_mem[idx] !== expected[idx]) begin
                $display("FAIL tb_depthwise_conv1d index=%0d expected=%0d actual=%0d",
                         idx, expected[idx], dut.output_mem[idx]);
                errors = errors + 1;
            end
        end

        @(posedge clk);
        start = 1'b0;
        @(posedge clk);

        if (errors == 0) begin
            $display("tb_depthwise_conv1d PASS");
        end else begin
            $display("tb_depthwise_conv1d FAIL errors=%0d", errors);
        end
        $finish;
    end

endmodule
