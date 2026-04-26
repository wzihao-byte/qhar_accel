`timescale 1ns/1ps

module tb_sat_int8;

    reg signed [31:0] x_in;
    wire signed [7:0] y_out;
    integer errors;

    sat_int8 dut (
        .x_in(x_in),
        .y_out(y_out)
    );

    initial begin
        errors = 0;

        check_case(32'sd0, 8'sd0);
        check_case(32'sd42, 8'sd42);
        check_case(-32'sd17, -8'sd17);
        check_case(32'sd127, 8'sd127);
        check_case(-32'sd128, 8'sh80);
        check_case(32'sd128, 8'sd127);
        check_case(-32'sd129, 8'sh80);

        if (errors == 0) begin
            $display("tb_sat_int8 PASS");
        end else begin
            $display("tb_sat_int8 FAIL errors=%0d", errors);
        end
        $finish;
    end

    task check_case;
        input signed [31:0] value;
        input signed [7:0] expected;
        begin
            x_in = value;
            #1;
            if (y_out !== expected) begin
                $display("FAIL tb_sat_int8 x=%0d expected=%0d actual=%0d",
                         value, expected, y_out);
                errors = errors + 1;
            end
        end
    endtask

endmodule
