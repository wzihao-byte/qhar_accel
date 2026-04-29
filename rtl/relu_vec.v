`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// relu_vec
// --------
// Combinational elementwise signed INT8 ReLU.

module relu_vec #(
    parameter LANES      = 1,
    parameter DATA_WIDTH = `INT8_WIDTH
) (
    input  wire signed [(LANES*DATA_WIDTH)-1:0] in_vec,
    output reg  signed [(LANES*DATA_WIDTH)-1:0] out_vec
);

    integer lane;
    reg signed [DATA_WIDTH-1:0] lane_in;

    always @(*) begin
        for (lane = 0; lane < LANES; lane = lane + 1) begin
            lane_in = in_vec[(lane*DATA_WIDTH) +: DATA_WIDTH];
            out_vec[(lane*DATA_WIDTH) +: DATA_WIDTH] =
                (lane_in < 0) ? {DATA_WIDTH{1'b0}} : lane_in;
        end
    end

endmodule
