# Q-HAR-Accel Code Execution Plan v2

按时间顺序编排的代码层执行计划。文档/品牌/法务/Datasheet/Pitch Deck
等纯文档工作不在本文件覆盖范围内，另文跟踪。

## 总览

- 时长：12 周到"可发外评估的 IP 包"里程碑
- 模型范围：仅 HWTcnCSI；TinyCSIConvNet 冻结为历史参照，不再投入
- 关键路径：阶段 1（顺序 top）→ 阶段 2（首版 PPA）→ 阶段 3（时序闭环）
  → 阶段 4（PPA 矩阵）→ 阶段 5（AXI）→ 阶段 6（功耗）→ 阶段 7（DV 门控）
- 并行轨道 B（模型证据）：阶段 8/9/10/11
- 并行轨道 C（产品系统）：阶段 12/13/14；阶段 14 依赖阶段 5

## 文件命名约定

- 新 RTL 模块：[rtl/](../rtl/)
- 新 testbench：[tb/verilog/](../tb/verilog/)
- 新 Python：[python/](../python/) 对应子目录
- 新脚本：[scripts/](../scripts/)
- 综合 profile：`configs/synth/`
- 报告产物：[reports/](../reports/) 对应子目录

---

## Week 1

### 阶段 1（启动）— HWTcnCSI 顺序控制器 top

读取并理解既有模块接口：

- [rtl/hw_tcn_csi_top_mc.v](../rtl/hw_tcn_csi_top_mc.v) — 拿到层序、`cfg_*` 加载协议
- [rtl/depthwise_conv1d_engine_mc.v](../rtl/depthwise_conv1d_engine_mc.v) — start/done、地址端口
- [rtl/pointwise_conv1d_engine_mc.v](../rtl/pointwise_conv1d_engine_mc.v) — 同上
- [rtl/residual_add_requant_int8.v](../rtl/residual_add_requant_int8.v)
- [rtl/requantize_pipe.v](../rtl/requantize_pipe.v)
- [rtl/gap_engine_mc.v](../rtl/gap_engine_mc.v)
- [rtl/fc_engine_bram.v](../rtl/fc_engine_bram.v)
- [rtl/act_buf_pingpong.v](../rtl/act_buf_pingpong.v)
- [rtl/bram_sp.v](../rtl/bram_sp.v)
- [tb/verilog/tb_hw_tcn_csi_top_mc.v](../tb/verilog/tb_hw_tcn_csi_top_mc.v)

起草新模块：

- 新建 `rtl/hw_tcn_csi_controller.v` — FSM 状态：
  `IDLE → BLK1_DW → BLK1_PW → BLK1_RES → BLK2_DW → BLK2_PW
   → BLK3_DW → BLK3_PW → GAP → FC → ARGMAX → DONE`，输出每个引擎的
  `start/done`、地址基址、ping/pong 选择位
- 在 [docs/](.) 留控制器状态转移草图（一张 ASCII 表足够，不要新增 md）

### 阶段 8 — HWTcnCSI multi-seed 跑通（并行）

直接调用既有 runner：

```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_ut_har_multiseed_compare.ps1 `
  -Seeds "42,52,62" -Models "hw_tcn_csi"
