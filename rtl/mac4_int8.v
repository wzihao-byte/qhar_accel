`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// mac4_int8
// ---------
// Packed INT8 MAC primitive. Each lane consumes one signed INT8 activation and
// one signed INT8 weight from a packed word. valid_mask allows padding lanes to
// contribute zero without changing the packed memory layout. The historical
// default is four lanes; cost-down profiles can instantiate fewer lanes.

module mac4_int8 #(
    parameter DATA_WIDTH = `INT8_WIDTH,
    parameter ACC_WIDTH  = `INT32_WIDTH,
    parameter LANES      = 4
) (
    input  wire signed [ACC_WIDTH-1:0]       acc_in,
    input  wire [LANES*DATA_WIDTH-1:0]       act_pack,
    input  wire [LANES*DATA_WIDTH-1:0]       weight_pack,
    input  wire [LANES-1:0]                  valid_mask,
    output wire signed [ACC_WIDTH-1:0]       mac_sum,
    output wire signed [ACC_WIDTH-1:0]       acc_out
);

    wire signed [ACC_WIDTH-1:0] prod_ext [0:LANES-1];

    genvar lane;
    generate
        for (lane = 0; lane < LANES; lane = lane + 1) begin : g_lane
            wire signed [DATA_WIDTH-1:0] act_lane;
            wire signed [DATA_WIDTH-1:0] weight_lane;
            (* use_dsp = "yes" *) wire signed [(2*DATA_WIDTH)-1:0] prod_raw;

            assign act_lane    = act_pack[lane*DATA_WIDTH +: DATA_WIDTH];
            assign weight_lane = weight_pack[lane*DATA_WIDTH +: DATA_WIDTH];
            assign prod_raw    = act_lane * weight_lane;
            assign prod_ext[lane] = valid_mask[lane]
                ? {{(ACC_WIDTH-(2*DATA_WIDTH)){prod_raw[(2*DATA_WIDTH)-1]}}, prod_raw}
                : {ACC_WIDTH{1'b0}};
        end
    endgenerate

    reg signed [ACC_WIDTH-1:0] mac_sum_r;
    integer sum_lane;
    wire signed [ACC_WIDTH:0] acc_sum_ext;

    localparam signed [ACC_WIDTH-1:0] ACC_MAX = {1'b0, {(ACC_WIDTH-1){1'b1}}};
    localparam signed [ACC_WIDTH-1:0] ACC_MIN = {1'b1, {(ACC_WIDTH-1){1'b0}}};
    localparam signed [ACC_WIDTH:0] ACC_MAX_EXT = {1'b0, 1'b0, {(ACC_WIDTH-1){1'b1}}};
    localparam signed [ACC_WIDTH:0] ACC_MIN_EXT = {1'b1, 1'b1, {(ACC_WIDTH-1){1'b0}}};

    always @(*) begin
        mac_sum_r = {ACC_WIDTH{1'b0}};
        for (sum_lane = 0; sum_lane < LANES; sum_lane = sum_lane + 1) begin
            mac_sum_r = mac_sum_r + prod_ext[sum_lane];
        end
    end

    assign acc_sum_ext = {acc_in[ACC_WIDTH-1], acc_in} + {mac_sum_r[ACC_WIDTH-1], mac_sum_r};
    assign mac_sum = mac_sum_r;
    assign acc_out = (acc_sum_ext > ACC_MAX_EXT) ? ACC_MAX :
                     (acc_sum_ext < ACC_MIN_EXT) ? ACC_MIN :
                     acc_sum_ext[ACC_WIDTH-1:0];

endmodule
