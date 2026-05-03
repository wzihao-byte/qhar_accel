`timescale 1ns/1ps

module tb_mac4_int8;

    reg signed [31:0] acc_in;
    reg [31:0] act_pack;
    reg [31:0] weight_pack;
    reg [3:0] valid_mask;
    wire signed [31:0] mac_sum;
    wire signed [31:0] acc_out;

    integer errors;

    mac4_int8 dut (
        .acc_in(acc_in),
        .act_pack(act_pack),
        .weight_pack(weight_pack),
        .valid_mask(valid_mask),
        .mac_sum(mac_sum),
        .acc_out(acc_out)
    );

    initial begin
        errors = 0;

        acc_in = 32'sd5;
        act_pack = {8'sd4, -8'sd3, 8'sd2, 8'sd1};
        weight_pack = {-8'sd1, 8'sd2, -8'sd3, 8'sd4};
        valid_mask = 4'b1111;
        #1;
        if (mac_sum !== -32'sd12 || acc_out !== -32'sd7) begin
            $display("FAIL tb_mac4_int8 all lanes expected_sum=-12 actual_sum=%0d actual_acc=%0d",
                     mac_sum, acc_out);
            errors = errors + 1;
        end

        acc_in = -32'sd10;
        valid_mask = 4'b0101;
        #1;
        if (mac_sum !== -32'sd2 || acc_out !== -32'sd12) begin
            $display("FAIL tb_mac4_int8 masked expected_sum=-2 actual_sum=%0d actual_acc=%0d",
                     mac_sum, acc_out);
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("tb_mac4_int8 PASS");
        end else begin
            $display("tb_mac4_int8 FAIL errors=%0d", errors);
        end
        $finish;
    end

endmodule
