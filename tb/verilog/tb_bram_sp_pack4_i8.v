`timescale 1ns/1ps

module tb_bram_sp_pack4_i8;

    reg clk;
    reg wr_en;
    reg [4:0] wr_addr;
    reg signed [7:0] wr_data;
    reg [2:0] rd_pack_addr;
    wire [31:0] rd_pack_data;

    integer idx;
    integer errors;

    bram_sp_pack4_i8 #(
        .SCALAR_DEPTH(18),
        .SCALAR_ADDR_W(5),
        .PACK_DEPTH(5),
        .PACK_ADDR_W(3),
        .STYLE("distributed")
    ) dut (
        .clk(clk),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data(wr_data),
        .rd_pack_addr(rd_pack_addr),
        .rd_pack_data(rd_pack_data)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        errors = 0;
        wr_en = 1'b0;
        wr_addr = 5'd0;
        wr_data = 8'sd0;
        rd_pack_addr = 3'd0;

        for (idx = 0; idx < 8; idx = idx + 1) begin
            @(negedge clk);
            wr_en = 1'b1;
            wr_addr = idx[4:0];
            wr_data = idx - 4;
        end
        @(negedge clk);
        wr_en = 1'b0;
        rd_pack_addr = 3'd0;
        @(posedge clk);
        #1;
        if (rd_pack_data !== {-8'sd1, -8'sd2, -8'sd3, -8'sd4}) begin
            $display("FAIL tb_bram_sp_pack4_i8 pack0 actual=%h", rd_pack_data);
            errors = errors + 1;
        end

        @(negedge clk);
        rd_pack_addr = 3'd1;
        @(posedge clk);
        #1;
        if (rd_pack_data !== {8'sd3, 8'sd2, 8'sd1, 8'sd0}) begin
            $display("FAIL tb_bram_sp_pack4_i8 pack1 actual=%h", rd_pack_data);
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("tb_bram_sp_pack4_i8 PASS");
        end else begin
            $display("tb_bram_sp_pack4_i8 FAIL errors=%0d", errors);
        end
        $finish;
    end

endmodule
