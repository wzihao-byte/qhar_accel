`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// bram_sp_pack4_i8
// ----------------
// Packed 4xINT8 synchronous-read memory. The write side keeps the existing
// scalar cfg-loading style: one INT8 value per scalar address. The compute
// side reads four consecutive scalar values as one 32-bit packed word.
//
// GROUP_SIZE allows per-group padding in the packed view. With GROUP_SIZE set
// to the number of Conv taps per output channel, scalar cfg addresses keep the
// original dense layout while packed reads get one padded 4-lane group space
// per output channel.

module bram_sp_pack4_i8 #(
    parameter SCALAR_DEPTH  = 256,
    parameter SCALAR_ADDR_W = (SCALAR_DEPTH <= 1) ? 1 : $clog2(SCALAR_DEPTH),
    parameter GROUP_SIZE    = SCALAR_DEPTH,
    parameter GROUPS        = (SCALAR_DEPTH + GROUP_SIZE - 1) / GROUP_SIZE,
    parameter PACKS_PER_GROUP = (GROUP_SIZE + 3) / 4,
    parameter PACK_DEPTH    = GROUPS * PACKS_PER_GROUP,
    parameter PACK_ADDR_W   = (PACK_DEPTH <= 1) ? 1 : $clog2(PACK_DEPTH),
    parameter STYLE         = "block"
) (
    input  wire                         clk,
    input  wire                         wr_en,
    input  wire [SCALAR_ADDR_W-1:0]     wr_addr,
    input  wire signed [`INT8_WIDTH-1:0] wr_data,
    input  wire [PACK_ADDR_W-1:0]       rd_pack_addr,
    output reg  [4*`INT8_WIDTH-1:0]     rd_pack_data
);

    (* ram_style = STYLE *) reg [4*`INT8_WIDTH-1:0] mem [0:PACK_DEPTH-1];

    wire [PACK_ADDR_W-1:0] wr_pack_addr;
    wire [1:0]             wr_lane;
    wire [31:0]            wr_group;
    wire [31:0]            wr_group_offset;

    assign wr_group        = wr_addr / GROUP_SIZE;
    assign wr_group_offset = wr_addr - (wr_group * GROUP_SIZE);
    assign wr_pack_addr    = (wr_group * PACKS_PER_GROUP) + (wr_group_offset / 4);
    assign wr_lane         = wr_group_offset[1:0];

    always @(posedge clk) begin
        if (wr_en) begin
            case (wr_lane)
                2'd0: mem[wr_pack_addr][7:0]   <= wr_data;
                2'd1: mem[wr_pack_addr][15:8]  <= wr_data;
                2'd2: mem[wr_pack_addr][23:16] <= wr_data;
                2'd3: mem[wr_pack_addr][31:24] <= wr_data;
                default: ;
            endcase
        end
        rd_pack_data <= mem[rd_pack_addr];
    end

endmodule
