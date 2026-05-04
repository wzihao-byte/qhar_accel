`timescale 1ns/1ps

module tb_mac4_int8;

    reg clk;
    reg rst;
    reg in_valid;
    reg signed [31:0] acc_in;
    reg [31:0] act_pack;
    reg [31:0] weight_pack;
    reg [3:0] valid_mask;

    wire signed [31:0] mac_sum_comb;
    wire signed [31:0] acc_out_comb;
    wire               out_valid_comb;
    wire signed [31:0] mac_sum_pipe;
    wire signed [31:0] acc_out_pipe;
    wire               out_valid_pipe;

    integer errors;

    mac4_int8 dut_comb (
        .clk(clk),
        .rst(rst),
        .in_valid(in_valid),
        .acc_in(acc_in),
        .act_pack(act_pack),
        .weight_pack(weight_pack),
        .valid_mask(valid_mask),
        .mac_sum(mac_sum_comb),
        .acc_out(acc_out_comb),
        .out_valid(out_valid_comb)
    );

    mac4_int8 #(
        .PIPELINE(1)
    ) dut_pipe (
        .clk(clk),
        .rst(rst),
        .in_valid(in_valid),
        .acc_in(acc_in),
        .act_pack(act_pack),
        .weight_pack(weight_pack),
        .valid_mask(valid_mask),
        .mac_sum(mac_sum_pipe),
        .acc_out(acc_out_pipe),
        .out_valid(out_valid_pipe)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        errors = 0;
        rst = 1'b1;
        in_valid = 1'b0;
        acc_in = 32'sd0;
        act_pack = 32'd0;
        weight_pack = 32'd0;
        valid_mask = 4'd0;

        repeat (2) @(posedge clk);
        rst = 1'b0;

        check_case(
            "mixed_all_lanes",
            32'sd5,
            {8'sd4, -8'sd3, 8'sd2, 8'sd1},
            {-8'sd1, 8'sd2, -8'sd3, 8'sd4},
            4'b1111,
            -32'sd12,
            -32'sd7
        );

        check_case(
            "masked_padding_lanes",
            -32'sd10,
            {8'sd4, -8'sd3, 8'sd2, 8'sd1},
            {-8'sd1, 8'sd2, -8'sd3, 8'sd4},
            4'b0101,
            -32'sd2,
            -32'sd12
        );

        check_case(
            "extreme_signed_products",
            32'sh7fffffff,
            {-8'sd128, 8'sd127, -8'sd128, 8'sd127},
            {8'sd127, -8'sd128, -8'sd128, 8'sd127},
            4'b1111,
            32'sd1,
            32'sh80000000
        );

        check_case(
            "partial_extreme_padding",
            -32'sd20,
            {-8'sd128, 8'sd127, -8'sd128, 8'sd127},
            {8'sd127, -8'sd128, -8'sd128, 8'sd127},
            4'b0011,
            32'sd32513,
            32'sd32493
        );

        check_case(
            "all_lanes_padded",
            32'sd123,
            {-8'sd128, 8'sd127, -8'sd128, 8'sd127},
            {8'sd127, -8'sd128, -8'sd128, 8'sd127},
            4'b0000,
            32'sd0,
            32'sd123
        );

        if (errors == 0) begin
            $display("tb_mac4_int8 PASS");
        end else begin
            $display("tb_mac4_int8 FAIL errors=%0d", errors);
        end
        $finish;
    end

    task check_case;
        input [255:0] name;
        input signed [31:0] tc_acc_in;
        input [31:0] tc_act_pack;
        input [31:0] tc_weight_pack;
        input [3:0] tc_valid_mask;
        input signed [31:0] expected_sum;
        input signed [31:0] expected_acc;
        begin
            @(negedge clk);
            acc_in = tc_acc_in;
            act_pack = tc_act_pack;
            weight_pack = tc_weight_pack;
            valid_mask = tc_valid_mask;
            in_valid = 1'b1;
            #1;
            if (mac_sum_comb !== expected_sum || acc_out_comb !== expected_acc || out_valid_comb !== 1'b1) begin
                $display("FAIL tb_mac4_int8 comb %0s expected_sum=%0d actual_sum=%0d expected_acc=%0d actual_acc=%0d valid=%0b",
                         name, expected_sum, mac_sum_comb, expected_acc, acc_out_comb, out_valid_comb);
                errors = errors + 1;
            end

            @(posedge clk);
            #1;
            if (out_valid_pipe !== 1'b1 || mac_sum_pipe !== expected_sum || acc_out_pipe !== expected_acc) begin
                $display("FAIL tb_mac4_int8 pipe %0s expected_sum=%0d actual_sum=%0d expected_acc=%0d actual_acc=%0d valid=%0b",
                         name, expected_sum, mac_sum_pipe, expected_acc, acc_out_pipe, out_valid_pipe);
                errors = errors + 1;
            end

            @(negedge clk);
            in_valid = 1'b0;
            @(posedge clk);
            #1;
            if (out_valid_pipe !== 1'b0) begin
                $display("FAIL tb_mac4_int8 pipe %0s out_valid did not drain", name);
                errors = errors + 1;
            end
        end
    endtask

endmodule
