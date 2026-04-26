`timescale 1ns/1ps

module tb_qhar_top;

    localparam C_IN = 2;
    localparam T_IN = 16;
    localparam C_MID = 4;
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

    reg signed [31:0] expected_logits [0:NUM_CLASSES-1];
    reg [1023:0] input_file;
    reg [1023:0] conv_weight_file;
    reg [1023:0] conv_bias_file;
    reg [1023:0] fc_weight_file;
    reg [1023:0] fc_bias_file;
    reg [1023:0] golden_logits_file;

    qhar_top #(
        .C_IN(C_IN),
        .T_IN(T_IN),
        .C_MID(C_MID),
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
        fc_weight_file = "tb/vectors/tiny_fc_weight_int8.hex";
        fc_bias_file = "tb/vectors/tiny_fc_bias_int32.hex";
        golden_logits_file = "tb/vectors/tiny_logits_int32.hex";
        plusarg_ok = $value$plusargs("INPUT_FILE=%s", input_file);
        plusarg_ok = $value$plusargs("CONV_WEIGHT_FILE=%s", conv_weight_file);
        plusarg_ok = $value$plusargs("CONV_BIAS_FILE=%s", conv_bias_file);
        plusarg_ok = $value$plusargs("FC_WEIGHT_FILE=%s", fc_weight_file);
        plusarg_ok = $value$plusargs("FC_BIAS_FILE=%s", fc_bias_file);
        plusarg_ok = $value$plusargs("GOLDEN_LOGITS_FILE=%s", golden_logits_file);

        read_int8_file(input_file, C_IN*T_IN, 0);
        read_int8_file(conv_weight_file, C_MID*C_IN*K, 1);
        read_int32_file(conv_bias_file, C_MID, 2);
        read_int8_file(fc_weight_file, NUM_CLASSES*C_MID, 3);
        read_int32_file(fc_bias_file, NUM_CLASSES, 4);
        read_int32_file(golden_logits_file, NUM_CLASSES, 5);

        repeat (2) @(posedge clk);
        rst = 1'b0;
        @(posedge clk);
        start = 1'b1;

        wait(done == 1'b1);
        #1;

        for (idx = 0; idx < NUM_CLASSES; idx = idx + 1) begin
            if (dut.output_mem[idx] !== expected_logits[idx]) begin
                $display("FAIL tb_qhar_top index=%0d expected=%0d actual=%0d",
                         idx, expected_logits[idx], dut.output_mem[idx]);
                errors = errors + 1;
            end
        end

        if (errors == 0) begin
            $display("tb_qhar_top PASS");
        end else begin
            $display("tb_qhar_top FAIL errors=%0d", errors);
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
                $display("FAIL tb_qhar_top could not open %0s", filename);
                $finish;
            end
            for (read_count = 0; read_count < count; read_count = read_count + 1) begin
                code = $fscanf(fd, "%d\n", value);
                if (code != 1) begin
                    $display("FAIL tb_qhar_top could not read %0s index=%0d",
                             filename, read_count);
                    $finish;
                end
                if (target == 0) begin
                    dut.input_mem[read_count] = value[7:0];
                end else if (target == 1) begin
                    dut.conv_weight_mem[read_count] = value[7:0];
                end else if (target == 3) begin
                    dut.fc_weight_mem[read_count] = value[7:0];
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
                $display("FAIL tb_qhar_top could not open %0s", filename);
                $finish;
            end
            for (read_count = 0; read_count < count; read_count = read_count + 1) begin
                code = $fscanf(fd, "%d\n", value);
                if (code != 1) begin
                    $display("FAIL tb_qhar_top could not read %0s index=%0d",
                             filename, read_count);
                    $finish;
                end
                if (target == 2) begin
                    dut.conv_bias_mem[read_count] = value;
                end else if (target == 4) begin
                    dut.fc_bias_mem[read_count] = value;
                end else if (target == 5) begin
                    expected_logits[read_count] = value;
                end
            end
            $fclose(fd);
        end
    endtask

endmodule
