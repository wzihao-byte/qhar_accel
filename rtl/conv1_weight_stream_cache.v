`timescale 1ns/1ps
`include "fixed_point_pkg.vh"

// conv1_weight_stream_cache
// -------------------------
// COST-profile Conv1 weight staging block. In COST, the default source is an
// abstract valid-ready scalar stream. A local cfg-backed source remains
// available as a compatibility parameter for small regressions.

module conv1_weight_stream_cache #(
    parameter C_OUT         = 16,
    parameter TOTAL_TAPS    = 450,
    parameter LANES         = 2,
    parameter DATA_WIDTH    = `INT8_WIDTH,
    parameter SCALAR_DEPTH  = C_OUT * TOTAL_TAPS,
    parameter CACHE_DEPTH   = (TOTAL_TAPS + LANES - 1) / LANES,
    parameter SCALAR_ADDR_W = (SCALAR_DEPTH <= 1) ? 1 : $clog2(SCALAR_DEPTH),
    parameter CH_ADDR_W     = (C_OUT        <= 1) ? 1 : $clog2(C_OUT),
    parameter CACHE_ADDR_W  = (CACHE_DEPTH  <= 1) ? 1 : $clog2(CACHE_DEPTH),
    parameter LOCAL_SOURCE  = 0,
    parameter STYLE         = "distributed"
) (
    input  wire                              clk,
    input  wire                              rst,

    input  wire                              cfg_we,
    input  wire [SCALAR_ADDR_W-1:0]          cfg_addr,
    input  wire signed [DATA_WIDTH-1:0]      cfg_wdata,

    input  wire                              load_start,
    input  wire [CH_ADDR_W-1:0]              load_out_ch,
    output reg                               load_busy,
    output reg                               load_done,

    input  wire [CACHE_ADDR_W-1:0]           rd_pack_addr,
    output reg  [LANES*DATA_WIDTH-1:0]       rd_pack_data,

    output wire                              src_req_valid,
    output wire [SCALAR_ADDR_W-1:0]          src_req_addr,
    input  wire                              src_req_ready,
    input  wire signed [DATA_WIDTH-1:0]      src_rsp_data,
    input  wire                              src_rsp_valid
);

    (* ram_style = STYLE *) reg [LANES*DATA_WIDTH-1:0] cache_mem [0:CACHE_DEPTH-1];

    generate
        if (LOCAL_SOURCE) begin : g_local_source
            (* ram_style = STYLE *) reg signed [DATA_WIDTH-1:0] weight_src [0:SCALAR_DEPTH-1];

            reg [CACHE_ADDR_W-1:0] load_group;
            reg [CH_ADDR_W-1:0]    load_ch_q;
            reg [LANES*DATA_WIDTH-1:0] cache_word;

            integer lane;
            integer tap_idx;
            integer src_idx;

            assign src_req_valid = 1'b0;
            assign src_req_addr  = {SCALAR_ADDR_W{1'b0}};

            always @(*) begin
                cache_word = {(LANES*DATA_WIDTH){1'b0}};
                for (lane = 0; lane < LANES; lane = lane + 1) begin
                    tap_idx = (load_group * LANES) + lane;
                    src_idx = (load_ch_q * TOTAL_TAPS) + tap_idx;
                    if (tap_idx < TOTAL_TAPS) begin
                        cache_word[lane*DATA_WIDTH +: DATA_WIDTH] = weight_src[src_idx];
                    end
                end
            end

            always @(posedge clk) begin
                if (rst) begin
                    load_busy   <= 1'b0;
                    load_done   <= 1'b0;
                    load_group  <= {CACHE_ADDR_W{1'b0}};
                    load_ch_q   <= {CH_ADDR_W{1'b0}};
                    rd_pack_data <= {(LANES*DATA_WIDTH){1'b0}};
                end else begin
                    load_done <= 1'b0;

                    if (cfg_we) begin
                        weight_src[cfg_addr] <= cfg_wdata;
                    end

                    if (load_start && !load_busy) begin
                        load_busy  <= 1'b1;
                        load_group <= {CACHE_ADDR_W{1'b0}};
                        load_ch_q  <= load_out_ch;
                    end else if (load_busy) begin
                        cache_mem[load_group] <= cache_word;
                        if (load_group == CACHE_DEPTH-1) begin
                            load_busy <= 1'b0;
                            load_done <= 1'b1;
                        end else begin
                            load_group <= load_group + 1'b1;
                        end
                    end

                    rd_pack_data <= cache_mem[rd_pack_addr];
                end
            end
        end else begin : g_stream_source
            localparam LOAD_IDLE = 2'd0;
            localparam LOAD_REQ  = 2'd1;
            localparam LOAD_WAIT = 2'd2;

            reg [1:0] load_state;
            reg [31:0] load_tap;
            reg [CACHE_ADDR_W-1:0] load_group;
            reg [31:0] load_lane;
            reg [CH_ADDR_W-1:0] load_ch_q;
            reg [LANES*DATA_WIDTH-1:0] cache_word;
            reg [LANES*DATA_WIDTH-1:0] cache_word_next;
            reg src_req_valid_r;
            reg [SCALAR_ADDR_W-1:0] src_req_addr_r;

            wire load_tap_last;
            wire load_lane_last;
            wire [31:0] src_addr_calc;

            assign load_tap_last  = (load_tap == TOTAL_TAPS-1);
            assign load_lane_last = (load_lane == LANES-1);
            assign src_addr_calc  = (load_ch_q * TOTAL_TAPS) + load_tap;
            assign src_req_valid  = src_req_valid_r;
            assign src_req_addr   = src_req_addr_r;

            integer next_lane;

            always @(*) begin
                cache_word_next = cache_word;
                for (next_lane = 0; next_lane < LANES; next_lane = next_lane + 1) begin
                    if (load_lane == next_lane) begin
                        cache_word_next[next_lane*DATA_WIDTH +: DATA_WIDTH] = src_rsp_data;
                    end
                end
            end

            always @(posedge clk) begin
                if (rst) begin
                    load_state      <= LOAD_IDLE;
                    load_busy       <= 1'b0;
                    load_done       <= 1'b0;
                    load_tap        <= 32'd0;
                    load_group      <= {CACHE_ADDR_W{1'b0}};
                    load_lane       <= 32'd0;
                    load_ch_q       <= {CH_ADDR_W{1'b0}};
                    cache_word      <= {(LANES*DATA_WIDTH){1'b0}};
                    src_req_valid_r <= 1'b0;
                    src_req_addr_r  <= {SCALAR_ADDR_W{1'b0}};
                    rd_pack_data    <= {(LANES*DATA_WIDTH){1'b0}};
                end else begin
                    load_done <= 1'b0;
                    rd_pack_data <= cache_mem[rd_pack_addr];

                    case (load_state)
                        LOAD_IDLE: begin
                            load_busy <= 1'b0;
                            src_req_valid_r <= 1'b0;
                            if (load_start) begin
                                load_busy  <= 1'b1;
                                load_tap   <= 32'd0;
                                load_group <= {CACHE_ADDR_W{1'b0}};
                                load_lane  <= 32'd0;
                                load_ch_q  <= load_out_ch;
                                cache_word <= {(LANES*DATA_WIDTH){1'b0}};
                                load_state <= LOAD_REQ;
                            end
                        end

                        LOAD_REQ: begin
                            src_req_valid_r <= 1'b1;
                            src_req_addr_r  <= src_addr_calc[SCALAR_ADDR_W-1:0];
                            if (src_req_valid_r && src_req_ready) begin
                                src_req_valid_r <= 1'b0;
                                load_state <= LOAD_WAIT;
                            end
                        end

                        LOAD_WAIT: begin
                            if (src_rsp_valid) begin
                                if (load_lane_last || load_tap_last) begin
                                    cache_mem[load_group] <= cache_word_next;
                                    cache_word <= {(LANES*DATA_WIDTH){1'b0}};
                                    load_group <= load_group + 1'b1;
                                    load_lane  <= 32'd0;
                                end else begin
                                    cache_word <= cache_word_next;
                                    load_lane  <= load_lane + 32'd1;
                                end

                                if (load_tap_last) begin
                                    load_busy  <= 1'b0;
                                    load_done  <= 1'b1;
                                    load_state <= LOAD_IDLE;
                                end else begin
                                    load_tap   <= load_tap + 32'd1;
                                    load_state <= LOAD_REQ;
                                end
                            end
                        end

                        default: begin
                            load_state <= LOAD_IDLE;
                            load_busy <= 1'b0;
                            src_req_valid_r <= 1'b0;
                        end
                    endcase
                end
            end
        end
    endgenerate

endmodule
