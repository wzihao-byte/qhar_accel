`timescale 1ns/1ps

// act_buf_pingpong
// ----------------
// Two-bank activation buffer for sequential layer execution.
//
// phase selects the current read bank:
//   phase=0: read bank0, layer writes bank1
//   phase=1: read bank1, layer writes bank0
//
// seed writes always target bank0. This lets the host load the first input
// activation before inference starts, while later layers use the ping-pong
// write port. The two banks can be sized independently so a small intermediate
// activation does not consume the same BRAM footprint as the input tensor.

module act_buf_pingpong #(
    parameter DATA_WIDTH = 8,
    parameter DEPTH      = 256,
    parameter BANK0_DEPTH = DEPTH,
    parameter BANK1_DEPTH = DEPTH,
    parameter ADDR_WIDTH = 8,
    parameter STYLE      = "block"
) (
    input  wire                         clk,
    input  wire                         rst,
    input  wire                         phase,

    input  wire                         seed_wr_en,
    input  wire [ADDR_WIDTH-1:0]        seed_wr_addr,
    input  wire signed [DATA_WIDTH-1:0] seed_wr_data,

    input  wire                         wr_en,
    input  wire [ADDR_WIDTH-1:0]        wr_addr,
    input  wire signed [DATA_WIDTH-1:0] wr_data,

    input  wire [ADDR_WIDTH-1:0]        rd_addr,
    output wire signed [DATA_WIDTH-1:0] rd_data
);

    wire bank0_wr_en;
    wire bank1_wr_en;
    wire [ADDR_WIDTH-1:0] bank0_wr_addr;
    wire signed [DATA_WIDTH-1:0] bank0_wr_data;
    wire signed [DATA_WIDTH-1:0] bank0_rd_data;
    wire signed [DATA_WIDTH-1:0] bank1_rd_data;
    reg phase_q;

    assign bank0_wr_en = seed_wr_en || (wr_en && phase);
    assign bank1_wr_en = wr_en && !phase;
    assign bank0_wr_addr = seed_wr_en ? seed_wr_addr : wr_addr;
    assign bank0_wr_data = seed_wr_en ? seed_wr_data : wr_data;

    always @(posedge clk) begin
        if (rst) begin
            phase_q <= 1'b0;
        end else begin
            phase_q <= phase;
        end
    end

    bram_sp #(
        .DATA_WIDTH(DATA_WIDTH),
        .DEPTH(BANK0_DEPTH),
        .ADDR_WIDTH(ADDR_WIDTH),
        .STYLE(STYLE)
    ) u_bank0 (
        .clk(clk),
        .wr_en(bank0_wr_en),
        .wr_addr(bank0_wr_addr),
        .wr_data(bank0_wr_data),
        .rd_addr(rd_addr),
        .rd_data(bank0_rd_data)
    );

    bram_sp #(
        .DATA_WIDTH(DATA_WIDTH),
        .DEPTH(BANK1_DEPTH),
        .ADDR_WIDTH(ADDR_WIDTH),
        .STYLE(STYLE)
    ) u_bank1 (
        .clk(clk),
        .wr_en(bank1_wr_en),
        .wr_addr(wr_addr),
        .wr_data(wr_data),
        .rd_addr(rd_addr),
        .rd_data(bank1_rd_data)
    );

    assign rd_data = phase_q ? bank1_rd_data : bank0_rd_data;

endmodule
