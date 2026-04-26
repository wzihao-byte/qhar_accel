`timescale 1ns/1ps

module tb_fc_engine;

    localparam IN_FEATURES = 4;
    localparam OUT_FEATURES = 3;

    reg clk;
    reg rst;
    reg start;
    wire done;

    integer errors;

    fc_engine #(
        .IN_FEATURES(IN_FEATURES),
        .OUT_FEATURES(OUT_FEATURES),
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

        // Input vector: [1, -2, 3, 4]
        dut.input_mem[0] = 8'sd1;
        dut.input_mem[1] = -8'sd2;
        dut.input_mem[2] = 8'sd3;
        dut.input_mem[3] = 8'sd4;

        // Weight matrix [OUT_FEATURES, IN_FEATURES].
        // out0 = 1*1 + -2*2 + 3*3 + 4*4 + 5 = 27
        dut.weight_mem[0]  = 8'sd1;
        dut.weight_mem[1]  = 8'sd2;
        dut.weight_mem[2]  = 8'sd3;
        dut.weight_mem[3]  = 8'sd4;
        dut.bias_mem[0]    = 32'sd5;

        // out1 = 1*(-1) + -2*1 + 3*0 + 4*2 - 3 = 2
        dut.weight_mem[4]  = -8'sd1;
        dut.weight_mem[5]  = 8'sd1;
        dut.weight_mem[6]  = 8'sd0;
        dut.weight_mem[7]  = 8'sd2;
        dut.bias_mem[1]    = -32'sd3;

        // out2 = 1*2 + -2*(-3) + 3*1 + 4*(-1) + 7 = 14
        dut.weight_mem[8]  = 8'sd2;
        dut.weight_mem[9]  = -8'sd3;
        dut.weight_mem[10] = 8'sd1;
        dut.weight_mem[11] = -8'sd1;
        dut.bias_mem[2]    = 32'sd7;

        repeat (2) @(posedge clk);
        rst = 1'b0;
        @(posedge clk);
        start = 1'b1;

        wait(done == 1'b1);
        #1;

        check_output(0, 32'sd27);
        check_output(1, 32'sd2);
        check_output(2, 32'sd14);

        @(posedge clk);
        start = 1'b0;
        @(posedge clk);

        if (errors == 0) begin
            $display("tb_fc_engine PASS");
        end else begin
            $display("tb_fc_engine FAIL errors=%0d", errors);
        end
        $finish;
    end

    task check_output;
        input integer index;
        input signed [31:0] expected;
        begin
            if (dut.output_mem[index] !== expected) begin
                $display("FAIL: output[%0d] got=%0d expected=%0d",
                         index, dut.output_mem[index], expected);
                errors = errors + 1;
            end
        end
    endtask

endmodule
