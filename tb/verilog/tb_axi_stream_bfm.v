`timescale 1ns/1ps

module tb_axi_stream_bfm (
    input  wire        clk,
    input  wire        rst,

    output reg  [31:0] m_axis_tdata,
    output reg  [4:0]  m_axis_tid,
    output reg         m_axis_tvalid,
    input  wire        m_axis_tready,
    output reg         m_axis_tlast
);

    integer wait_cycles;

    initial begin
        m_axis_tdata = 32'd0;
        m_axis_tid = 5'd0;
        m_axis_tvalid = 1'b0;
        m_axis_tlast = 1'b0;
    end

    task send;
        input [31:0] data;
        input [4:0] tid;
        input last;
        reg sent;
        begin
            sent = 1'b0;
            wait_cycles = 0;
            @(posedge clk);
            m_axis_tdata <= data;
            m_axis_tid <= tid;
            m_axis_tlast <= last;
            m_axis_tvalid <= 1'b1;

            while (!sent) begin
                @(posedge clk);
                if (m_axis_tvalid && m_axis_tready) begin
                    m_axis_tvalid <= 1'b0;
                    m_axis_tlast <= 1'b0;
                    sent = 1'b1;
                end
                wait_cycles = wait_cycles + 1;
                if (wait_cycles > 1000) begin
                    $display("FAIL tb_axi_stream_bfm ready timeout tid=%0d", tid);
                    $finish;
                end
            end
        end
    endtask

endmodule
