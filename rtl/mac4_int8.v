`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// mac4_int8
// ---------
// Four-lane packed INT8 MAC primitive. Each lane consumes one signed INT8
// activation and one signed INT8 weight from a 32-bit packed word. valid_mask
// allows padding lanes to contribute zero without changing the packed memory
// layout.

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

    wire signed [DATA_WIDTH-1:0] act0;
    wire signed [DATA_WIDTH-1:0] act1;
    wire signed [DATA_WIDTH-1:0] act2;
    wire signed [DATA_WIDTH-1:0] act3;
    wire signed [DATA_WIDTH-1:0] weight0;
    wire signed [DATA_WIDTH-1:0] weight1;
    wire signed [DATA_WIDTH-1:0] weight2;
    wire signed [DATA_WIDTH-1:0] weight3;

    assign act0    = act_pack[0*DATA_WIDTH +: DATA_WIDTH];
    assign act1    = act_pack[1*DATA_WIDTH +: DATA_WIDTH];
    assign act2    = act_pack[2*DATA_WIDTH +: DATA_WIDTH];
    assign act3    = act_pack[3*DATA_WIDTH +: DATA_WIDTH];
    assign weight0 = weight_pack[0*DATA_WIDTH +: DATA_WIDTH];
    assign weight1 = weight_pack[1*DATA_WIDTH +: DATA_WIDTH];
    assign weight2 = weight_pack[2*DATA_WIDTH +: DATA_WIDTH];
    assign weight3 = weight_pack[3*DATA_WIDTH +: DATA_WIDTH];

    (* use_dsp = "yes" *) wire signed [(2*DATA_WIDTH)-1:0] prod0_raw;
    (* use_dsp = "yes" *) wire signed [(2*DATA_WIDTH)-1:0] prod1_raw;
    (* use_dsp = "yes" *) wire signed [(2*DATA_WIDTH)-1:0] prod2_raw;
    (* use_dsp = "yes" *) wire signed [(2*DATA_WIDTH)-1:0] prod3_raw;

    wire signed [ACC_WIDTH-1:0] prod0_ext;
    wire signed [ACC_WIDTH-1:0] prod1_ext;
    wire signed [ACC_WIDTH-1:0] prod2_ext;
    wire signed [ACC_WIDTH-1:0] prod3_ext;

    assign prod0_raw = act0 * weight0;
    assign prod1_raw = act1 * weight1;
    assign prod2_raw = act2 * weight2;
    assign prod3_raw = act3 * weight3;

    assign prod0_ext = valid_mask[0] ? {{(ACC_WIDTH-(2*DATA_WIDTH)){prod0_raw[(2*DATA_WIDTH)-1]}}, prod0_raw}
                                     : {ACC_WIDTH{1'b0}};
    assign prod1_ext = valid_mask[1] ? {{(ACC_WIDTH-(2*DATA_WIDTH)){prod1_raw[(2*DATA_WIDTH)-1]}}, prod1_raw}
                                     : {ACC_WIDTH{1'b0}};
    assign prod2_ext = valid_mask[2] ? {{(ACC_WIDTH-(2*DATA_WIDTH)){prod2_raw[(2*DATA_WIDTH)-1]}}, prod2_raw}
                                     : {ACC_WIDTH{1'b0}};
    assign prod3_ext = valid_mask[3] ? {{(ACC_WIDTH-(2*DATA_WIDTH)){prod3_raw[(2*DATA_WIDTH)-1]}}, prod3_raw}
                                     : {ACC_WIDTH{1'b0}};

    assign mac_sum = prod0_ext + prod1_ext + prod2_ext + prod3_ext;
    assign acc_out = acc_in + mac_sum;

endmodule
