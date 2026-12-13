# Q-HAR-Accel · Wi-Fi activity recognition on an FPGA

Can a change in a Wi-Fi signal tell us whether someone sat down or fell? I built a Verilog accelerator that uses Wi-Fi channel state information (CSI) to recognize **seven activities**. It takes **90 channels × 250 time steps** and returns seven INT8 scores and a class ID.

I trained the model in PyTorch and built a fixed-point Python reference to check the Verilog core and its AXI interface.

[Explore 500 predictions](docs/rounding-demo.html) · [Run the RTL](#run-the-rtl) · [Compare results](#what-improved) · [Read the hardware interface](docs/ip_interface_spec.md)

![Four UT-HAR windows replayed with two fixed-point arithmetic rules. In window 176, rounding changes the prediction from fall to sit down. Across 500 windows, accuracy rises from 79.8% to 88.2%.](docs/figures/rounding-replay.gif)

**Try the demo.** Download [rounding-demo.html](docs/rounding-demo.html) with GitHub’s **Download raw file** button and open it in a browser. Start at window **176**. The person sat down, but the original model predicted a fall. Then select **New errors** to see five cases where rounding made the prediction worse. The file works offline using saved software predictions.

The animation replays four UT-HAR test windows. Color shows each channel’s deviation from its mean, clipped at ±2 for display. The bars compare the winning classes before and after rounding. Both runs use the same inputs and weights.

## What improved

| Experiment | Before → after | Gain |
| --- | --- | --- |
| [INT8 rounding](#why-rounding-matters) | 79.8% → **88.2%** | 42 fewer errors |
| [INT8 training](#training-for-int8) | 84.93% → **88.47%** | +3.5 points |
| [Block RAM](#fitting-the-network-on-an-artix-7) | 50 → **30 tiles** | 40% fewer |
| [50 MHz slack](#timing-at-50-mhz) | −1.202 → **+0.261 ns** | 36 → 0 timing failures |
| [Tiny Conv1](#the-first-convolution-benchmark) | 5.416M → **589k cycles** | 89.1% fewer |

Rounding improved software accuracy on 500 test windows with seed 42. The training comparison averages three seeds. The next two rows use Vivado results for the HWTcnCSI core on an Artix-7 35T. The last row isolates **one layer of the earlier TinyCSIConvNet** in RTL simulation.

**Hardware status.** The [routed core](reports/synthesis/ppa_matrix.md) meets 50 MHz on constrained internal paths. The [AXI wrapper](reports/synthesis/stage5_axi_35t.md) has passed simulation and synthesis. The 100 MHz target remains open, and there is [no board-level latency measurement yet](reports/synthesis/example_design/stage14_pynq_z2_smoke/build_status.md).

## From Wi-Fi samples to an activity

[HWTcnCSI](python/models/tiny_csi_cnn.py#L130) is a temporal convolutional network with **21,111 parameters** and **5.09 million multiply-accumulates per window**. Its seven [output classes](python/visualize_results.py#L54-L62), in order, are bed, fall, pick up, run, sit down, stand up and walk.

1. **Read the signal.** A five-tap convolution combines the 90 input channels into 32 feature maps.
2. **Track motion over time.** Three depthwise convolutions sample each feature at intervals of 1, 2 and 4 time steps. Pointwise convolutions mix the channels, expanding the width from 32 to 48 to 64. The first block also adds its input back through a residual connection.
3. **Choose the activity.** The core averages each of the 64 features over time. A fully connected layer produces seven signed INT8 scores. The highest score wins.

The [sequential Verilog core](rtl/hw_tcn_csi_top_mc_seq.v) multiplies signed INT8 values and accumulates into INT32. The [AXI wrapper](rtl/hw_tcn_csi_top_axi.v) takes weights and input windows on separate AXI4-Stream ports. A host starts inference over AXI4-Lite, waits for an interrupt, then reads the class and all seven scores. Weights can stay on chip between windows.

## Run the RTL

With **Icarus Verilog** (`iverilog` and `vvp`) on your path, run this from a terminal. The test uses the [included vectors](tb/vectors/hw_tcn_csi/) and needs no dataset, model training or FPGA board.

```sh
git clone https://github.com/wzihao-byte/qhar_accel.git
cd qhar_accel
iverilog -g2012 -I rtl -y rtl -y tb/verilog -s tb_hw_tcn_csi_top_axi -o axi.vvp tb/verilog/tb_hw_tcn_csi_top_axi.v
vvp axi.vvp
```

The [AXI testbench](tb/verilog/tb_hw_tcn_csi_top_axi.v) loads the model, streams one window and checks the interrupt, class and seven scores. Look for these lines in the output.

```text
tb_hw_tcn_csi_top_axi sample=0 checked class=0 cycles=5789477
tb_hw_tcn_csi_top_axi PASS samples=1
```

<details>
<summary><strong>Check four full-network windows against the Python reference</strong></summary>

```sh
iverilog -g2012 -I rtl -y rtl -y tb/verilog -s tb_hw_tcn_csi_top_mc_seq -o core.vvp tb/verilog/tb_hw_tcn_csi_top_mc_seq.v
vvp core.vvp
```

The expected classes are `0, 3, 0, 0`. Look for `PASS samples=4`. Each window takes **5,789,477 core cycles**. At 50 MHz, that works out to about **115.8 ms** of computation, excluding data transfers.

These [vectors](tb/vectors/hw_tcn_csi/manifest.json) use the seed-42 model after quantization-aware fine-tuning. [Window 1](tb/vectors/hw_tcn_csi/labels.csv#L3) illustrates what the test verifies. The reference and RTL both predict “run” for a window labeled “bed.” The hardware reproduces the model’s mistake exactly.

</details>

<details>
<summary><strong>Replay a longer signal in Python</strong></summary>

The [sliding-window demo](python/demo/replay_demo.py) joins 12 UT-HAR test recordings and advances 50 time steps per prediction. The top strip shows the recorded labels, the trace shows mean CSI magnitude and the bottom strip shows model predictions. A window that spans two recordings can mix activities.

![Sliding-window replay of concatenated UT-HAR test recordings using the seed-42 fine-tuned INT8 model.](reports/demo/replay_qat_seed42.gif)

To regenerate the GIF, use Python 3.10, follow the [UT-HAR data layout](data/README.md) and run the following commands from the repository root. The [exported INT8 weights and scales](reports/multiseed/ut_har_hw_tcn_csi/seed_42/qat_int8/) are included.

```sh
python -m pip install -r requirements.txt
python -m python.demo.replay_demo --config configs/ut_har_hw_tcn_csi.yaml --quant_dir reports/multiseed/ut_har_hw_tcn_csi/seed_42/qat_int8 --output replay.gif
```

The replay script prints “window center” but compares each prediction with the label at the **start** of its window. All accuracy results in this README use the original test windows.

</details>

## Why rounding matters

The original [post-training quantization (PTQ) run](reports/comparison/ut_har_model_comparison.md) reached 88.2% accuracy with floating-point rescaling between INT8 layers. When I replaced that rescaling with integer multiplication and an arithmetic right shift, accuracy fell to **79.8%**.

A right shift by three bits turns 15 into 1. Adding half a step first gives `(15 + 4) >> 3 = 2`, closer to 15 ÷ 8. I implemented this rule at layer boundaries in the [Python reference](python/golden_int8.py#L626-L647) and the [Verilog rescaling unit](rtl/requantize.v#L17-L39). For a positive shift S, the offset is `1 << (S - 1)`. The result saturates to the signed INT8 range.

![Window 176. A direct shift gives fall 21 and sit down 14. Rounding changes the scores to 20 and 26, correcting the prediction.](docs/figures/sit-down-example.svg)

Across all 500 windows, rounding **corrected 47 predictions and introduced 5 errors**. Of 121 sit-down windows, the model misclassified 12 as falls with a [direct shift](reports/quantization/ut_har_hw_tcn_csi_int8_hwms_check/int8_predictions.csv#L178) and just **one** with a [rounded shift](reports/quantization/ut_har_hw_tcn_csi_int8_hwround_check/int8_predictions.csv#L178). The rounded run matched the class chosen by the [floating-point rescaling reference](reports/quantization/ut_har_hw_tcn_csi_int8_float_check/int8_predictions.csv) on all 500 windows.

## Training for INT8

I also tested whether the weights could adapt to quantization during training. I simulated INT8 rounding while fine-tuning each of three FP32 models, then exported them through the same PTQ pipeline. The largest gain came from seed 62, which went from **81.0% to 87.0%**.

![Accuracy rose from 88.2 to 90.0 percent for seed 42, 85.6 to 88.4 for seed 52 and 81.0 to 87.0 for seed 62.](docs/figures/training-results.svg)

The mean rose from [84.93%](reports/comparison/ut_har_multiseed_summary.md) to [88.47%](reports/quantization/stage11_qat.md). The sample standard deviation fell from 3.65 to 1.50 percentage points. Both sides use software INT8 evaluation with floating-point rescaling. This comparison changes the training method, while the rounding experiment keeps the weights fixed.

## Fitting the network on an Artix-7

The first HWTcnCSI implementation used every block RAM tile on the Artix-7 35T. In blocks 2 and 3, each intermediate result has a single consumer. Once that consumer finishes reading, the next stage can overwrite the old data.

| [35T synthesis](reports/synthesis/stage2_hw_tcn_csi_seq_cost_35t.md) | Block RAM tiles | LUTs |
| --- | ---: | ---: |
| Separate buffers | 50 / 50 | 7,543 |
| Alternate between two buffers in blocks 2 and 3 | 36.5 / 50 | 7,617 |
| Move 13 small memories into distributed RAM | **30 / 50** | 8,105 |

These changes freed **20 RAM tiles** at the cost of **562 extra lookup tables**. All four test cases kept the same outputs and cycle count.

<details>
<summary>See which buffers can share memory</summary>

![After step two reads the result of step one from bank A, step three can safely reuse bank A.](docs/figures/buffer-reuse.svg)

Block 1 keeps separate storage because the residual addition needs the stem output and pointwise output at the same time.

</details>

### Timing at 50 MHz

After pipelining the [arithmetic units](reports/synthesis/stage3_round1_pipe1_35t.md) and [first residual block](reports/synthesis/stage3_round2_pipe1_b1reg_35t.md), the core still missed its 20 ns deadline. I [registered the RAM output](rtl/hw_tcn_csi_top_mc_seq.v#L1151-L1168) in blocks 2 and 3, giving rescaling a separate cycle.

![Splitting the RAM read from rescaling changes worst setup slack from minus 1.202 ns to plus 0.261 ns at 50 MHz.](docs/figures/timing-path.svg)

The extra wait cost `(48 + 64) × 250 = 28,000` cycles per window, a **0.49%** increase. The [routed implementation](reports/synthesis/stage3_round3_b2_b3_walkreg_35t.md) went from 36 failing setup endpoints to zero. The [final 35T build](reports/ppa_matrix/stage4_cost_35t/utilization_routed.rpt) still uses **84 of 90 DSP slices**, leaving little room for more parallel arithmetic.

## The first convolution benchmark

Before HWTcnCSI, I used **TinyCSIConvNet** to study how memory access limits throughput. Its first convolution accounts for 1.8 million of the network’s 2.18 million multiply-accumulates. I later switched to HWTcnCSI for its stronger [UT-HAR accuracy](reports/comparison/ut_har_model_comparison.md). Its first layer has 32 filters, twice as many as the benchmark layer.

![Five schedules for TinyCSIConvNet Conv1. Pipelining cuts the cycle count. A one-lane buffer adds overhead. Four lanes reduce the original 5,416,000 cycles to 589,000.](docs/figures/conv1-cycles.svg)

To reproduce the comparison, run the [benchmark](scripts/compare_conv1_cycles.py) with Python 3, Icarus Verilog and a full Git clone. It reads historical RTL revisions from Git and uses one deterministic synthetic input.

```sh
python scripts/compare_conv1_cycles.py
```

All **4,000 outputs** match the integer reference for every schedule. The count runs from start to done and excludes data loading. The four-lane design [missed the 100 MHz target](docs/baseline_freeze_v_perf.md) by 6.375 ns, so these counts alone cannot establish a wall-clock speedup.

<details>
<summary>How pipelining and four lanes cut the cycle count</summary>

### Keep the multiplier busy

The original controller issued a read, waited a cycle, then used the result. The multiplier sat idle for two out of every three cycles. I changed the controller to issue a read every cycle and track which operands were ready.

![In clock three the pipelined controller requests C while accumulating A. It completes four products in six clocks compared with two in the original.](docs/figures/read-pipeline.svg)

At clock 3 the controller requests pair C while multiplying pair A. With one multiplier, pipelining alone brought the layer down to **1,824,000 cycles**.

### Share one input window across 16 filters

At time step 100, every filter needs samples 98 through 102 from all 90 channels. Loading these 450 values once into a [local buffer](rtl/conv1d_engine_mc_pack4_lb.v) saves repeated reads. Filling the buffer costs 452 cycles per position, so the one-lane version actually takes **113,000 more cycles** than the pipelined scalar design.

![The first four products in the synthetic test sum to 6,607. Adding the bias of minus 37,371 gives a partial sum of minus 30,764.](docs/figures/four-lanes.svg)

With [four multipliers](rtl/mac4_int8.v), the buffer supplies four activations per cycle and one 32-bit word supplies four signed INT8 weights. Each filter needs 113 groups to cover 450 products. The last group has only two valid lanes, so the circuit masks the other two.

</details>

## Project guide

| Goal | Start here |
| --- | --- |
| Train and evaluate | [Environment](README_ENV.md) · [Dataset layout](data/README.md) · [HWTcnCSI configuration](configs/ut_har_hw_tcn_csi.yaml) · [Training](python/train.py) |
| Reproduce quantization | [PTQ](python/quantize_ptq.py) · [Fine-tuning](scripts/run_qat.ps1) · [Integer reference](python/golden_int8.py) |
| Verify the hardware | [Architecture](docs/hw_tcn_csi_rtl_architecture.md) · [Vector export](scripts/run_export_hw_tcn_vectors.ps1) · [RTL regression](scripts/run_iverilog.ps1) |
| Integrate the core | [AXI register map](docs/ip_interface_spec.md) · [Reference firmware](firmware/qhar_pynq_z2/README.md) · [Board build status](reports/synthesis/example_design/stage14_pynq_z2_smoke/build_status.md) |
| Review the evidence | [Vivado matrix](reports/synthesis/ppa_matrix.md) · [Separate NTU-Fi experiment](reports/comparison/ntu_fi_hw_tcn.md) · [Limitations](docs/risk_and_limitations.md) · [Development log](DEVELOPMENT.md) |

[MIT License](LICENSE)