```

确认 [reports/comparison/ut_har_multiseed_summary.md](../reports/comparison/ut_har_multiseed_summary.md)
HWTcnCSI 两行 mean±std 落地。若 runner 不支持单模型，修
[scripts/run_ut_har_multiseed_compare.ps1](../scripts/run_ut_har_multiseed_compare.ps1)
让 `-Models hw_tcn_csi` 单跑。

### 阶段 9 预备 — 决定二级数据集

读 [python/datasets/](../python/datasets/) 现有 loader 风格；定 NTU-Fi-HumanID
或 SignFi 之一。无代码改动。

---

## Week 2

### 阶段 1（继续）— 实现 seq top 与 synth wrapper

- 新建 `rtl/hw_tcn_csi_top_mc_seq.v` — 实例化既有引擎 + ping-pong
  激活银行 + 权重/bias/M/S BRAM 银行；保留 `cfg_we/cfg_target/cfg_addr/cfg_wdata`
- 新建 `rtl/hw_tcn_csi_top_mc_seq_synth.v` — 综合 wrapper，参考
  [rtl/qhar_tiny_int8_top_mc_synth.v](../rtl/qhar_tiny_int8_top_mc_synth.v)：
  暴露 `done` / `output_valid` / `class_out` / 7 个 logits
- 新建 `tb/verilog/tb_hw_tcn_csi_top_mc_seq.v` — 加载
  [tb/vectors/hw_tcn_csi/](../tb/vectors/hw_tcn_csi/) 4 个样本，所有层边界对比
- 修改 [scripts/run_iverilog.ps1](../scripts/run_iverilog.ps1) — 加入新 TB

### 阶段 9 — NTU-Fi loader 与配置（并行）

- 新建 `python/datasets/ntu_fi.py`
- 新建 `configs/ntu_fi_hw_tcn_csi.yaml`
- 修改 [python/train.py](../python/train.py)、[python/quantize_ptq.py](../python/quantize_ptq.py)、
  [python/golden_int8.py](../python/golden_int8.py) — 从 config 读 `in_channels`、`time_steps`
- 修改 [python/models/](../python/models/) HWTcnCSI — `C_in` 参数化（若尚未）

### 阶段 10 预备 — 负样本合成器（并行）

- 新建 `python/data_prep/synthesize_noactivity.py` — 从 UT-HAR 静止片段
  + 高斯噪声合成第 8 类，写到 `data/UT_HAR_unknown/`

---

## Week 3

### 阶段 1（收尾）— iverilog 与首次综合 smoke

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_iverilog.ps1
```

要求 `tb_hw_tcn_csi_top_mc_seq` 4 样本 bit-exact PASS。

```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_vivado_synth.ps1 `
  -Top hw_tcn_csi_top_mc_seq_synth -Part xc7a35tcpg236-1 -ClockPeriodNs 10
```

修改 [scripts/run_vivado_synth.ps1](../scripts/run_vivado_synth.ps1) 默认 `-Top`
切到 `hw_tcn_csi_top_mc_seq_synth`；更新
[scripts/run_vivado_synth.tcl](../scripts/run_vivado_synth.tcl) 的 `read_verilog`
文件清单。

### 阶段 9（继续）— NTU-Fi 训练与 PTQ

- 新建 `scripts/run_ntu_fi_hw_tcn_compare.ps1` — train + eval + PTQ + golden
- 跑通后产出 `reports/comparison/ntu_fi_hw_tcn.md`

### 阶段 10 — Unknown 类配置

- 新建 `configs/ut_har_hw_tcn_csi_unknown.yaml`，`num_classes=8`
- 修改 [python/models/](../python/models/) HWTcnCSI — `num_classes` 参数化（若尚未）
- 修改 [python/evaluate.py](../python/evaluate.py) — 增加
  `--report_fpr_on_class N` 选项，输出 FPR/FNR
- 修改 [python/golden_int8.py](../python/golden_int8.py) — 支持 8 类输出

---

## Week 4

### 阶段 2 — HWTcnCSI 首版 PPA（35T COST）

- 新建 `configs/synth/hw_tcn_csi_cost.yaml` — `Part=xc7a35tcpg236-1`、
  `ClockPeriodNs=10`、profile=`COST`
- 修改 [scripts/run_vivado_synth.ps1](../scripts/run_vivado_synth.ps1) —
  加 `-Profile {COST,PERF}` 开关，转发到 tcl
- 扩展 [python/parse_vivado_reports.py](../python/parse_vivado_reports.py) —
  `--model hw_tcn_csi` 分支输出 `reports/synthesis/hw_tcn_csi_seq_cost_35t.md`

执行：

```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_vivado_synth.ps1 `
  -Top hw_tcn_csi_top_mc_seq_synth -Part xc7a35tcpg236-1 `
  -ClockPeriodNs 10 -Profile COST
