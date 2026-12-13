# Q-HAR-Accel · Wi-Fi activity recognition on an FPGA

Can a small FPGA tell the difference between someone sitting down and someone falling? I built an INT8 inference engine in Verilog to classify motion from Wi-Fi channel state information (CSI). Each recording contains 90 channels sampled over 250 time steps.

I started with the first convolution of **TinyCSIConvNet**. I overlapped memory reads with arithmetic, shared one input window across 16 filters, and multiplied four pairs of values in parallel. In RTL simulation, that layer took **589,000 cycles instead of 5,416,000**. All 4,000 outputs matched a Python integer reference.

![Five schedules for the same convolution. Cycles fall from 5,416,000 to 589,000. Buffering with one lane costs more than pipelining alone.](docs/figures/conv1-cycles.svg)

These are simulated cycle counts for one layer on the same synthetic input. The four-lane design missed its 100 MHz timing target. I have yet to measure end-to-end latency on a board.

## Why did four multipliers cut the cycle count by 89%?

Each multiply-accumulate (MAC) multiplies an input by a weight and adds the product to a running sum. The first layer alone needs 90 × 5 × 16 × 250 = 1.8 million MACs, **82% of the [model total](reports/comparison/ut_har_model_comparison.md)**. I started there.

### 1. Keep the multiplier busy

The original controller issued a read, waited a cycle, then used the result. The multiplier sat idle for two out of every three cycles in the inner loop. I changed the controller to issue a read every cycle and track which operands were ready.

![In clock three, the pipelined controller requests C while accumulating A. It completes four products in the first six clocks, compared with two in the original.](docs/figures/read-pipeline.svg)

At clock 3, the new circuit requests pair C while multiplying pair A. After startup, it can consume one pair per clock. **With just one multiplier**, this reduced the layer to 1,824,000 cycles.

### 2. Share one input window across 16 filters

Consider time step 100. Every filter needs the same five samples, 98 through 102, from each of 90 channels. That gives **450 input values**. The original circuit fetched those values separately for each of 16 filters.

I loaded the 450 values into a [local buffer](rtl/conv1d_engine_mc_pack4_lb.v) once per time step. Once the pipeline fills, [four multipliers](rtl/mac4_int8.v) take four values from that buffer and four signed INT8 weights from a single 32-bit word each cycle. The sum goes into a 32-bit accumulator.

![Actual first group from the synthetic test. Four products sum to 6,607. Adding the bias of minus 37,371 gives a partial sum of minus 30,764.](docs/figures/four-lanes.svg)

A filter needs 113 groups to cover 450 products. The last group has two valid lanes, so I mask the other two. After all 16 filters finish, the engine loads the window for the next time step.

**Did buffering alone help?** The one-lane control took 1,937,000 cycles. Filling the buffer added 452 cycles at each of 250 positions, or 113,000 extra cycles. The buffer paid off when it could supply multiple lanes. Two lanes took 1,037,000 cycles and four took 589,000.

**What limits the clock speed?** The [routing report](docs/baseline_freeze_v_perf.md) showed that selecting inputs, multiplying and adding into the accumulator exceeded the 10 ns budget by 6.375 ns. I would next put a register between multiplication and accumulation, then repeat the timing and output checks.

## What went wrong when someone sat down?

TinyCSIConvNet recognized only 60.4% of test windows after quantization. I switched to **HWTcnCSI**, which uses dilated convolutions to capture motion over longer intervals. Its [sequential FPGA core](rtl/hw_tcn_csi_top_mc_seq.v) uses a different first layer, so the 89% cycle reduction applies only to TinyCSIConvNet.

| [UT-HAR test run](reports/comparison/ut_har_model_comparison.md) | Parameters | MACs per recording | FP32 accuracy | INT8 accuracy |
| --- | ---: | ---: | ---: | ---: |
| TinyCSIConvNet | 9,015 | 2.18 M | 59.4% | 60.4% |
| HWTcnCSI | 21,111 | 5.09 M | 88.0% | **88.2%** |

When I replaced floating-point rescaling with integer multiplication and a right shift, HWTcnCSI accuracy dropped to **79.8%**. I traced the difference to how the circuit discarded fractional bits between layers.

![UT-HAR test sample 176. A direct shift gives fall 21 and sit down 14. Rounding changes the scores to 20 and 26, correcting the prediction.](docs/figures/sit-down-example.svg)

