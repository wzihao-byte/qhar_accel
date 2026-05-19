`timescale 1ns/1ps

module tb_qhar_axis_tid_injector;
    reg clk = 1'b0;
    reg rst = 1'b0;
    reg [4:0] tid_value = 5'd0;
    reg [31:0] s_axis_tdata = 32'd0;
    reg s_axis_tvalid = 1'b0;
    wire s_axis_tready;
    reg s_axis_tlast = 1'b0;
    wire [31:0] m_axis_tdata;
    wire [4:0] m_axis_tid;
    wire m_axis_tvalid;
    reg m_axis_tready = 1'b0;
    wire m_axis_tlast;

    always #5 clk = ~clk;

    qhar_axis_tid_injector dut (
        .clk(clk),
        .rst(rst),
        .tid_value(tid_value),
        .s_axis_tdata(s_axis_tdata),
        .s_axis_tvalid(s_axis_tvalid),
        .s_axis_tready(s_axis_tready),
        .s_axis_tlast(s_axis_tlast),
        .m_axis_tdata(m_axis_tdata),
        .m_axis_tid(m_axis_tid),
        .m_axis_tvalid(m_axis_tvalid),
        .m_axis_tready(m_axis_tready),
        .m_axis_tlast(m_axis_tlast)
    );

    initial begin
        tid_value = 5'd9;
        s_axis_tdata = 32'h1234_abcd;
        s_axis_tvalid = 1'b1;
        s_axis_tlast = 1'b1;
        m_axis_tready = 1'b0;
        #1;
        if (s_axis_tready !== 1'b0) begin
            $display("FAIL ready should follow downstream backpressure");
            $finish;
        end

        m_axis_tready = 1'b1;
        #1;
        if (s_axis_tready !== 1'b1 ||
            m_axis_tvalid !== 1'b1 ||
            m_axis_tdata !== 32'h1234_abcd ||
            m_axis_tid !== 5'd9 ||
            m_axis_tlast !== 1'b1) begin
            $display("FAIL pass-through mismatch");
            $finish;
        end

        tid_value = 5'd17;
        s_axis_tdata = 32'hfeed_cafe;
        s_axis_tlast = 1'b0;
        #1;
        if (m_axis_tdata !== 32'hfeed_cafe ||
            m_axis_tid !== 5'd17 ||
            m_axis_tlast !== 1'b0) begin
            $display("FAIL dynamic tid mismatch");
            $finish;
        end

        $display("PASS tb_qhar_axis_tid_injector");
        $finish;
    end
endmodule
