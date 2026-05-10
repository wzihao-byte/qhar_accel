`timescale 1ns/1ps

module tb_requantize_pipe;

    localparam NUM_CASES = 9;

    reg clk;
    reg rst;
    reg in_valid;
    wire in_ready;
    wire in_ready_trunc;
    wire in_ready_round;
    reg signed [31:0] acc_in;
    reg signed [31:0] multiplier;
    reg [7:0] shift;
    wire out_valid;
    wire out_valid_trunc;
    wire out_valid_round;
    reg out_ready;
    wire signed [7:0] y_out_trunc;
    wire signed [7:0] y_out_round;

    integer errors;
    integer out_count;
    integer timeout;

    reg signed [7:0] expected_trunc [0:NUM_CASES-1];
    reg signed [7:0] expected_round [0:NUM_CASES-1];

    assign in_ready = in_ready_trunc && in_ready_round;
    assign out_valid = out_valid_trunc && out_valid_round;

    requantize_pipe dut_trunc (
        .clk(clk),
        .rst(rst),
        .in_valid(in_valid),
        .in_ready(in_ready_trunc),
        .acc_in(acc_in),
        .multiplier(multiplier),
        .shift(shift),
        .out_valid(out_valid_trunc),
        .out_ready(out_ready),
        .y_out(y_out_trunc)
    );

    requantize_pipe #(
        .ROUND(1)
    ) dut_round (
        .clk(clk),
        .rst(rst),
        .in_valid(in_valid),
        .in_ready(in_ready_round),
        .acc_in(acc_in),
        .multiplier(multiplier),
        .shift(shift),
        .out_valid(out_valid_round),
        .out_ready(out_ready),
        .y_out(y_out_round)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    always @(posedge clk) begin
        if (!rst && out_valid && out_ready) begin
            if (y_out_trunc !== expected_trunc[out_count]) begin
                $display("FAIL tb_requantize_pipe trunc idx=%0d expected=%0d actual=%0d",
                         out_count, expected_trunc[out_count], y_out_trunc);
                errors = errors + 1;
            end
            if (y_out_round !== expected_round[out_count]) begin
                $display("FAIL tb_requantize_pipe round idx=%0d expected=%0d actual=%0d",
                         out_count, expected_round[out_count], y_out_round);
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

        expected_trunc[0] = 8'sd30;
        expected_trunc[1] = -8'sd30;
        expected_trunc[2] = 8'sd0;
        expected_trunc[3] = 8'sd127;
        expected_trunc[4] = -8'sd128;
        expected_trunc[5] = 8'sd48;
        expected_trunc[6] = 8'sd0;
        expected_trunc[7] = 8'sd1;
        expected_trunc[8] = -8'sd2;

        expected_round[0] = 8'sd30;
        expected_round[1] = -8'sd30;
        expected_round[2] = 8'sd0;
        expected_round[3] = 8'sd127;
        expected_round[4] = -8'sd128;
        expected_round[5] = 8'sd48;
        expected_round[6] = 8'sd1;
        expected_round[7] = 8'sd2;
        expected_round[8] = -8'sd1;

        repeat (3) @(posedge clk);
        rst = 1'b0;

        drive_case(32'sd10, 32'sd3, 8'd0);
        drive_case(-32'sd10, 32'sd3, 8'd0);
        drive_case(32'sd0, 32'sd99, 8'd0);
        drive_case(32'sd100, 32'sd2, 8'd0);
        drive_case(-32'sd100, 32'sd2, 8'd0);
        drive_case(32'sd64, 32'sd3, 8'd2);
        drive_case(32'sd1, 32'sd1, 8'd1);
        drive_case(32'sd3, 32'sd1, 8'd1);
        drive_case(-32'sd3, 32'sd1, 8'd1);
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
