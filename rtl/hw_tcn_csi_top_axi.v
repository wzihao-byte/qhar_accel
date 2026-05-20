`timescale 1ns/1ps

// hw_tcn_csi_top_axi
// ------------------
// AXI4-Lite + AXI4-Stream shell around the timing-closed sequenced HWTcnCSI
// top. AXI-Lite covers control/status/results, one stream loads input samples,
// and one TID-routed stream loads static cfg targets.

module hw_tcn_csi_top_axi #(
    parameter C_IN        = 90,
    parameter T_LEN       = 250,
    parameter STEM_C      = 32,
    parameter BLOCK1_C    = 32,
    parameter BLOCK2_C    = 48,
    parameter BLOCK3_C    = 64,
    parameter NUM_CLASSES = 7,
    parameter DATA_WIDTH  = 8,
    parameter ACC_WIDTH   = 32,
    parameter CFG_ADDR_WIDTH = 16,
    parameter AXI_ADDR_WIDTH = 8
) (
    input  wire                          clk,
    input  wire                          rst,

    input  wire [AXI_ADDR_WIDTH-1:0]     s_axi_awaddr,
    input  wire                          s_axi_awvalid,
    output wire                          s_axi_awready,
    input  wire [31:0]                   s_axi_wdata,
    input  wire [3:0]                    s_axi_wstrb,
    input  wire                          s_axi_wvalid,
    output wire                          s_axi_wready,
    output wire [1:0]                    s_axi_bresp,
    output wire                          s_axi_bvalid,
    input  wire                          s_axi_bready,
    input  wire [AXI_ADDR_WIDTH-1:0]     s_axi_araddr,
    input  wire                          s_axi_arvalid,
    output wire                          s_axi_arready,
    output wire [31:0]                   s_axi_rdata,
    output wire [1:0]                    s_axi_rresp,
    output wire                          s_axi_rvalid,
    input  wire                          s_axi_rready,

    input  wire [31:0]                   s_axis_input_tdata,
    input  wire                          s_axis_input_tvalid,
    output wire                          s_axis_input_tready,
    input  wire                          s_axis_input_tlast,

    input  wire [31:0]                   s_axis_weight_tdata,
    input  wire [4:0]                    s_axis_weight_tid,
    input  wire                          s_axis_weight_tvalid,
    output wire                          s_axis_weight_tready,
    input  wire                          s_axis_weight_tlast,

    output wire                          irq
);

    wire start_pulse;
    wire soft_reset;
    wire core_rst = rst || soft_reset;

    wire input_cfg_we;
    wire [CFG_ADDR_WIDTH-1:0] input_cfg_addr;
    wire signed [ACC_WIDTH-1:0] input_cfg_wdata;

    wire weight_cfg_we;
    wire [4:0] weight_cfg_target;
    wire [CFG_ADDR_WIDTH-1:0] weight_cfg_addr;
    wire signed [ACC_WIDTH-1:0] weight_cfg_wdata;

    wire cfg_we = input_cfg_we || weight_cfg_we;
    wire [4:0] cfg_target = input_cfg_we ? 5'd0 : weight_cfg_target;
    wire [CFG_ADDR_WIDTH-1:0] cfg_addr = input_cfg_we ? input_cfg_addr : weight_cfg_addr;
    wire signed [ACC_WIDTH-1:0] cfg_wdata = input_cfg_we ? input_cfg_wdata : weight_cfg_wdata;

    wire core_done;
    wire core_output_valid;
    wire [2:0] core_class_out;
    wire signed [DATA_WIDTH-1:0] core_logit0_out;
    wire signed [DATA_WIDTH-1:0] core_logit1_out;
    wire signed [DATA_WIDTH-1:0] core_logit2_out;
    wire signed [DATA_WIDTH-1:0] core_logit3_out;
    wire signed [DATA_WIDTH-1:0] core_logit4_out;
    wire signed [DATA_WIDTH-1:0] core_logit5_out;
    wire signed [DATA_WIDTH-1:0] core_logit6_out;

    wire input_ready_en = 1'b1;
    wire weight_ready_en = !s_axis_input_tvalid;

    qhar_axi_lite_regs #(
        .DATA_WIDTH(DATA_WIDTH),
        .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH)
    ) u_regs (
        .clk(clk),
        .rst(rst),
        .s_axi_awaddr(s_axi_awaddr),
        .s_axi_awvalid(s_axi_awvalid),
        .s_axi_awready(s_axi_awready),
        .s_axi_wdata(s_axi_wdata),
        .s_axi_wstrb(s_axi_wstrb),
        .s_axi_wvalid(s_axi_wvalid),
        .s_axi_wready(s_axi_wready),
        .s_axi_bresp(s_axi_bresp),
        .s_axi_bvalid(s_axi_bvalid),
        .s_axi_bready(s_axi_bready),
        .s_axi_araddr(s_axi_araddr),
        .s_axi_arvalid(s_axi_arvalid),
        .s_axi_arready(s_axi_arready),
        .s_axi_rdata(s_axi_rdata),
        .s_axi_rresp(s_axi_rresp),
        .s_axi_rvalid(s_axi_rvalid),
        .s_axi_rready(s_axi_rready),
        .core_done(core_done),
        .core_output_valid(core_output_valid),
        .core_class_out(core_class_out),
        .core_logit0_out(core_logit0_out),
        .core_logit1_out(core_logit1_out),
        .core_logit2_out(core_logit2_out),
        .core_logit3_out(core_logit3_out),
        .core_logit4_out(core_logit4_out),
        .core_logit5_out(core_logit5_out),
        .core_logit6_out(core_logit6_out),
        .start_pulse(start_pulse),
        .soft_reset(soft_reset),
        .irq(irq)
    );

    qhar_axi_stream_in #(
        .CFG_ADDR_WIDTH(CFG_ADDR_WIDTH)
    ) u_input_stream (
        .clk(clk),
        .rst(core_rst),
        .ready_en(input_ready_en),
        .s_axis_tdata(s_axis_input_tdata),
        .s_axis_tvalid(s_axis_input_tvalid),
        .s_axis_tready(s_axis_input_tready),
        .s_axis_tlast(s_axis_input_tlast),
        .cfg_we(input_cfg_we),
        .cfg_addr(input_cfg_addr),
        .cfg_wdata(input_cfg_wdata)
    );

    qhar_axi_stream_weight #(
        .CFG_ADDR_WIDTH(CFG_ADDR_WIDTH)
    ) u_weight_stream (
        .clk(clk),
        .rst(core_rst),
        .ready_en(weight_ready_en),
        .s_axis_tdata(s_axis_weight_tdata),
        .s_axis_tid(s_axis_weight_tid),
        .s_axis_tvalid(s_axis_weight_tvalid),
        .s_axis_tready(s_axis_weight_tready),
        .s_axis_tlast(s_axis_weight_tlast),
        .cfg_we(weight_cfg_we),
        .cfg_target(weight_cfg_target),
        .cfg_addr(weight_cfg_addr),
        .cfg_wdata(weight_cfg_wdata)
    );

    hw_tcn_csi_top_mc_seq #(
        .C_IN(C_IN),
        .T_LEN(T_LEN),
        .STEM_C(STEM_C),
        .BLOCK1_C(BLOCK1_C),
        .BLOCK2_C(BLOCK2_C),
        .BLOCK3_C(BLOCK3_C),
        .NUM_CLASSES(NUM_CLASSES),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH),
        .CFG_ADDR_WIDTH(CFG_ADDR_WIDTH)
    ) u_core (
        .clk(clk),
        .rst(core_rst),
        .start(start_pulse),
        .cfg_we(cfg_we),
        .cfg_target(cfg_target),
        .cfg_addr(cfg_addr),
        .cfg_wdata(cfg_wdata),
        .done(core_done),
        .output_valid(core_output_valid),
        .class_out(core_class_out),
        .logit0_out(core_logit0_out),
        .logit1_out(core_logit1_out),
        .logit2_out(core_logit2_out),
        .logit3_out(core_logit3_out),
        .logit4_out(core_logit4_out),
        .logit5_out(core_logit5_out),
        .logit6_out(core_logit6_out)
    );

endmodule
