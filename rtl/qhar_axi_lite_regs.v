`timescale 1ns/1ps

// qhar_axi_lite_regs
// ------------------
// Minimal AXI4-Lite register block for the HWTcnCSI sequenced top.
// The core pulses output_valid for one cycle, so this wrapper latches
// status/logits/class until software starts the next inference or resets.

module qhar_axi_lite_regs #(
    parameter DATA_WIDTH = 8,
    parameter AXI_ADDR_WIDTH = 8
) (
    input  wire                         clk,
    input  wire                         rst,

    input  wire [AXI_ADDR_WIDTH-1:0]    s_axi_awaddr,
    input  wire                         s_axi_awvalid,
    output wire                         s_axi_awready,
    input  wire [31:0]                  s_axi_wdata,
    input  wire [3:0]                   s_axi_wstrb,
    input  wire                         s_axi_wvalid,
    output wire                         s_axi_wready,
    output reg  [1:0]                   s_axi_bresp,
    output reg                          s_axi_bvalid,
    input  wire                         s_axi_bready,

    input  wire [AXI_ADDR_WIDTH-1:0]    s_axi_araddr,
    input  wire                         s_axi_arvalid,
    output wire                         s_axi_arready,
    output reg  [31:0]                  s_axi_rdata,
    output reg  [1:0]                   s_axi_rresp,
    output reg                          s_axi_rvalid,
    input  wire                         s_axi_rready,

    input  wire                         core_done,
    input  wire                         core_output_valid,
    input  wire [2:0]                   core_class_out,
    input  wire signed [DATA_WIDTH-1:0] core_logit0_out,
    input  wire signed [DATA_WIDTH-1:0] core_logit1_out,
    input  wire signed [DATA_WIDTH-1:0] core_logit2_out,
    input  wire signed [DATA_WIDTH-1:0] core_logit3_out,
    input  wire signed [DATA_WIDTH-1:0] core_logit4_out,
    input  wire signed [DATA_WIDTH-1:0] core_logit5_out,
    input  wire signed [DATA_WIDTH-1:0] core_logit6_out,

    output reg                          start_pulse,
    output reg                          soft_reset,
    output wire                         irq
);

    localparam [7:0] ADDR_CTRL       = 8'h00;
    localparam [7:0] ADDR_STATUS     = 8'h04;
    localparam [7:0] ADDR_CLASS_OUT  = 8'h08;
    localparam [7:0] ADDR_LOGIT0     = 8'h10;
    localparam [7:0] ADDR_LOGIT1     = 8'h14;
    localparam [7:0] ADDR_LOGIT2     = 8'h18;
    localparam [7:0] ADDR_LOGIT3     = 8'h1c;
    localparam [7:0] ADDR_LOGIT4     = 8'h20;
    localparam [7:0] ADDR_LOGIT5     = 8'h24;
    localparam [7:0] ADDR_LOGIT6     = 8'h28;
    localparam [7:0] ADDR_IRQ_EN     = 8'h30;
    localparam [7:0] ADDR_IRQ_STATUS = 8'h34;

    reg [AXI_ADDR_WIDTH-1:0] awaddr_r;
    reg [AXI_ADDR_WIDTH-1:0] araddr_r;
    reg [31:0]               wdata_r;
    reg [3:0]                wstrb_r;
    reg                      aw_seen;
    reg                      w_seen;

    reg                      status_done;
    reg                      status_output_valid;
    reg [2:0]                class_out_r;
    reg signed [DATA_WIDTH-1:0] logit0_r;
    reg signed [DATA_WIDTH-1:0] logit1_r;
    reg signed [DATA_WIDTH-1:0] logit2_r;
    reg signed [DATA_WIDTH-1:0] logit3_r;
    reg signed [DATA_WIDTH-1:0] logit4_r;
    reg signed [DATA_WIDTH-1:0] logit5_r;
    reg signed [DATA_WIDTH-1:0] logit6_r;
    reg [0:0]                irq_en;
    reg [0:0]                irq_status;

    wire aw_fire = s_axi_awvalid && s_axi_awready;
    wire w_fire  = s_axi_wvalid  && s_axi_wready;
    wire ar_fire = s_axi_arvalid && s_axi_arready;
    wire write_ready = !s_axi_bvalid;
    wire do_write = (aw_seen || aw_fire) && (w_seen || w_fire) && write_ready;
    wire [AXI_ADDR_WIDTH-1:0] write_addr = aw_fire ? s_axi_awaddr : awaddr_r;
    wire [31:0] write_data = w_fire ? s_axi_wdata : wdata_r;
    wire [3:0] write_strb = w_fire ? s_axi_wstrb : wstrb_r;

    assign s_axi_awready = !aw_seen && write_ready;
    assign s_axi_wready  = !w_seen  && write_ready;
    assign s_axi_arready = !s_axi_rvalid;
    assign irq = irq_en[0] && irq_status[0];

    function [31:0] sext_logit;
        input signed [DATA_WIDTH-1:0] value;
        begin
            sext_logit = {{(32-DATA_WIDTH){value[DATA_WIDTH-1]}}, value};
        end
    endfunction

    function [31:0] read_mux;
        input [AXI_ADDR_WIDTH-1:0] addr;
        begin
            case (addr[7:0])
                ADDR_CTRL:       read_mux = {30'd0, soft_reset, 1'b0};
                ADDR_STATUS:     read_mux = {30'd0, status_output_valid, status_done};
                ADDR_CLASS_OUT:  read_mux = {29'd0, class_out_r};
                ADDR_LOGIT0:     read_mux = sext_logit(logit0_r);
                ADDR_LOGIT1:     read_mux = sext_logit(logit1_r);
                ADDR_LOGIT2:     read_mux = sext_logit(logit2_r);
                ADDR_LOGIT3:     read_mux = sext_logit(logit3_r);
                ADDR_LOGIT4:     read_mux = sext_logit(logit4_r);
                ADDR_LOGIT5:     read_mux = sext_logit(logit5_r);
                ADDR_LOGIT6:     read_mux = sext_logit(logit6_r);
                ADDR_IRQ_EN:     read_mux = {31'd0, irq_en[0]};
                ADDR_IRQ_STATUS: read_mux = {31'd0, irq_status[0]};
                default:         read_mux = 32'd0;
            endcase
        end
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            awaddr_r <= {AXI_ADDR_WIDTH{1'b0}};
            araddr_r <= {AXI_ADDR_WIDTH{1'b0}};
            wdata_r <= 32'd0;
            wstrb_r <= 4'd0;
            aw_seen <= 1'b0;
            w_seen <= 1'b0;
            s_axi_bresp <= 2'b00;
            s_axi_bvalid <= 1'b0;
            s_axi_rdata <= 32'd0;
            s_axi_rresp <= 2'b00;
            s_axi_rvalid <= 1'b0;
            start_pulse <= 1'b0;
            soft_reset <= 1'b0;
            status_done <= 1'b0;
            status_output_valid <= 1'b0;
            class_out_r <= 3'd0;
            logit0_r <= {DATA_WIDTH{1'b0}};
            logit1_r <= {DATA_WIDTH{1'b0}};
            logit2_r <= {DATA_WIDTH{1'b0}};
            logit3_r <= {DATA_WIDTH{1'b0}};
            logit4_r <= {DATA_WIDTH{1'b0}};
            logit5_r <= {DATA_WIDTH{1'b0}};
            logit6_r <= {DATA_WIDTH{1'b0}};
            irq_en <= 1'b0;
            irq_status <= 1'b0;
        end else begin
            start_pulse <= 1'b0;

            if (aw_fire) begin
                awaddr_r <= s_axi_awaddr;
                aw_seen <= 1'b1;
            end
            if (w_fire) begin
                wdata_r <= s_axi_wdata;
                wstrb_r <= s_axi_wstrb;
                w_seen <= 1'b1;
            end

            if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end

            if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid <= 1'b0;
            end
            if (ar_fire) begin
                araddr_r <= s_axi_araddr;
                s_axi_rdata <= read_mux(s_axi_araddr);
                s_axi_rresp <= 2'b00;
                s_axi_rvalid <= 1'b1;
            end

            if (core_done || core_output_valid) begin
                status_done <= core_done;
                status_output_valid <= core_output_valid;
            end
            if (core_output_valid) begin
                class_out_r <= core_class_out;
                logit0_r <= core_logit0_out;
                logit1_r <= core_logit1_out;
                logit2_r <= core_logit2_out;
                logit3_r <= core_logit3_out;
                logit4_r <= core_logit4_out;
                logit5_r <= core_logit5_out;
                logit6_r <= core_logit6_out;
                irq_status[0] <= 1'b1;
            end

            if (do_write) begin
                aw_seen <= 1'b0;
                w_seen <= 1'b0;
                s_axi_bresp <= 2'b00;
                s_axi_bvalid <= 1'b1;

                case (write_addr[7:0])
                    ADDR_CTRL: begin
                        if (write_strb[0]) begin
                            if (write_data[0]) begin
                                start_pulse <= 1'b1;
                                status_done <= 1'b0;
                                status_output_valid <= 1'b0;
                                irq_status[0] <= 1'b0;
                            end
                            soft_reset <= write_data[1];
                            if (write_data[1]) begin
                                status_done <= 1'b0;
                                status_output_valid <= 1'b0;
                                irq_status[0] <= 1'b0;
                            end
                        end
                    end
                    ADDR_IRQ_EN: begin
                        if (write_strb[0]) begin
                            irq_en[0] <= write_data[0];
                        end
                    end
                    ADDR_IRQ_STATUS: begin
                        if (write_strb[0] && write_data[0]) begin
                            irq_status[0] <= 1'b0;
                        end
                    end
                    default: begin
                    end
                endcase
            end
        end
    end

endmodule
