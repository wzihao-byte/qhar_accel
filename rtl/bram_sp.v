`timescale 1ns/1ps

// bram_sp - Single-port synchronous-read storage (BRAM-friendly).
//
// Coding pattern matches what Vivado infers as Block RAM (or Distributed RAM
// when STYLE = "distributed"). Behavior:
//   - At posedge clk: if wr_en, mem[wr_addr] <= wr_data
//   - At posedge clk: rd_data <= mem[rd_addr]   (1-cycle latency)
//
// Read-during-write to the same address returns the OLD value (read-first
// behavior). The integration FSMs in this project never read and write the
// same memory in the same cycle, so the choice does not affect correctness.

module bram_sp #(
    parameter DATA_WIDTH = 8,
    parameter DEPTH      = 256,
    parameter ADDR_WIDTH = 8,
    parameter STYLE      = "block"
) (
    input  wire                   clk,
    input  wire                   wr_en,
    input  wire [ADDR_WIDTH-1:0]  wr_addr,
    input  wire [DATA_WIDTH-1:0]  wr_data,
    input  wire [ADDR_WIDTH-1:0]  rd_addr,
    output reg  [DATA_WIDTH-1:0]  rd_data
);

    (* ram_style = STYLE *) reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    always @(posedge clk) begin
        if (wr_en) begin
            mem[wr_addr] <= wr_data;
        end
        rd_data <= mem[rd_addr];
    end

endmodule
