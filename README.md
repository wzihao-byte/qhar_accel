# Q-HAR-Accel · Wi-Fi activity recognition on FPGA

I designed an INT8 accelerator in Verilog to recognize human activity from Wi-Fi signals. In the first convolution, 16 filters kept reading the same input window. I loaded it once, reused it across all 16 filters, and ran four multiplications in parallel. In RTL simulation, this layer used **89% fewer clock cycles**. All **4,000 outputs** matched the integer reference exactly.

## How I reduced the cycle count

Each filter uses the same 450 input values at a given time step (90 channels × 5 time samples). Each filter applies its own weights and bias.

| TinyCSIConvNet · first convolution | Original | Optimized |
| --- | --- | --- |
| Input window | Read again for each filter | Buffer once per time step |
| Weights per read | One INT8 value | Four INT8 values in a 32-bit word |
| Arithmetic | One product every three cycles | Up to four products per cycle after filling the pipeline |
| **Cycles per input sequence** | **5,416,000** | **589,000** |

The original circuit waited for each memory read before doing the next multiply. The [new circuit](rtl/conv1d_engine_mc_pack4_lb.v) fetches the next four weights while the [four multipliers](rtl/mac4_int8.v) process the current group. Reducing wait time accounts for the gain beyond four-way parallelism.

I tested both versions of this layer with the same synthetic input, weights and biases. The packed design [missed its 100 MHz timing target](docs/baseline_freeze_v_perf.md) after routing. End-to-end latency on a board remains unmeasured.

## Fitting a larger model on the FPGA

For a separate model, [HWTcnCSI](rtl/hw_tcn_csi_top_mc_seq.v), I addressed two constraints on an Artix-7 35T.

- I [cut block RAM use by 40%](reports/synthesis/stage2_hw_tcn_csi_seq_cost_35t.md) (50 → 30 tiles) by reusing two buffers for six intermediate tensors and moving small weight and bias tables into distributed RAM.
- I [met the 50 MHz timing target](reports/synthesis/stage3_round3_b2_b3_walkreg_35t.md) by inserting registers between memory reads and rescaling in blocks 2 and 3. Failing setup endpoints fell from 36 to zero at a cost of 0.49% more cycles per inference.

## Reproduce the convolution comparison

Use a full Git clone with Python 3, Icarus Verilog and `vvp` on your path. Run this from the repository root.

```sh
python scripts/compare_conv1_cycles.py
```

The [test](scripts/compare_conv1_cycles.py) reads the scalar (`b8dae29`) and four-lane (`3e0a1e0`) engines from Git history. It counts cycles from start to done and checks every output against a Python convolution.

[Setup](README_ENV.md) · [Model accuracy](reports/comparison/ut_har_multiseed_summary.md) · [FPGA results](reports/synthesis/ppa_matrix.md) · [Interface](docs/ip_interface_spec.md) · [Development history](DEVELOPMENT.md)
