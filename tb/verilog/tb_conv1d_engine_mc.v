`timescale 1ns/1ps

module tb_conv1d_engine_mc;

    localparam C_IN = 2;
    localparam C_OUT = 2;
    localparam T_LEN = 4;
    localparam K = 3;
    localparam PAD = 1;
    localparam PAR_MAC = 2;

    reg clk;
    reg rst;
    reg start;
    wire busy;
    wire done;

    reg signed [7:0] act_mem [0:(C_IN*T_LEN)-1];
    reg signed [7:0] weight_mem [0:(C_OUT*C_IN*K)-1];
    reg signed [31:0] bias_mem [0:C_OUT-1];
    wire signed [31:0] out_acc_mem [0:(C_OUT*T_LEN)-1];
    reg signed [31:0] expected [0:(C_OUT*T_LEN)-1];

    integer errors;
    integer out_ch;
    integer t_idx;
    integer in_ch;
    integer k_idx;
    integer in_t;
    integer idx;
    integer timeout;
    integer acc;

    conv1d_engine_mc #(
        .C_IN(C_IN),
        .C_OUT(C_OUT),
        .T_LEN(T_LEN),
        .K(K),
        .PAD(PAD),
        .STRIDE(1),
        .PAR_OUT(1),
        .PAR_MAC(PAR_MAC),
        .DATA_WIDTH(8),
        .ACC_WIDTH(32)
    ) dut (
        .clk(clk),
        .rst(rst),
        .start(start),
        .busy(busy),
        .done(done),
        .act_mem(act_mem),
        .weight_mem(weight_mem),
        .bias_mem(bias_mem),
        .out_acc_mem(out_acc_mem)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        errors = 0;
        timeout = 0;
        rst = 1'b1;
        start = 1'b0;

        act_mem[0] = 8'sd1;
        act_mem[1] = -8'sd2;
        act_mem[2] = 8'sd3;
        act_mem[3] = 8'sd4;
        act_mem[4] = -8'sd1;
        act_mem[5] = 8'sd2;
        act_mem[6] = -8'sd3;
        act_mem[7] = 8'sd1;

        for (idx = 0; idx < C_OUT*C_IN*K; idx = idx + 1) begin
            weight_mem[idx] = idx - 4;
        end
        bias_mem[0] = 32'sd5;
        bias_mem[1] = -32'sd7;

        compute_expected;

        repeat (2) @(posedge clk);
        rst = 1'b0;
        @(posedge clk);
        start = 1'b1;
        @(posedge clk);
        start = 1'b0;

        wait(done == 1'b1);
        #1;

        for (idx = 0; idx < C_OUT*T_LEN; idx = idx + 1) begin
            if (out_acc_mem[idx] !== expected[idx]) begin
                $display("FAIL tb_conv1d_engine_mc idx=%0d expected=%0d actual=%0d",
                         idx, expected[idx], out_acc_mem[idx]);
                errors = errors + 1;
            end
        end

        if (errors == 0) begin
            $display("tb_conv1d_engine_mc PASS");
        end else begin
            $display("tb_conv1d_engine_mc FAIL errors=%0d", errors);
        end
        $finish;
    end

    task compute_expected;
        begin
            for (out_ch = 0; out_ch < C_OUT; out_ch = out_ch + 1) begin
                for (t_idx = 0; t_idx < T_LEN; t_idx = t_idx + 1) begin
                    acc = bias_mem[out_ch];
                    for (in_ch = 0; in_ch < C_IN; in_ch = in_ch + 1) begin
                        for (k_idx = 0; k_idx < K; k_idx = k_idx + 1) begin
                            in_t = t_idx + k_idx - PAD;
                            if ((in_t >= 0) && (in_t < T_LEN)) begin
                                acc = acc
                                    + act_mem[(in_ch*T_LEN)+in_t]
                                    * weight_mem[((out_ch*C_IN+in_ch)*K)+k_idx];
                            end
                        end
                    end
                    expected[(out_ch*T_LEN)+t_idx] = acc;
                end
            end
        end
    endtask

endmodule