```

完成判据：`utilization.rpt` + `timing_summary.rpt` 落地；LUT/FF/BRAM ≤ 70% 35T 预算。

### 阶段 10（收尾）— Unknown 类训练与评估

跑训练 + 评估，记录 closed-set 外 FPR ≤ 5%。

### 阶段 12 起步 — ESP32-CSI 采集脚本骨架

- 新建 `scripts/capture_esp32_csi.ps1` — 串口采集（PowerShell `[System.IO.Ports.SerialPort]`），
  写入 `data/captured/<timestamp>.csv`
- 新建 `data/captured/README.md` — 接线/烧录说明（简短，非项目主文档）

---

## Week 5

### 阶段 3 起步 — HWTcnCSI 时序闭环

读阶段 2 的 `timing_summary.rpt` 找关键路径。预期热点：dwconv MAC 累加链、
pwconv 累加链、`residual_add_requant_int8` 加法+饱和级联。

第一轮改动：

- 修改 [rtl/depthwise_conv1d_engine_mc.v](../rtl/depthwise_conv1d_engine_mc.v) —
  `mac → acc` 之间加一级寄存器
- 修改 [rtl/pointwise_conv1d_engine_mc.v](../rtl/pointwise_conv1d_engine_mc.v) — 同上
- 修改 [rtl/residual_add_requant_int8.v](../rtl/residual_add_requant_int8.v) —
  切成 "两路 requant → 加 → sat" 2 级 pipeline
- 必要时同步调整 `rtl/hw_tcn_csi_top_mc_seq.v` 的 done 握手延迟

每轮改完跑：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_iverilog.ps1
powershell -ExecutionPolicy Bypass -File scripts/run_vivado_synth.ps1 `
  -Top hw_tcn_csi_top_mc_seq_synth -Profile COST
```

### 阶段 11 — QAT prototype

- 新建 `python/qat_train.py` — 使用 `torch.ao.quantization.prepare_qat`
- 新建 `configs/ut_har_hw_tcn_csi_qat.yaml`
- 新建 `scripts/run_qat.ps1`
- 修改 [python/models/](../python/models/) HWTcnCSI — 添加 `QuantStub` / `DeQuantStub`，
  考虑融合 Conv1d+ReLU
- 修改 [python/quantize_ptq.py](../python/quantize_ptq.py) — 抽 scale 导出函数复用给 QAT

### 阶段 12（继续）— ESP32 数据解析

- 新建 `python/datasets/esp32_csi.py` — 解析 ESP32-CSI-Tool CSV/串口格式 → `[C, T]`
- 新建 `python/data_prep/csi_to_uthar.py` — 子载波重采样到 UT-HAR 的 90 维

---

## Week 6

### 阶段 3（继续）— 时序迭代

继续按 `timing_summary.rpt` 切流水。

### 阶段 11（收尾）— QAT 验证

```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_qat.ps1
```

完成判据：QAT INT8 精度 ≥ 当前 PTQ 0.8820；导出的 scale 可重新生成
[tb/vectors/hw_tcn_csi/](../tb/vectors/hw_tcn_csi/)。

### 阶段 12（收尾）— 实际采集一段数据

执行：

```powershell
powershell -ExecutionPolicy Bypass -File scripts/capture_esp32_csi.ps1 `
  -DurationSec 30 -OutDir data/captured
```

把样本喂进 evaluate：

```powershell
python -m python.evaluate --csi_file data/captured/<file>.csv `
  --model hw_tcn_csi --weights <int8_export_dir>
