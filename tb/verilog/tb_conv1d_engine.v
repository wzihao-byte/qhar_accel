`timescale 1ns/1ps

module tb_conv1d_engine;

    localparam C_IN = 2;
    localparam T_IN = 16;
    localparam C_OUT = 4;
    localparam K = 3;
    localparam NUM_CLASSES = 3;

    reg clk;
    reg rst;
    reg start;
    wire done;

    integer errors;
    integer idx;
    integer read_count;
    integer plusarg_ok;

    reg signed [31:0] expected_conv [0:(C_OUT*T_IN)-1];
    reg [1023:0] input_file;
    reg [1023:0] conv_weight_file;
    reg [1023:0] conv_bias_file;
    reg [1023:0] golden_conv_file;

    qhar_top #(
        .C_IN(C_IN),
        .T_IN(T_IN),
        .C_MID(C_OUT),
        .K(K),
        .NUM_CLASSES(NUM_CLASSES),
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

        input_file = "tb/vectors/tiny_input_int8.hex";
        conv_weight_file = "tb/vectors/tiny_conv_weight_int8.hex";
        conv_bias_file = "tb/vectors/tiny_conv_bias_int32.hex";
        golden_conv_file = "tb/vectors/tiny_conv_output_int32.hex";
        plusarg_ok = $value$plusargs("INPUT_FILE=%s", input_file);
        plusarg_ok = $value$plusargs("CONV_WEIGHT_FILE=%s", conv_weight_file);
        plusarg_ok = $value$plusargs("CONV_BIAS_FILE=%s", conv_bias_file);
        plusarg_ok = $value$plusargs("GOLDEN_CONV_FILE=%s", golden_conv_file);

        read_int8_file(input_file, C_IN*T_IN, 0);
        read_int8_file(conv_weight_file, C_OUT*C_IN*K, 1);
        read_int32_file(conv_bias_file, C_OUT, 2);
        read_int32_file(golden_conv_file, C_OUT*T_IN, 3);

        // qhar_top also computes GAP/FC; keep classifier memories deterministic.
        for (idx = 0; idx < NUM_CLASSES*C_OUT; idx = idx + 1) begin
            dut.fc_weight_mem[idx] = 8'sd0;
        end
        for (idx = 0; idx < NUM_CLASSES; idx = idx + 1) begin
            dut.fc_bias_mem[idx] = 32'sd0;
        end

        repeat (2) @(posedge clk);
        rst = 1'b0;
        @(posedge clk);
        start = 1'b1;

        wait(done == 1'b1);
        #1;

        for (idx = 0; idx < C_OUT*T_IN; idx = idx + 1) begin
            if (dut.conv_out_mem[idx] !== expected_conv[idx]) begin
                $display("FAIL tb_conv1d_engine index=%0d expected=%0d actual=%0d",
                         idx, expected_conv[idx], dut.conv_out_mem[idx]);
                errors = errors + 1;
            end
        end

        if (errors == 0) begin
            $display("tb_conv1d_engine PASS");
        end else begin
            $display("tb_conv1d_engine FAIL errors=%0d", errors);
        end
        $finish;
    end

    task read_int8_file;
        input [1023:0] filename;
        input integer count;
        input integer target;
        integer fd;
        integer code;
        integer value;
        begin
            fd = $fopen(filename, "r");
            if (fd == 0) begin
                $display("FAIL tb_conv1d_engine could not open %0s", filename);
                $finish;
            end
            for (read_count = 0; read_count < count; read_count = read_count + 1) begin
                code = $fscanf(fd, "%d\n", value);
                if (code != 1) begin
                    $display("FAIL tb_conv1d_engine could not read %0s index=%0d",
                             filename, read_count);
                    $finish;
                end
                if (target == 0) begin
                    dut.input_mem[read_count] = value[7:0];
                end else if (target == 1) begin
                    dut.conv_weight_mem[read_count] = value[7:0];
                end
            end
            $fclose(fd);
        end
    endtask

    task read_int32_file;
        input [1023:0] filename;
        input integer count;
        input integer target;
        integer fd;
        integer code;
        integer value;
        begin
            fd = $fopen(filename, "r");
            if (fd == 0) begin
                $display("FAIL tb_conv1d_engine could not open %0s", filename);
                $finish;
            end
            for (read_count = 0; read_count < count; read_count = read_count + 1) begin
                code = $fscanf(fd, "%d\n", value);
                if (code != 1) begin
                    $display("FAIL tb_conv1d_engine could not read %0s index=%0d",
                             filename, read_count);
                    $finish;
                end
                if (target == 2) begin
                    dut.conv_bias_mem[read_count] = value;
                end else if (target == 3) begin
                    expected_conv[read_count] = value;
                end
            end
            $fclose(fd);
        end
    endtask

endmodule
