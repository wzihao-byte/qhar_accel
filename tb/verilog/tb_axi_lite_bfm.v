`timescale 1ns/1ps

module tb_axi_lite_bfm #(
    parameter AXI_ADDR_WIDTH = 8
) (
    input  wire                      clk,
    input  wire                      rst,

    output reg  [AXI_ADDR_WIDTH-1:0] m_axi_awaddr,
    output reg                       m_axi_awvalid,
    input  wire                      m_axi_awready,
    output reg  [31:0]               m_axi_wdata,
    output reg  [3:0]                m_axi_wstrb,
    output reg                       m_axi_wvalid,
    input  wire                      m_axi_wready,
    input  wire [1:0]                m_axi_bresp,
    input  wire                      m_axi_bvalid,
    output reg                       m_axi_bready,

    output reg  [AXI_ADDR_WIDTH-1:0] m_axi_araddr,
    output reg                       m_axi_arvalid,
    input  wire                      m_axi_arready,
    input  wire [31:0]               m_axi_rdata,
    input  wire [1:0]                m_axi_rresp,
    input  wire                      m_axi_rvalid,
    output reg                       m_axi_rready
);

    integer wait_cycles;

    initial begin
        m_axi_awaddr = {AXI_ADDR_WIDTH{1'b0}};
        m_axi_awvalid = 1'b0;
        m_axi_wdata = 32'd0;
        m_axi_wstrb = 4'h0;
        m_axi_wvalid = 1'b0;
        m_axi_bready = 1'b0;
        m_axi_araddr = {AXI_ADDR_WIDTH{1'b0}};
        m_axi_arvalid = 1'b0;
        m_axi_rready = 1'b0;
    end

    task write;
        input [AXI_ADDR_WIDTH-1:0] addr;
        input [31:0] data;
        reg aw_done;
        reg w_done;
        begin
            aw_done = 1'b0;
            w_done = 1'b0;
            wait_cycles = 0;

            @(posedge clk);
            m_axi_awaddr <= addr;
            m_axi_awvalid <= 1'b1;
            m_axi_wdata <= data;
            m_axi_wstrb <= 4'hf;
            m_axi_wvalid <= 1'b1;
            m_axi_bready <= 1'b1;

            while (!aw_done || !w_done) begin
                @(posedge clk);
                if (m_axi_awvalid && m_axi_awready) begin
                    m_axi_awvalid <= 1'b0;
                    aw_done = 1'b1;
                end
                if (m_axi_wvalid && m_axi_wready) begin
                    m_axi_wvalid <= 1'b0;
                    w_done = 1'b1;
                end
                wait_cycles = wait_cycles + 1;
                if (wait_cycles > 1000) begin
                    $display("FAIL tb_axi_lite_bfm write timeout addr=0x%0h", addr);
                    $finish;
                end
            end

            wait_cycles = 0;
            while (!m_axi_bvalid) begin
                @(posedge clk);
                wait_cycles = wait_cycles + 1;
                if (wait_cycles > 1000) begin
                    $display("FAIL tb_axi_lite_bfm bvalid timeout addr=0x%0h", addr);
                    $finish;
                end
            end
            if (m_axi_bresp !== 2'b00) begin
                $display("FAIL tb_axi_lite_bfm bresp=%0b addr=0x%0h", m_axi_bresp, addr);
                $finish;
            end
            @(posedge clk);
            m_axi_bready <= 1'b0;
        end
    endtask

    task read;
        input [AXI_ADDR_WIDTH-1:0] addr;
        output [31:0] data;
        begin
            wait_cycles = 0;

            @(posedge clk);
            m_axi_araddr <= addr;
            m_axi_arvalid <= 1'b1;
            m_axi_rready <= 1'b1;

            while (!(m_axi_arvalid && m_axi_arready)) begin
                @(posedge clk);
                wait_cycles = wait_cycles + 1;
                if (wait_cycles > 1000) begin
                    $display("FAIL tb_axi_lite_bfm arready timeout addr=0x%0h", addr);
                    $finish;
                end
            end
            @(posedge clk);
            m_axi_arvalid <= 1'b0;

            wait_cycles = 0;
            while (!m_axi_rvalid) begin
                @(posedge clk);
                wait_cycles = wait_cycles + 1;
                if (wait_cycles > 1000) begin
                    $display("FAIL tb_axi_lite_bfm rvalid timeout addr=0x%0h", addr);
                    $finish;
                end
            end
            data = m_axi_rdata;
            if (m_axi_rresp !== 2'b00) begin
                $display("FAIL tb_axi_lite_bfm rresp=%0b addr=0x%0h", m_axi_rresp, addr);
                $finish;
            end
            @(posedge clk);
            m_axi_rready <= 1'b0;
        end
    endtask

endmodule
