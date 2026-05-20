`timescale 1ns/1ps

// qhar_axi_stream_in
// ------------------
// AXI4-Stream input bridge for sample activations. Each accepted beat writes
// one INT8 value into cfg target 0 at the current stream address. TLAST resets
// the stream address so the next sample starts at address 0.

module qhar_axi_stream_in #(
    parameter CFG_ADDR_WIDTH = 16
) (
    input  wire                         clk,
    input  wire                         rst,
    input  wire                         ready_en,

    input  wire [31:0]                  s_axis_tdata,
    input  wire                         s_axis_tvalid,
    output wire                         s_axis_tready,
    input  wire                         s_axis_tlast,

    output reg                          cfg_we,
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
            cfg_addr <= {CFG_ADDR_WIDTH{1'b0}};
            cfg_wdata <= 32'sd0;
        end else begin
            cfg_we <= 1'b0;
            if (beat_fire) begin
                cfg_we <= 1'b1;
                cfg_addr <= addr_r;
                cfg_wdata <= {{24{s_axis_tdata[7]}}, s_axis_tdata[7:0]};
                if (s_axis_tlast) begin
                    addr_r <= {CFG_ADDR_WIDTH{1'b0}};
                end else begin
                    addr_r <= addr_r + {{(CFG_ADDR_WIDTH-1){1'b0}}, 1'b1};
                end
            end
        end
    end

endmodule
