`timescale 1ns/1ps

// qhar_axi_stream_weight
// ----------------------
// AXI4-Stream bridge for static weights, biases, and requant parameters.
// TID maps directly to the existing cfg_target encoding. The stream is packet
// based: each target is sent as a contiguous TLAST-terminated packet, and TLAST
// resets the shared address counter for the next packet.

module qhar_axi_stream_weight #(
    parameter CFG_ADDR_WIDTH = 16
) (
    input  wire                         clk,
    input  wire                         rst,
    input  wire                         ready_en,

    input  wire [31:0]                  s_axis_tdata,
    input  wire [4:0]                   s_axis_tid,
    input  wire                         s_axis_tvalid,
    output wire                         s_axis_tready,
    input  wire                         s_axis_tlast,

    output reg                          cfg_we,
    output reg  [4:0]                   cfg_target,
    output reg  [CFG_ADDR_WIDTH-1:0]    cfg_addr,
    output reg  signed [31:0]           cfg_wdata
);

    reg [CFG_ADDR_WIDTH-1:0] addr_r;
    wire beat_fire = s_axis_tvalid && s_axis_tready;

    assign s_axis_tready = ready_en;

    always @(posedge clk) begin
        if (rst) begin
            addr_r <= {CFG_ADDR_WIDTH{1'b0}};
            cfg_we <= 1'b0;
            cfg_target <= 5'd0;
            cfg_addr <= {CFG_ADDR_WIDTH{1'b0}};
            cfg_wdata <= 32'sd0;
        end else begin
            cfg_we <= 1'b0;
            if (beat_fire) begin
                cfg_we <= 1'b1;
                cfg_target <= s_axis_tid;
                cfg_addr <= addr_r;
                cfg_wdata <= s_axis_tdata;
                if (s_axis_tlast) begin
                    addr_r <= {CFG_ADDR_WIDTH{1'b0}};
                end else begin
                    addr_r <= addr_r + {{(CFG_ADDR_WIDTH-1){1'b0}}, 1'b1};
                end
            end
        end
    end

endmodule
