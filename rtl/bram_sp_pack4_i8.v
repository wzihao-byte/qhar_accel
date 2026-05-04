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
// per output channel. The scalar write side is staged by one cycle so constant
// group mapping does not sit directly on a BRAM address setup path.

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

    reg [PACK_ADDR_W-1:0] wr_pack_addr_calc;
    reg [1:0]             wr_lane_calc;
    reg                   wr_en_s1;
    reg [PACK_ADDR_W-1:0] wr_pack_addr_s1;
    reg [1:0]             wr_lane_s1;
    reg signed [`INT8_WIDTH-1:0] wr_data_s1;

    integer map_group;
    integer map_offset;

    always @(*) begin
        wr_pack_addr_calc = {PACK_ADDR_W{1'b0}};
        wr_lane_calc      = 2'd0;
        for (map_group = 0; map_group < GROUPS; map_group = map_group + 1) begin
            if ((wr_addr >= (map_group * GROUP_SIZE)) &&
                (wr_addr < ((map_group + 1) * GROUP_SIZE))) begin
                map_offset = wr_addr - (map_group * GROUP_SIZE);
                wr_pack_addr_calc = (map_group * PACKS_PER_GROUP) + (map_offset >> 2);
                wr_lane_calc      = map_offset[1:0];
            end
        end
    end

    always @(posedge clk) begin
        wr_en_s1        <= wr_en;
        wr_pack_addr_s1 <= wr_pack_addr_calc;
        wr_lane_s1      <= wr_lane_calc;
        wr_data_s1      <= wr_data;

        if (wr_en_s1) begin
            case (wr_lane_s1)
                2'd0: mem[wr_pack_addr_s1][7:0]   <= wr_data_s1;
                2'd1: mem[wr_pack_addr_s1][15:8]  <= wr_data_s1;
                2'd2: mem[wr_pack_addr_s1][23:16] <= wr_data_s1;
                2'd3: mem[wr_pack_addr_s1][31:24] <= wr_data_s1;
                default: ;
            endcase
        end
        rd_pack_data <= mem[rd_pack_addr];
    end

endmodule
