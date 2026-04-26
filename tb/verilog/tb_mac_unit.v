`timescale 1ns/1ps

module tb_mac_unit;

    reg  signed [7:0]  a;
    reg  signed [7:0]  b;
    reg  signed [31:0] acc_in;
    wire signed [31:0] acc_out;

    integer errors;

    mac_unit dut (
        .a(a),
        .b(b),
        .acc_in(acc_in),
        .acc_out(acc_out)
    );

    task check;
        input signed [7:0] ta;
        input signed [7:0] tb;
        input signed [31:0] tacc;
        input signed [31:0] expected;
        begin
            a = ta;
            b = tb;
            acc_in = tacc;
            #1;
            if (acc_out !== expected) begin
                $display("FAIL: a=%0d b=%0d acc_in=%0d got=%0d expected=%0d",
                         a, b, acc_in, acc_out, expected);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        errors = 0;

        check(8'sd3,   8'sd4,    32'sd0,   32'sd12);
        check(8'sd5,  -8'sd7,    32'sd0,  -32'sd35);
        check(-8'sd6, -8'sd8,    32'sd0,   32'sd48);
        check(8'sd9,   8'sd10,   32'sd11,  32'sd101);
        check(-8'sd9,  8'sd10,  -32'sd11, -32'sd101);

        if (errors == 0) begin
            $display("tb_mac_unit PASS");
        end else begin
            $display("tb_mac_unit FAIL errors=%0d", errors);
        end
        $finish;
    end

endmodule
