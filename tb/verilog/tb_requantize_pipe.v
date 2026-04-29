`timescale 1ns/1ps

module tb_requantize_pipe;

    localparam NUM_CASES = 6;

    reg clk;
    reg rst;
    reg in_valid;
    wire in_ready;
    reg signed [31:0] acc_in;
    reg signed [31:0] multiplier;
    reg [7:0] shift;
    wire out_valid;
    reg out_ready;
    wire signed [7:0] y_out;

    integer errors;
    integer out_count;
    integer timeout;

    reg signed [7:0] expected [0:NUM_CASES-1];

    requantize_pipe dut (
        .clk(clk),
        .rst(rst),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .acc_in(acc_in),
        .multiplier(multiplier),
        .shift(shift),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .y_out(y_out)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    always @(posedge clk) begin
        if (!rst && out_valid && out_ready) begin
            if (y_out !== expected[out_count]) begin
                $display("FAIL tb_requantize_pipe idx=%0d expected=%0d actual=%0d",
                         out_count, expected[out_count], y_out);
                errors = errors + 1;
            end
            out_count = out_count + 1;
        end
    end

    initial begin
        errors = 0;
        out_count = 0;
        timeout = 0;
        rst = 1'b1;
        in_valid = 1'b0;
        acc_in = 32'sd0;
        multiplier = 32'sd0;
        shift = 8'd0;
        out_ready = 1'b1;

        expected[0] = 8'sd30;
        expected[1] = -8'sd30;
        expected[2] = 8'sd0;
        expected[3] = 8'sd127;
        expected[4] = -8'sd128;
        expected[5] = 8'sd48;

        repeat (3) @(posedge clk);
        rst = 1'b0;

        drive_case(32'sd10, 32'sd3, 8'd0);
        drive_case(-32'sd10, 32'sd3, 8'd0);
        drive_case(32'sd0, 32'sd99, 8'd0);
        drive_case(32'sd100, 32'sd2, 8'd0);
        drive_case(-32'sd100, 32'sd2, 8'd0);
        drive_case(32'sd64, 32'sd3, 8'd2);
        @(posedge clk);
        in_valid = 1'b0;

        while ((out_count < NUM_CASES) && (timeout < 50)) begin
            timeout = timeout + 1;
            @(posedge clk);
        end

        if (out_count != NUM_CASES) begin
            $display("FAIL tb_requantize_pipe timeout out_count=%0d", out_count);
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("tb_requantize_pipe PASS");
        end else begin
            $display("tb_requantize_pipe FAIL errors=%0d", errors);
        end
        $finish;
    end

    task drive_case;
        input signed [31:0] acc;
        input signed [31:0] mult;
        input [7:0] sh;
        begin
            @(posedge clk);
            while (!in_ready) begin
                @(posedge clk);
            end
            acc_in = acc;
            multiplier = mult;
            shift = sh;
            in_valid = 1'b1;
        end
    endtask

endmodule
