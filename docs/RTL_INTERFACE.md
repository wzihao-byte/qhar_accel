# RTL Interface

The current integration top is `rtl/hw_tcn_csi_top_axi.v`. It wraps the
sequenced HWTcnCSI core and exposes AXI4-Lite control plus two AXI4-Stream
slave channels.

## Top-Level Parameters

| Parameter | Default | Meaning |
| --- | ---: | --- |
| `C_IN` | 90 | CSI input channels. |
| `T_LEN` | 250 | CSI time steps per inference. |
| `STEM_C` | 32 | Stem output channels. |
| `BLOCK1_C` | 32 | Block1 channels. |
| `BLOCK2_C` | 48 | Block2 channels. |
| `BLOCK3_C` | 64 | Block3 channels. |
| `NUM_CLASSES` | 7 | Output classes. |
| `DATA_WIDTH` | 8 | Activation/logit width. |
| `ACC_WIDTH` | 32 | Accumulator/config data width. |
| `CFG_ADDR_WIDTH` | 16 | Internal config address width. |
| `AXI_ADDR_WIDTH` | 8 | AXI-Lite byte address width. |

## Top-Level Signals

| Signal | Direction | Width | Description |
| --- | --- | ---: | --- |
| `clk` | input | 1 | Main clock for AXI-Lite, AXI-Stream bridges, and core. |
| `rst` | input | 1 | Active-high external reset. |
| `s_axi_awaddr` | input | `AXI_ADDR_WIDTH` | AXI4-Lite write address. |
| `s_axi_awvalid` | input | 1 | AXI4-Lite write address valid. |
| `s_axi_awready` | output | 1 | AXI4-Lite write address ready. |
| `s_axi_wdata` | input | 32 | AXI4-Lite write data. |
| `s_axi_wstrb` | input | 4 | AXI4-Lite write strobes; current control uses `WSTRB[0]`. |
| `s_axi_wvalid` | input | 1 | AXI4-Lite write data valid. |
| `s_axi_wready` | output | 1 | AXI4-Lite write data ready. |
| `s_axi_bresp` | output | 2 | AXI4-Lite write response, always OKAY. |
| `s_axi_bvalid` | output | 1 | AXI4-Lite write response valid. |
| `s_axi_bready` | input | 1 | AXI4-Lite write response ready. |
| `s_axi_araddr` | input | `AXI_ADDR_WIDTH` | AXI4-Lite read address. |
| `s_axi_arvalid` | input | 1 | AXI4-Lite read address valid. |
| `s_axi_arready` | output | 1 | AXI4-Lite read address ready. |
| `s_axi_rdata` | output | 32 | AXI4-Lite read data. |
| `s_axi_rresp` | output | 2 | AXI4-Lite read response, always OKAY. |
| `s_axi_rvalid` | output | 1 | AXI4-Lite read data valid. |
| `s_axi_rready` | input | 1 | AXI4-Lite read data ready. |
| `s_axis_input_tdata` | input | 32 | Input activation stream; `TDATA[7:0]` is signed INT8. |
| `s_axis_input_tvalid` | input | 1 | Input stream valid. |
| `s_axis_input_tready` | output | 1 | Input stream ready; always ready in current wrapper. |
| `s_axis_input_tlast` | input | 1 | End of input frame; resets input stream address. |
| `s_axis_weight_tdata` | input | 32 | Weight/bias/requant stream payload. |
| `s_axis_weight_tid` | input | 5 | `cfg_target` selector. |
| `s_axis_weight_tvalid` | input | 1 | Weight stream valid. |
| `s_axis_weight_tready` | output | 1 | Weight stream ready; deasserted when input stream valid is high. |
| `s_axis_weight_tlast` | input | 1 | End of target packet; resets weight stream address. |
| `irq` | output | 1 | Level interrupt: `IRQ_EN[0] && IRQ_STATUS[0]`. |

See `docs/ip_interface_spec.md` for the complete behavioral description.
