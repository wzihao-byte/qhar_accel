`timescale 1ns/1ps

module tb_requantize;

    reg signed [31:0] acc_in;
    reg signed [31:0] multiplier;
    reg [7:0] shift;
    wire signed [7:0] y_out;
    wire signed [7:0] y_out_round;
    integer errors;

    requantize dut (
        .acc_in(acc_in),
        .multiplier(multiplier),
        .shift(shift),
        .y_out(y_out)
    );

    requantize #(
        .ROUND(1)
    ) dut_round (
        .acc_in(acc_in),
        .multiplier(multiplier),
        .shift(shift),
        .y_out(y_out_round)
    );

    initial begin
        errors = 0;

        check_case(32'sd10, 32'sd3, 8'd0, 8'sd30);
        check_case(-32'sd10, 32'sd3, 8'd0, -8'sd30);
        check_case(32'sd0, 32'sd99, 8'd0, 8'sd0);
        check_case(32'sd100, 32'sd2, 8'd0, 8'sd127);
        check_case(-32'sd100, 32'sd2, 8'd0, 8'sh80);
        check_case(32'sd64, 32'sd3, 8'd2, 8'sd48);
        check_round_case(32'sd1, 32'sd1, 8'd1, 8'sd1);
        check_round_case(32'sd3, 32'sd1, 8'd1, 8'sd2);
        check_round_case(-32'sd3, 32'sd1, 8'd1, -8'sd1);

        if (errors == 0) begin
            $display("tb_requantize PASS");
        end else begin
            $display("tb_requantize FAIL errors=%0d", errors);
        end
        $finish;
    end

    task check_case;
        input signed [31:0] acc;
        input signed [31:0] mult;
        input [7:0] sh;
        input signed [7:0] expected;
        begin
            acc_in = acc;
            multiplier = mult;
            shift = sh;
            #1;
            if (y_out !== expected) begin
                $display("FAIL tb_requantize acc=%0d mult=%0d shift=%0d expected=%0d actual=%0d",
                         acc, mult, sh, expected, y_out);
                errors = errors + 1;
            end
        end
    endtask

    task check_round_case;
        input signed [31:0] acc;
        input signed [31:0] mult;
        input [7:0] sh;
        input signed [7:0] expected;
        begin
            acc_in = acc;
            multiplier = mult;
            shift = sh;
            #1;
            if (y_out_round !== expected) begin
                $display("FAIL tb_requantize round acc=%0d mult=%0d shift=%0d expected=%0d actual=%0d",
                         acc, mult, sh, expected, y_out_round);
                errors = errors + 1;
            end
        end
    endtask

endmodule
