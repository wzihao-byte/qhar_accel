`timescale 1ns/1ps

module tb_pointwise_conv1d;

    localparam C_IN = 3;
    localparam C_OUT = 2;
    localparam T = 5;

    reg clk;
    reg rst;
    reg start;
    wire done;

    integer errors;
    integer idx;

    reg signed [31:0] expected [0:(C_OUT*T)-1];

    pointwise_conv1d #(
        .C_IN(C_IN),
        .C_OUT(C_OUT),
        .T(T),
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
        dut.input_mem[5]  = -8'sd1;
        dut.input_mem[6]  = 8'sd0;
        dut.input_mem[7]  = 8'sd1;
        dut.input_mem[8]  = 8'sd2;
        dut.input_mem[9]  = 8'sd3;
        dut.input_mem[10] = 8'sd2;
        dut.input_mem[11] = -8'sd2;
        dut.input_mem[12] = 8'sd2;
        dut.input_mem[13] = -8'sd2;
        dut.input_mem[14] = 8'sd2;

        dut.weight_mem[0] = 8'sd1;
        dut.weight_mem[1] = 8'sd2;
        dut.weight_mem[2] = -8'sd1;
        dut.weight_mem[3] = -8'sd2;
        dut.weight_mem[4] = 8'sd1;
        dut.weight_mem[5] = 8'sd3;

        dut.bias_mem[0] = 32'sd3;
        dut.bias_mem[1] = -32'sd4;

        expected[0] = 32'sd0;
        expected[1] = 32'sd7;
        expected[2] = 32'sd6;
        expected[3] = 32'sd13;
        expected[4] = 32'sd12;
        expected[5] = -32'sd1;
        expected[6] = -32'sd14;
        expected[7] = -32'sd3;
        expected[8] = -32'sd16;
        expected[9] = -32'sd5;

        repeat (2) @(posedge clk);
        rst = 1'b0;
        @(posedge clk);
        start = 1'b1;

        wait(done == 1'b1);
        #1;

        for (idx = 0; idx < C_OUT*T; idx = idx + 1) begin
            if (dut.output_mem[idx] !== expected[idx]) begin
                $display("FAIL tb_pointwise_conv1d index=%0d expected=%0d actual=%0d",
                         idx, expected[idx], dut.output_mem[idx]);
                errors = errors + 1;
            end
        end

        @(posedge clk);
        start = 1'b0;
        @(posedge clk);

        if (errors == 0) begin
            $display("tb_pointwise_conv1d PASS");
        end else begin
            $display("tb_pointwise_conv1d FAIL errors=%0d", errors);
        end
        $finish;
    end

endmodule