For test window 176, the person sat down. A direct shift gave “fall” the higher score. I added half a step before shifting in both the [Python reference](python/golden_int8.py#L626-L647) and the [Verilog rescaling unit](rtl/requantize.v#L17-L39). For example, shifting 15 right by three bits gives 1. Adding 4 first gives 2, the nearest integer to 15 ÷ 8.

| Same weights and inputs, seed 42 | [Direct shift](reports/quantization/ut_har_hw_tcn_csi_int8_hwms_check/int8_predictions.csv#L178) | [Rounded shift](reports/quantization/ut_har_hw_tcn_csi_int8_hwround_check/int8_predictions.csv#L178) |
| --- | ---: | ---: |
| Correct predictions across 500 test windows | 399 (79.8%) | **441 (88.2%)** |
| Sit-down windows classified as falls | 12 of 121 | **1 of 121** |

Rounding corrected 47 predictions and introduced five new errors. These are software evaluations of fixed-point arithmetic. The chart shows the channel mean for readability. The model receives all 90 channels.

## How did the larger network fit on the FPGA?

### Reuse memory after the last read

The initial HWTcnCSI design occupied **all 50 block RAM tiles** on the Artix-7 35T. I checked when each layer last read its inputs. In blocks 2 and 3, I could alternate between two buffers because each intermediate result had only one consumer.

![Bank A and bank B alternate between reads and writes. After step 2 reads result 1, step 3 can safely reuse bank A.](docs/figures/buffer-reuse.svg)

I kept separate storage in block 1 because its residual connection needs two earlier results at once. I also moved 13 small weight and bias tables into distributed RAM, which uses lookup tables (LUTs) in the FPGA fabric.

| [Artix-7 35T synthesis](reports/synthesis/stage2_hw_tcn_csi_seq_cost_35t.md) | Block RAM tiles | LUTs |
| --- | ---: | ---: |
| Separate buffers | 50 / 50 | 7,543 |
| Two alternating buffers for blocks 2 and 3 | 36.5 / 50 | 7,617 |
| Small tables moved to distributed RAM | **30 / 50** | 8,105 |

The changes freed **20 RAM tiles (40%)** at the cost of 562 additional LUTs. Both memory optimizations passed the four RTL tests at 5,681,477 cycles per recording.

### Give a long calculation another clock cycle

At 50 MHz, the circuit gets 20 ns between clock edges. After I pipelined the [arithmetic units](reports/synthesis/stage3_round1_pipe1_35t.md) and [first residual block](reports/synthesis/stage3_round2_pipe1_b1reg_35t.md), the timing report still showed a problem in blocks 2 and 3. Reading RAM, applying ReLU and rescaling the value took too long for one cycle. I [registered the RAM output](rtl/hw_tcn_csi_top_mc_seq.v#L1151-L1168) and changed the controller to wait one more cycle before writing the result.

![Splitting memory access from rescaling changes the core’s worst setup slack from minus 1.202 ns to plus 0.261 ns at 50 MHz.](docs/figures/timing-path.svg)

| [Final timing change at 50 MHz](reports/synthesis/stage3_round3_b2_b3_walkreg_35t.md) | Before | After |
| --- | ---: | ---: |
| Worst setup slack after routing | −1.202 ns | **+0.261 ns** |
| Failing setup endpoints | 36 | **0** |
| RTL cycles per recording | 5,761,477 | 5,789,477 |

Across 48 channels in block 2 and 64 in block 3, the extra wait cost (48 + 64) × 250 = **28,000 cycles per recording** (+0.49%). The constrained internal paths now met the 50 MHz target. All four full-network RTL test cases still matched the reference bit for bit. The [100 MHz runs](reports/synthesis/ppa_matrix.md) remain below target.

## Reproduce the convolution benchmark

Run the [convolution comparison](scripts/compare_conv1_cycles.py) from a full Git clone with Python 3, Git, Icarus Verilog and `vvp` on your path. It needs no dataset or FPGA board.

```sh
python scripts/compare_conv1_cycles.py
```

The script reads the original scalar engine (`b8dae29`), the pipelined scalar and original four-lane engines (`3e0a1e0`), and the configurable engine (`7dc4e28`) from Git history. It counts cycles from start to done, excluding input and weight loading. Each run checks all 4,000 outputs by address. Both four-lane implementations produce the same result.

[Environment setup](README_ENV.md) · [Dataset layout](data/README.md) · [Multi-seed accuracy](reports/comparison/ut_har_multiseed_summary.md) · [RTL tests](scripts/run_iverilog.ps1) · [Hardware interface](docs/ip_interface_spec.md) · [Development history](DEVELOPMENT.md)