```

完成判据：得到一个预测序列。

### 阶段 13 — Replay demo

- 新建 `python/demo/replay_demo.py` — 读 `data/captured/<file>.csv`，滑窗成
  `[C, T]`，调 INT8 golden，画类别色块时间轴
- 新建 `scripts/run_replay_demo.ps1` — 默认录到 `reports/demo/replay_<timestamp>.gif`

---

## Week 7

### 阶段 3（收尾）— 时序闭环完成

要求 routed WNS ≥ 0 @ 50 MHz（最低），冲 100 MHz（拉伸）。

```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_vivado_impl.ps1 `
  -Top hw_tcn_csi_top_mc_seq_synth -Profile COST
```

### 阶段 13（收尾）— 录 gif/mp4 demo

```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_replay_demo.ps1 `
  -InputFile data/captured/<file>.csv
```

完成判据：`reports/demo/` 下可看 gif。

---

## Week 8

### 阶段 4 — PPA 矩阵

- 新建 `configs/synth/hw_tcn_csi_perf.yaml`
- 新建 `configs/synth/hw_tcn_csi_cost_s25.yaml`（`Part=xc7s25csga225-1`）
- 新建 `configs/synth/hw_tcn_csi_perf_s25.yaml`
- 新建 `scripts/run_ppa_matrix.ps1` — 循环
  `{COST,PERF} × {xc7a35tcpg236-1, xc7s25csga225-1}` 调
  [scripts/run_vivado_synth.ps1](../scripts/run_vivado_synth.ps1) +
  [scripts/run_vivado_impl.ps1](../scripts/run_vivado_impl.ps1)
- 新建 `python/aggregate_ppa_matrix.py` — 读 4 个 run 的 utilization/timing，
  写 `reports/synthesis/ppa_matrix.md` + `.csv`

执行：

```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_ppa_matrix.ps1
python -m python.aggregate_ppa_matrix
```

完成判据：4 行表，至少 1 行 routed WNS ≥ 0。

---

## Week 9

### 阶段 5 — AXI4-Lite + AXI4-Stream 包装

- 新建 `rtl/qhar_axi_lite_regs.v` — 寄存器映射：
  `CTRL[0]=start, CTRL[1]=reset, STATUS[0]=done, STATUS[1]=output_valid,
   CLASS_OUT[2:0], LOGIT0..LOGIT6, IRQ_EN, IRQ_STATUS`
- 新建 `rtl/qhar_axi_stream_in.v` — AXI-Stream → 输入激活 BRAM 写口
- 新建 `rtl/qhar_axi_stream_weight.v` — AXI-Stream → `cfg_*` 桥接（tid 路由）
- 新建 `rtl/hw_tcn_csi_top_axi.v` — 顶层 wrapper
- 新建 `tb/verilog/tb_axi_lite_bfm.v`、`tb/verilog/tb_axi_stream_bfm.v` — 极简 BFM
- 新建 `tb/verilog/tb_hw_tcn_csi_top_axi.v`
- 修改 [scripts/run_iverilog.ps1](../scripts/run_iverilog.ps1) — 加入 AXI TB

完成判据：AXI TB PASS；综合资源开销 ≤ +10% vs 阶段 3。

---

## Week 10

### 阶段 6 — Vivado 功耗估算

- 修改 [scripts/run_vivado_synth.tcl](../scripts/run_vivado_synth.tcl) —
  `synth_design` 后追加 `report_power -file reports/synthesis/<run>/power.rpt`
- 修改 [scripts/run_vivado_impl.tcl](../scripts/run_vivado_impl.tcl) —
  `route_design` 后追加 `report_power -file reports/synthesis/<run>/power_routed.rpt`
- 新建 `python/parse_vivado_power.py` — 解析抽出 dynamic/static/IO/clock
- 修改 `python/aggregate_ppa_matrix.py` — 加两列 Dyn mW、Static mW

重跑阶段 4 的 PPA 矩阵以填充功耗列。

---

## Week 11

### 阶段 7 — DV 门控

- 新建 `scripts/lint.tcl`、`scripts/cdc.tcl` — Vivado 工具命令
- 新建 `scripts/run_lint.ps1` — 优先 Verilator `--lint-only`，回退 Vivado
- 新建 `scripts/run_cdc.ps1` — Vivado `report_cdc`
- 新建 `scripts/run_ci.ps1` — 串
  [scripts/run_iverilog.ps1](../scripts/run_iverilog.ps1) +
  `scripts/run_lint.ps1` + `scripts/run_cdc.ps1`，任一失败退出非零
- 复核 [scripts/run_iverilog.ps1](../scripts/run_iverilog.ps1) 的 `FAIL` 检测确实
  退出非零

### 阶段 14 起步 — Reference example design（依赖阶段 5）

- 新建 `scripts/build_block_design.tcl` — Vivado IP integrator：
  MicroBlaze 或 Zynq + AXI Interconnect + `hw_tcn_csi_top_axi`
- 新建 `scripts/build_bitstream.ps1`

---

## Week 12

### 阶段 14（收尾）— Bitstream + 最小固件

- 新建 `firmware/main.c` + `firmware/Makefile` — 加载权重、跑一帧、读 class
- 跑通：

```powershell
powershell -ExecutionPolicy Bypass -File scripts/build_bitstream.ps1
```

完成判据：`reports/synthesis/example_design/` 下有 bitstream + 自动生成的
内存映射 + 固件 hex。

---

## 关键检查点

| 周末 | 检查项 |
|---|---|
| W1 | `tb_hw_tcn_csi_top_mc_seq` 编译通过；multi-seed 表填好 |
| W3 | `tb_hw_tcn_csi_top_mc_seq` 4 样本 bit-exact PASS；首次综合不膨胀 |
| W4 | HWTcnCSI 35T COST PPA 报告落地；NTU-Fi 跨数据集精度记录 |
| W6 | QAT 精度 ≥ PTQ；自录 CSI 可推理 |
| W7 | Routed WNS ≥ 0 @ 50 MHz；replay demo gif 存档 |
| W8 | 4 行 PPA 矩阵 + ≥ 1 行 timing-clean |
| W9 | AXI TB PASS |
| W10 | Power 数据进 PPA 表 |
| W11 | `run_ci.ps1` 0 critical 通过 |
| W12 | Bitstream 可烧 |

## 决策点

- **W3**：若 A1 综合仍膨胀 → 启动 cost-down 配置（通道数/dilation 减档），
  定义 SKU-A/SKU-B 两档（涉及代码：新 [python/models/](../python/models/)
  HWTcnCSI 变体 + 新 yaml）
- **W7**：若 100 MHz 不可达 → 锁定 50–60 MHz；不需要新代码，只改 PPA 表注释
- **W10**：若 NTU-Fi 精度跌 > 15 pp → 把训练流程从"通用"改为"按房间标定"，
  涉及 `python/train.py` 加 per-domain fine-tune 选项

## 明确不做（与本计划无关的代码工作）

- TinyCSIConvNet 任何新工作（[rtl/qhar_tiny_int8_top*](../rtl/) 保留为 frozen reference）
- ASIC tape-out 流程（DFT/scan/SRAM compiler）
- 多人/多目标分离
- Wi-Fi 6 子载波适配
- PyTorch → RTL 自动生成工具链

---

## 模型与思考深度建议

按 Claude Code 三档模型（Opus 4.7 / Sonnet 4.6 / Haiku 4.5）和四档思考深度
（default / think / think hard / ultrathink）给每个阶段配一档。原则：

- **正确性代价 > 速度代价** 的任务用 Opus + 深度思考（RTL 正确性一旦错会
  污染整条流水）
- **协议/API 多陷阱** 的任务用 Opus + 中度思考（AXI、QAT API）
- **机械整合 / 跑现成脚本** 用 Sonnet 或 Haiku，省钱省时间
- 思考触发：在 prompt 里写 `think` / `think hard` / `ultrathink` 关键词

| 阶段 | 任务摘要 | 复杂度 | 模型 | 思考深度 | 理由 |
|---|---|---|---|---|---|
| 1 | HWTcnCSI 顺序控制器 top + FSM + ping-pong 调度 | 极高 | Opus 4.7 | ultrathink | 关键路径起点；FSM 状态/握手/地址生成一旦错，下游全部错；要同时满足 bit-exact 和 BRAM 推断 |
| 2 | 跑首版 PPA + 解析报告 | 低 | Sonnet 4.6 | default | 调既有脚本 + 加 yaml；解析器只是模式分支 |
| 3 | 时序闭环（迭代加流水） | 高 | Opus 4.7 | think hard | 每轮要根据 `timing_summary.rpt` 决定切哪一级流水，同时保持 bit-exact；迭代多次 |
| 4 | PPA 矩阵脚本 | 中 | Sonnet 4.6 | think | 4 个 profile × 解析聚合，逻辑直；要小心 PowerShell 路径与 tcl 变量传递 |
| 5 | AXI4-Lite + AXI4-Stream wrapper | 高 | Opus 4.7 | think hard | AXI 握手 corner case 多（READY/VALID 同时拉、TLAST、写响应顺序），BFM 容易写漏 |
| 6 | Vivado 功耗估算 | 低 | Sonnet 4.6 | default | TCL 加 `report_power` + parser，工程模式 |
| 7 | Lint/CDC/CI 门控 | 中 | Sonnet 4.6 | think | 工具命令 + 退出码语义需要查，但模式固定 |
| 8 | HWTcnCSI multi-seed 跑通 | 极低 | Haiku 4.5 | default | 只是触发一个已有脚本并检查产物 |
| 9 | NTU-Fi loader + 跨数据集训练 | 中 | Sonnet 4.6 | think | 数据集格式查文档；模型/训练流程已存在，主要做形状泛化 |
| 10 | Unknown 类 + FPR 评估 | 中 | Sonnet 4.6 | think | 数据合成 + 输出维度调 + FPR 计算，分支不深 |
| 11 | QAT prototype | 高 | Opus 4.7 | think hard | `torch.ao.quantization` API 在 conv1d / 自定义残差上有陷阱（fuse、qconfig、observer 选型） |
| 12 | ESP32-CSI 串口采集 + 解析 | 中 | Sonnet 4.6 | think | PowerShell SerialPort 与 ESP32-CSI-Tool 帧格式都有坑，但范围有限 |
| 13 | Replay demo + matplotlib 动画 | 低 | Haiku 4.5 | think | 滑窗 + 模型调用 + 画图，模式化 |
| 14 | Vivado IPI block design + bitstream + 最小固件 | 高 | Opus 4.7 | think hard | IPI TCL 命令多且不容错；MicroBlaze / Zynq 选型与地址映射要前后一致 |

### 触发模板

启动一个新阶段时，可以直接把下面这段贴进 `claude` CLI：

```
切到 <model_id>。
读 docs/code_execution_plan_v2.md 的 "阶段 N" 部分。
think hard，然后按里面的"新建/修改"清单依次开工。
每完成一个新建文件就跑 scripts/run_iverilog.ps1（如涉及 RTL）。
```

模型 id 对照：
- Opus 4.7：`claude-opus-4-7`
- Sonnet 4.6：`claude-sonnet-4-6`
- Haiku 4.5：`claude-haiku-4-5-20251001`

### 成本/速度提示

- 阶段 1、3、5、11、14（Opus + 深度思考）：单阶段成本最高，但都是一次性
  设计工作，不要为了省钱降档；降档很可能让正确性问题外溢到后续阶段
- 阶段 2、6、8、13（Sonnet/Haiku default）：可以跑得快，主要是"跑通+收尾"
- 思考深度可以动态调：先用 `think`，遇到不收敛再升 `think hard` 或 `ultrathink`
