`timescale 1ns/1ps

module tb_residual_add_requant_int8;

    reg signed [7:0] left_in;
    reg signed [7:0] right_in;
    reg signed [31:0] left_multiplier;
    reg signed [31:0] right_multiplier;
    reg [7:0] left_shift;
    reg [7:0] right_shift;
    wire signed [7:0] y_out;
    wire signed [7:0] y_out_round;

    integer errors;

    residual_add_requant_int8 dut (
        .clk(1'b0),
        .left_in(left_in),
        .right_in(right_in),
        .left_multiplier(left_multiplier),
        .left_shift(left_shift),
        .right_multiplier(right_multiplier),
        .right_shift(right_shift),
        .y_out(y_out)
    );

    residual_add_requant_int8 #(
        .ROUND(1)
    ) dut_round (
        .clk(1'b0),
        .left_in(left_in),
        .right_in(right_in),
        .left_multiplier(left_multiplier),
        .left_shift(left_shift),
        .right_multiplier(right_multiplier),
        .right_shift(right_shift),
        .y_out(y_out_round)
    );

    task check;
        input signed [7:0] l;
        input signed [31:0] lm;
        input [7:0] ls;
        input signed [7:0] r;
        input signed [31:0] rm;
        input [7:0] rs;
        input signed [7:0] expected;
        begin
            left_in = l;
            left_multiplier = lm;
            left_shift = ls;
            right_in = r;
            right_multiplier = rm;
            right_shift = rs;
            #1;
            if (y_out !== expected) begin
                $display(
                    "FAIL tb_residual_add_requant_int8 left=%0d right=%0d expected=%0d actual=%0d",
                    l, r, expected, y_out
                );
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        errors = 0;

        check(8'sd10, 32'sd1, 8'd0, 8'sd20, 32'sd1, 8'd0, 8'sd30);
        check(-8'sd20, 32'sd1, 8'd0, 8'sd5, 32'sd1, 8'd0, -8'sd15);
        check(8'sd100, 32'sd1, 8'd0, 8'sd60, 32'sd1, 8'd0, 8'sd127);
        check(-8'sd100, 32'sd1, 8'd0, -8'sd60, 32'sd1, 8'd0, -8'sd128);
        check(8'sd64, 32'sd1, 8'd1, 8'sd8, 32'sd3, 8'd1, 8'sd44);
        check(-8'sd5, 32'sd3, 8'd1, 8'sd2, 32'sd1, 8'd0, -8'sd6);
        check_round(8'sd1, 32'sd1, 8'd1, 8'sd1, 32'sd1, 8'd1, 8'sd2);
        check_round(-8'sd3, 32'sd1, 8'd1, 8'sd0, 32'sd1, 8'd0, -8'sd1);

        if (errors == 0) begin
            $display("tb_residual_add_requant_int8 PASS");
        end else begin
            $display("tb_residual_add_requant_int8 FAIL errors=%0d", errors);
        end
        $finish;
    end

    task check_round;
        input signed [7:0] l;
        input signed [31:0] lm;
        input [7:0] ls;
        input signed [7:0] r;
        input signed [31:0] rm;
        input [7:0] rs;
        input signed [7:0] expected;
        begin
            left_in = l;
            left_multiplier = lm;
            left_shift = ls;
            right_in = r;
            right_multiplier = rm;
            right_shift = rs;
            #1;
            if (y_out_round !== expected) begin
                $display(
                    "FAIL tb_residual_add_requant_int8 round left=%0d right=%0d expected=%0d actual=%0d",
                    l, r, expected, y_out_round
                );
                errors = errors + 1;
            end
        end
    endtask

endmodule
