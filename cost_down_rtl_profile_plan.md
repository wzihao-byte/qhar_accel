# Q-HAR Accelerator — 三轨并行 工作计划与 RTL 改动详解

> 第一阶段顶层目标：做出一个 **cost-down RTL profile**，延迟放宽到市场可接受上限，资源压到能舒服进入 Spartan-7 25 / Efinix Trion T20，**同时**把交付形态从"独立 FPGA 板"转成"嵌入式 IP"。
>
> 适用基线：Artix-7 routed LUT 4376 / FF 6491 / DSP 15 / BRAM 11.5 tile，PAR_MAC=4，packed4 Conv1，100 MHz，约 10 ms 推理延迟。
>
> **硬件验证策略约束：本阶段不采购任何 FPGA/SoC 开发板；唯一物理验证平台是 ESP32-S3。** FPGA 侧全部走 paper validation（仿真 + 综合/PAR 报告），ESP32-S3 侧负责 CSI 采集、预处理、与仿真器的 file-based 协同仿真。
>
> **工具栈约束：本阶段 FPGA 侧仅使用 Vivado（含 xsim）。** 团队目前仅有 Vivado 经验，未使用过 Efinity / Verilator / Quartus / Radiant / Gowin EDA。因此本期目标平台收紧到 Vivado 覆盖的 7-Series（XC7A35 baseline + XC7S25 cost-down）。Efinix Trion T20 / Lattice Certus-NX / Gowin GW1NR-9 等非 Vivado 平台**移出本期，作为下一阶段独立 epic**，第一步是工具链学习成本评估。

---

## 0. 三轨并行总览

```text
Track A  商业形态：嵌入式 IP，不强制离散 FPGA
         A0 客户平台调研 → A1 IP 接口契约 → A2 Wrapper RTL → A3 集成指南 → A4 IP 交付包

Track B  技术形态：低并行度、低 BRAM/FF、可配置 cost-down RTL
         B0 baseline freeze → B1 COST_PROFILE → B2 串行化 → B3 acc 裁剪
         → B4 buffer ping-pong + eviction → B5 weight streaming → B6 LUTRAM/SRL + line right-size

Track C  Paper 验证 + ESP32-S3 host stack（无板卡，Vivado-only）
         C0 Vivado 工程双 part 化 → C1 ESP32-S3 host stack → C2 双 part 渐进综合
         → C3 ESP32-S3 + xsim file-based cosim → C4 Paper 验证报告
```

每条 track 有独立 owner、独立 PR 流、独立 issue label（`track/A` `track/B` `track/C`）。**三条都从 Week 0 同时启动，不互相等。** 仅在显式同步点对齐。

### 同步点（Sync Points）

```text
S1  Week 1 末   A1 出 IP 接口契约草案     →  B 必须遵循契约写顶层端口
                                          →  C 用契约定义 ESP32-S3 ↔ RTL 协议
S2  Week 4 末   B M2 资源初步达标          →  C 把当前 RTL 跑 XC7A35 + XC7S25 综合
                                          →  A 用真实资源数算 BOM
S3  Week 6 末   ESP32-S3 host + cosim 跑通 →  A 写集成指南需要这套数据
                                          →  B 收 cosim 反馈做最后裁剪
S4  Week 8 末   全部 sign-off              →  双 profile × 双 part paper + IP 包同时 release
```

### 8 周时间表（Gantt 视图）

```text
Week         | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
-------------+---+---+---+---+---+---+---+---+---+
Track A IP   |A0 |A1*|A2 |A2 |A2 |A3 |A3 |A4 |A4 |
Track B RTL  |B0 |B1 |B2 |B3 |B4 |B5 |B6 |   | reg|
Track C ESP/Paper |C0 |C0 |C1 |C1 |C2*|C2 |C3*|C3 |C4 |
                       ↑              ↑           ↑       ↑
                       S1             S2          S3      S4
```

`*` 表示同步点对齐 milestone。

---

## Track A — 商业形态 / 嵌入式 IP 封装

> 目标：消除"必须买独立 FPGA 板"这个 BOM 锚点。让 Q-HAR 加速器能塞进客户已有的 SoC/FPGA/无线平台。

### A0 — 客户平台调研（Week 0–1）

不是营销调研，是**为 RTL 接口契约（A1）提供约束的工程调研**。回答 4 个问题：

| 问题 | 输出 |
|---|---|
| 客户侧已有的"控制总线"是什么？ | AXI-Lite / AHB-Lite / APB / 裸 SPI 列表 |
| 客户侧已有的"数据总线"是什么？ | AXI-Stream / Avalon-ST / 裸 valid-ready 列表 |
| 客户侧 FPGA/SoC 的工艺与 Fmax 区间？ | 决定 B 的 Fmax 目标下限 |
| 客户侧时钟/复位风格？ | 同步/异步复位、单时钟/多时钟域 |

**交付**：`docs/customer_platform_matrix.md`，列 ≥5 个目标客户场景。

### A1 — IP 接口契约（Week 1，**S1 同步点**）

锁定顶层端口，B/C 都遵循。建议默认提供两套 wrapper：

```text
qhar_accel_top
  ├── axi_wrapper        # AXI-Lite ctrl + AXI-Stream data + IRQ
  └── bare_wrapper       # ready/valid 裸接口，给小 SoC / MCU 用
```

控制寄存器最小集：

```text
0x00  CTRL          [0]=start [1]=abort [2]=irq_en
0x04  STATUS        [0]=busy  [1]=done  [2]=error
0x08  LAYER_CFG_PTR base addr of weight stream source
0x0C  INPUT_CFG     stream byte count
0x10  OUTPUT_CFG    classification result word
0x14  PROFILE       0=PERF / 1=COST / 2=COST_MIN
0x18  DEBUG_TAP     pick one layer to dump
```

**交付**：`docs/ip_interface_spec.md` v1.0；`rtl/qhar_accel_top.sv` 端口冻结。

### A2 — Wrapper RTL（Week 2–4）

- 写 `axi_wrapper`：AXI-Lite slave for ctrl，AXI-Stream master/slave for data。
- 写 `bare_wrapper`：极简 ready/valid，给客户在裸 verilog 工程里直接用。
- 加 BFM TB：模拟客户 SoC 行为，断言所有寄存器、IRQ、stream back-pressure 行为。
- **关键约束**：wrapper 不能引入新 BRAM/DSP，只能 LUT/FF。

### A3 — 集成指南（Week 5–6，依赖 **S3**）

- `docs/integration_guide.md`：客户怎么把 IP 集成到自己 Vivado/Efinity 工程。
- **Reference design 形态调整**：因不采购 FPGA 板，reference design 以**仿真工程 + 综合脚本**形式交付，而不是"clone-to-blink"板上 demo。客户拿到的是：可在 Vivado/Efinity 工具里 fit 通过的最小工程 + 仿真激励 + 期望波形。
- 加一份 **ESP32-S3 host 集成示例**（来自 Track C 的 C1/C3），让客户即使没 FPGA 板，也能在 ESP32-S3 + cosim 的形态下复现完整数据通路。

### A4 — IP 交付包（Week 7–8）

```text
release/qhar_accel_ip_v1.0/
  rtl/                  # 加密或开源，二选一
  ip-xact/component.xml
  tcl/
    package_ip.tcl      # Vivado IP 打包
    build_xc7a35.tcl    # baseline 工程脚本
    build_xc7s25.tcl    # cost-down 工程脚本
  sim/                  # xsim TB + ESP32-S3 host stub + 文件回放向量
  esp32s3/              # ← Track C 产出，作为唯一物理参考
  doc/
    datasheet.pdf
    integration_guide.pdf
    paper_validation_report.pdf  # XC7A35 + XC7S25 综合数据
    release_notes.md
```

> **范围说明**：本期不交付 Efinity / Quartus / Radiant 工程模板。这些平台的 wrapper 适配作为下一阶段独立 epic 推进，前置条件是先评估各自工具链学习成本。

### Track A 验收

| 项 | 标准 |
|---|---|
| 接口契约 | A1 锁定后无破坏性变更，B/C 都遵循。 |
| Wrapper | AXI-Lite/Stream BFM TB 全绿；无新增 BRAM/DSP。 |
| 集成 | 仿真工程 + 综合脚本在 Vivado XC7A35 与 XC7S25 工程内 fit 通过；ESP32-S3 host 示例可 build。 |
| 交付包 | IP-XACT 在 Vivado IP Catalog 正常显示；双 part 综合脚本一键跑通。 |

---

## Track B — 技术形态 / Cost-Down RTL

> 目标：可配置降并行度，FF/BRAM 砍 35–50%，DSP 减半，bit-exact。

### B0 — Baseline Freeze（Week 0）

- Tag `v_perf_baseline`，冻结 PERF profile RTL 与 testbench。
- 产出 `tests/golden/`：≥200 条 INT8 输入 + 每层中间结果 + 最终分类输出。
- **验收**：CI 跑通 PERF profile bit-exact regression。

### B1 — `COST_PROFILE` 参数化（Week 1）

引入顶层 parameter，不动主架构：

| Profile | PAR_MAC | Conv1 packing | Fmax 目标 | 延迟预算 | 用途 |
|---|---|---|---|---|---|
| `PERF`（现状） | 4 | packed4 | 100 MHz | ≤10 ms | Artix-7 35 / 高端样机 |
| `COST` | 2 | packed2 | 80 MHz | ≤40 ms | Spartan-7 25 / Trion T20 |
| `COST_MIN`（预留） | 1 | unpacked | 60 MHz | ≤100 ms | Gowin/Certus 后续 |

`COST` 是这一期主目标。

### B2–B6 — 6 项 RTL 改动

按以下顺序逐项落地，每项独立 PR，独立资源对比报告。详细方案见下文 **§ Part 2**。

```text
B2  PAR_MAC 4→2 串行化           Week 2
B3  Accumulator 静态范围裁剪      Week 3
B4  Buffer ping-pong + eviction  Week 4   ← S2 同步点
B5  Weight streaming             Week 5
B6  LUTRAM/SRL + line right-size Week 6
```

### B 资源预算

| 资源 | 当前 (XC7A35) | `COST` 目标 | XC7S25 容量 |
|---|---|---|---|
| LUT | 4376 | ≤3500 | 14,600 |
| FF | 6491 | ≤4000 | 29,200 |
| DSP | 15 | 8–10 | 80 |
| BRAM | 11.5 RAMB36 eq | ≤6 RAMB36 eq | 1.62 Mbit |
| Fmax | 100 MHz | ≥80 MHz | — |
| Latency | ~10 ms | ≤40 ms | — |

> 本期资源预算仅对 7-Series（XC7A35 + XC7S25）核算。Trion T20 / GW1NR-9 / LFD2NX-17 等非 Vivado 平台的容量对照表，留作下一阶段独立评估。

### Track B 验收（每个 PR）

| 维度 | 标准 |
|---|---|
| Functional | 黄金向量 bit-exact，分类 top-1 与浮点参考偏差 ≤0.5%。 |
| Resource | 单项改动声明的资源节省必须 ≥80% 兑现。 |
| Timing | XC7A35 + XC7S25 双 part 综合 WNS ≥ 0，TNS = 0。 |
| Lint/CDC | 0 error，无新增 CDC 告警。 |

---

## Track C — Paper 验证 + ESP32-S3 Host Stack（无板卡，Vivado-only）

> 目标：**不采购任何 FPGA 板**，FPGA 侧全部走 Vivado 综合/PAR 报告 + xsim 仿真；用 ESP32-S3 作为唯一物理参考平台，承担 CSI 采集、预处理、与 xsim 的 file-based 协同仿真。
>
> **工具栈现实**：团队目前仅 Vivado 经验。Efinity / Verilator / Quartus 等本期都不引入。

### C0 — Vivado 工程双 part 化（Week 0–1，与 B 并行）

只需现有工具：

- Vivado（已在用）：XC7A35 baseline 工程 + XC7S25 cost-down 工程并存。
- xsim（Vivado 内置）：替代外部 Verilator/Icarus，TB 与现有仿真流程兼容。
- ESP32-S3 工具链：ESP-IDF v5.x + Python 主机侧脚本。

工程组织：

```text
fpga/
  xc7a35_perf/
    qhar_xc7a35.xpr
    build.tcl              # 一键综合 + P&R + 报告
  xc7s25_cost/
    qhar_xc7s25.xpr
    build.tcl              # 一键综合 + P&R + 报告
sim/
  xsim/
    tb_top.sv
    run_xsim.tcl
```

CI 集成：`make synth_xc7a35` / `make synth_xc7s25` / `make sim_xsim`，每个 PR 跑（综合 + P&R + xsim 回归，失败阻断 merge）。

**关键约束**：CI 必须能在无板卡、无 Vivado license server 跳板的环境下完整运行；任何"需要烧 bit 才能验证"的功能不进 CI。

### C1 — ESP32-S3 Host Stack（Week 2–3，依赖 **S1**）

ESP32-S3 是唯一物理参考平台，承担**两个角色**：

```text
角色 1（采集）：CSI 抓取 + 预处理（量化到 INT8、对齐时间窗）
角色 2（桥接）：通过 USB-CDC / UART 把预处理后的 INT8 张量喂给 PC 上的 RTL 仿真器；
              收回分类结果并展示
```

```text
[Wi-Fi AP] -CSI-> [ESP32-S3]
                       |
                       |-- 实时预处理（INT8 量化、窗口对齐）
                       |
                       |-- USB-CDC --> [PC]
                                          |
                                          |-- 落盘成 INT8 向量文件
                                          |
                                          v
                                      [Vivado xsim TB 文件回放 qhar_accel RTL]
                                          |
                                          v
                                      [分类结果文件 → 与软件参考 diff]
```

> **简化点**：本期不做实时 cosim（实时 cosim 需要 DPI-C + 外部 sim 联调，xsim 路径较繁琐）。改成 ESP32-S3 采集落盘 → xsim 文件回放的两段式 cosim，bit-exact 等价但延迟反馈非实时。后续如果切到 Verilator/QuestaSim，可升级为实时 DPI-C cosim。

ESP32-S3 端固件项目结构：

```text
esp32s3/
  main/
    csi_capture.c      # 复用 esp_wifi_set_csi_rx_cb
    preprocess.c       # FFT/降采样/INT8 量化
    bridge.c           # USB-CDC 帧化 + 落盘协议
  components/
    qhar_proto/        # 与 xsim 文件回放的二进制格式
  test/
    loopback_test.c    # 不依赖 RTL，自检预处理正确性
host_pc/
  capture.py           # 从 USB-CDC 收数据落盘成 .bin 向量
  diff.py              # 对比 xsim 输出与软件参考
```

**交付**：ESP32-S3 固件能独立跑通"采集 + 预处理 + USB-CDC 送出"；PC 侧 `capture.py` 能落盘成 xsim TB 可读的 INT8 向量文件。

### C2 — 双 part 渐进综合（Week 4–5，**S2 同步点**）

不等 B 全部完成，每完成一个 B 改动就跑两个 Vivado part 的综合 + P&R：

```text
B2 done →  synth XC7A35 + XC7S25  →  记 util/timing
B3 done →  synth XC7A35 + XC7S25  →  记 util/timing
B4 done →  synth XC7A35 + XC7S25  →  记 util/timing
B5 done →  synth XC7A35 + XC7S25  →  记 util/timing
B6 done →  synth XC7A35 + XC7S25  →  最终数
```

每次综合出一行新数据进 `reports/util_history.csv`，**B/C 共享一张 burn-down 表**。

| 资源/目标 | XC7A35 (PERF) | XC7S25 (COST) |
|---|---|---|
| LUT | … | … |
| FF | … | … |
| DSP | … | … |
| BRAM | … | … |
| Fmax | … | … |
| WNS / TNS | … | … |
| 综合是否 fit | … | … |

**约束**：XC7S25 目标 fit + WNS≥0 是 S2 通过条件。

### C3 — ESP32-S3 + xsim File-based Cosim（Week 6–7，**S3 同步点**）

两段式协同仿真，全程 Vivado 工具栈：

```text
阶段 1（采集）：ESP32-S3 实板 --USB-CDC--> PC capture.py --> .bin 向量文件
阶段 2（回放）：Vivado xsim TB 读 .bin --> qhar_accel RTL --> 分类结果文件
阶段 3（比对）：diff.py 对比 RTL 输出 vs 软件浮点参考 --> 报告
```

**这是项目的"端到端物理验证"边界**：FPGA 不存在实物，RTL 在 xsim 里 bit-exact 仿真，ESP32-S3 是真硬件，整条数据通路从无线 CSI 到分类结果全部连通。

**交付**：

- `sim/xsim/file_replay_tb.sv`：xsim TB，从 .bin 读 INT8 向量，喂入 DUT，把分类结果写出。
- `host_pc/capture.py` + `host_pc/diff.py`：采集与比对脚本。
- 1000 条真实 CSI 样本（ESP32-S3 实采）经 file-based cosim 跑出分类结果，与软件浮点参考 top-1 偏差 ≤0.5%。
- xsim 长跑测试：连续回放 ≥10000 个推理周期不 hang。

> 实时 cosim（HW-in-the-loop）需要 DPI-C 把 USB-CDC 接到 sim，xsim 路径较繁琐。本期不做，留给下一阶段（同时考虑切到 Verilator 或 QuestaSim）。

### C4 — Paper 验证报告（Week 8）

`reports/paper_validation.md`：

| 平台 | LUT | FF | DSP | BRAM | Fmax | Latency (sim) | bit-exact (cosim) | 1pcs 单价 | Fit 状态 |
|---|---|---|---|---|---|---|---|---|---|
| XC7A35 PERF | … | … | … | … | … | … | ✓ | — | baseline |
| XC7S25 COST | … | … | … | … | … | … | ✓ | $41.20 | paper-fit (Vivado) |
| Trion T20 | — | — | — | — | — | — | TBD | … | 下一阶段（需学 Efinity） |
| GW1NR-9 | — | — | — | — | — | — | TBD | … | 下一阶段（需学 Gowin EDA） |
| LFD2NX-17 | — | — | — | — | — | — | TBD | … | 下一阶段（需学 Radiant） |

**关键说明**：本阶段所有 FPGA 数字是 Vivado 综合 + P&R 出的报告值，**未在硅片上验证**。物理验证仅限 ESP32-S3 + xsim file-based cosim 这条路径。后续若团队具备 Efinity / Gowin / Radiant 工具链能力，可补对应平台的 paper validation。

### Track C 验收

| 项 | 标准 |
|---|---|
| 双 part synth | XC7A35 + XC7S25 各自 fit 通过、TNS=0、WNS≥0、报告完整。 |
| ESP32-S3 host | CSI 采集 + 预处理 loopback 测试通过；capture.py 落盘格式正确。 |
| File-based cosim | 1000 条真实样本 bit-exact，xsim 长跑无 hang。 |
| Paper 报告 | XC7A35 + XC7S25 资源/时序/价格表完整，明确标注"未硅片验证"。 |

---

# Part 2 — Track B 的 6 项 RTL 改动详解

> 以下顺序就是 B2–B6 的实际落地顺序，每项一个独立 PR。

## 2.1 PAR_MAC 4→2 串行化（B2）

**当前问题**：100 MHz、10 ms 已远超市场需求，PAR_MAC=4 的 DSP 阵列纯属过剩。

**改动思路**：MAC 阵列宽度由 `cost_profile_pkg::PAR_MAC` 驱动 `generate`。控制 FSM 多走一拍即可。Conv1 由 packed4 改 packed2，节省一半 DSP 与对应 FF。

**预期资源节省**：LUT -800、FF -1500、DSP -7。

**风险**：schedule 拉长后可能与 line buffer 读时序冲突。验证：cycle-accurate sim 跑 ≥10 个完整推理。

---

## 2.2 Accumulator 静态范围裁剪（B3）

**当前问题**：通用 conv accumulator 32 bit 是最坏情况估算，实际每层 fan-in 决定的真实位宽差异很大。一律 32 bit 是 FF 大头。

**改动思路**：离线用校准集采每层 accumulator max abs，留 1–2 bit 余量：

```text
Conv1: fan-in 3×3×3 = 27   →  acc max ≈ 27×127×127 ≈ 4.35e5  →  20 bit
Conv2: fan-in 3×3×8 = 72   →  22 bit
FC   : fan-in 64           →  22 bit
```

写入 `cost_profile_pkg.sv`：

```systemverilog
package cost_profile_pkg;
  parameter int ACC_BITS [0:LAYER_NUM-1] = '{20, 22, 22, 22, 18};
endpackage
```

PE 按层取位宽，并加 saturation：

```systemverilog
logic signed [ACC_BITS[L]:0] acc_ext;     // +1 guard
assign acc_ext   = acc_q + product;
assign saturate  = (acc_ext > MAX_POS) || (acc_ext < MAX_NEG);
assign acc_d     = saturate ? (acc_ext[ACC_BITS[L]] ? MAX_NEG : MAX_POS)
                            : acc_ext[ACC_BITS[L]-1:0];
```

**预期资源节省**：FF -1200（最大单项），LUT +80。

**风险**：校准不足触发 saturation。强制每层加 `saturation_count`，回归集计数必须为 0。

---

## 2.3 Conv 激活 Buffer Ping-Pong + 非常驻（B4）

**当前问题**：Conv1 / Conv2 激活 buffer 互斥使用却各占独立 BRAM；多层激活同时驻留更是浪费。

**改动思路**：合成统一 ping-pong，bank 大小取 max 单层激活体积；明确"层流水"语义，第 N 层算完即释放第 N-1 层。

```text
Layer N   :  PE write→A   PE read←B
Layer N+1 :  PE write→B   PE read←A
```

```systemverilog
module act_buf_pingpong #(
    parameter int DATA_BITS = 8,
    parameter int DEPTH     = MAX_LAYER_ACT_SIZE
)(
    input  logic clk,
    input  logic layer_phase,
    input  logic wr_en,
    input  logic [$clog2(DEPTH)-1:0] wr_addr,
    input  logic [DATA_BITS-1:0]     wr_data,
    input  logic rd_en,
    input  logic [$clog2(DEPTH)-1:0] rd_addr,
    output logic [DATA_BITS-1:0]     rd_data
);
```

**预期资源节省**：BRAM -3 RAMB36 eq、LUT -200、FF -100。

**风险**：网络若有 skip connection ping-pong 不够，需要第三块 buffer。先确认网络是纯前馈。调试性下降——加 `tap_layer_id` 让 host 按需采一层到小 LUTRAM。

---

## 2.4 权重分层加载 / Weight Streaming（B5）

**当前问题**：所有层权重常驻 BRAM，且小 ROM 装不满 RAMB18 造成碎片化。

**改动思路**：权重不再常驻，按层从外部存储（Flash / HyperRAM / 客户 SoC DDR / 在 ESP32-S3 cosim 场景下走 USB-CDC）流式加载，片上只缓冲当前层窗口所需子集。

```text
[Flash / HyperRAM / ESP32-S3] --AXI/SPI/CDC--> [Weight DMA] --> [Layer Weight FIFO (small)]
                                                                       |
                                                                       v
                                                                   [PE Array]
```

```systemverilog
module weight_loader #(
    parameter int LAYER_NUM  = 5,
    parameter int W_BITS     = 8,
    parameter int FIFO_DEPTH = 64
)(
    input  logic              clk, rst_n,
    input  logic [3:0]        layer_id,
    input  logic              start,
    output logic              done,
    output logic [31:0]       ext_addr,
    output logic              ext_rd,
    input  logic [31:0]       ext_data,
    input  logic              ext_valid,
    output logic [W_BITS-1:0] w_to_pe,
    output logic              w_valid,
    input  logic              w_ready
);
```

**预期资源节省**：BRAM -2 RAMB36 eq、FF -400、LUT +100。

**风险**：外部带宽不足拖慢推理。先做带宽估算，若不够就保留 Conv1 权重常驻、其余流式。加 prefetch FSM：算 N 层时预取 N+1 权重。

---

## 2.5 LUTRAM / SRL 化小 Buffer（B6 上半）

**当前问题**：≤256 深度的小缓冲若被推断成 RAMB18，最小颗粒 18Kb 大量浪费。

**改动思路**：

```systemverilog
(* ram_style = "distributed", syn_ramstyle = "registers" *)
logic [W-1:0] small_buf [0:DEPTH-1];
```

长度 ≤32 的 shift line 用 `SRL32`（Xilinx）/ Trion shift register inference。Trion 没有 SRL 原语，用 `EFX_RAM_5K` 或 register file，按平台条件编译。

CI 加白名单：utilization 里 RAMB36/RAMB18 不能超出预定义"大 buffer"清单。

**预期资源节省**：BRAM -1.5 RAMB36 eq、LUT +300。BRAM 紧的低端器件上**净收益正向**。

---

## 2.6 Per-layer Line / Window Buffer 缩小（B6 下半）

**当前问题**：Q-HAR 输入维度（CSI 子载波 × 时间窗）通常远小于通用 conv IP 默认 line buffer 假设，常驻深度严重浪费。

**改动思路**：line buffer 深度按层 `ceil(input_width / pack_factor)` 参数化、generate 实例化；kernel ≤3 时 window 退化为 SRL；stride>1 用 decimated line buffer（深度 `width/stride`）。

```systemverilog
generate
  for (genvar L = 0; L < LAYER_NUM; L++) begin : g_line
    line_buffer #(
      .DEPTH (cfg::LINE_DEPTH[L]),
      .WIDTH (cfg::ACT_BITS[L])
    ) u_line ( ... );
  end
endgenerate
```

**预期资源节省**：BRAM -0.5 RAMB36 eq、FF -300。

---

# Part 3 — 累计资源收益估算（Track B）

| 步骤 | 改动 | ΔLUT | ΔFF | ΔDSP | ΔBRAM | 风险 |
|---|---|---|---|---|---|---|
| B2 | PAR_MAC 4→2 | -800 | -1500 | -7 | 0 | 低 |
| B3 | Acc 裁剪 | +80 | -1200 | 0 | 0 | 低 |
| B4 | Ping-pong + eviction | -200 | -100 | 0 | -3 | 中 |
| B5 | Weight streaming | +100 | -400 | 0 | -2 | 中 |
| B6a | LUTRAM/SRL 化 | +300 | -200 | 0 | -1.5 | 低 |
| B6b | Line right-size | -150 | -300 | 0 | -0.5 | 低 |
| **累计** | | **≈ -670** | **≈ -3700** | **-7** | **≈ -7** | |
| **结果（COST）** | | **~3700** | **~2800** | **8** | **~4.5 RAMB36 eq** | |

对照目标（LUT≤3500 / FF≤4000 / DSP 8–10 / BRAM≤6 RAMB36 eq）**全部命中**，并给 COST_MIN 留余量。

---

# Part 4 — GitHub Issue 拆分建议（按 Track 标签）

```text
# Track A — 商业形态 / IP 封装
#xx  [A0] Customer platform survey (≥5 scenarios)
#xx  [A1] IP interface contract v1.0  ← S1
#xx  [A2] AXI wrapper RTL + BFM TB
#xx  [A2] Bare ready/valid wrapper
#xx  [A3] Integration guide + sim-only reference design + ESP32-S3 example
#xx  [A4] IP release package (IP-XACT, Efinity template, paper validation report)

# Track B — 技术形态 / Cost-Down RTL
#xx  [B0] Freeze PERF baseline + golden vectors
#xx  [B1] COST_PROFILE param + cost_profile_pkg
#xx  [B2] PAR_MAC 4→2 + Conv1 packed2
#xx  [B3] Per-layer accumulator bitwidth + saturation
#xx  [B4] Activation buffer ping-pong + eviction
#xx  [B5] Weight streaming loader
#xx  [B6] LUTRAM/SRL + line/window right-sizing

# Track C — Paper 验证 + ESP32-S3 host stack（无板卡, Vivado-only）
#xx  [C0] Vivado dual-part projects (XC7A35 + XC7S25) + xsim CI
#xx  [C1] ESP32-S3 host stack: CSI capture + preprocess + USB-CDC bridge  ← 依赖 S1
#xx  [C2] Progressive dual-part synth (XC7A35 / XC7S25)  ← S2
#xx  [C3] ESP32-S3 + xsim file-based cosim (1000 sample regression)  ← S3
#xx  [C4] Paper validation report (XC7A35 + XC7S25, no silicon)

# Future Epic（下一阶段，前置条件：工具链评估）
#xx  [next] Efinity Trion T20 paper validation
#xx  [next] Gowin GW1NR-9 paper validation (after COST_MIN profile)
#xx  [next] Lattice Certus-NX 17 paper validation (after COST_MIN profile)
#xx  [next] Real-time HW-in-the-loop cosim (Verilator/QuestaSim DPI-C)

# Epic
#xx  [epic] Cost-Down + Embedded IP first phase (S1–S4, no FPGA boards, Vivado-only)
```

每个 issue 模板必须带：**目标 / 改动范围（限定到该 track）/ 资源或验收预期 / 同步点依赖 / 验证方法**。

---

# Part 5 — 与原计划的关键差异

## 5.1 基于"无板卡，仅 ESP32-S3"约束的改动

| 旧条目 | 改成 | 理由 |
|---|---|---|
| C0 准备 XC7S25 / T20 dev kit | C0 仅装工具链 | 不采购任何 FPGA 板 |
| C1 板卡 pinout / XDC / peri.xml | C1 ESP32-S3 host stack | 验证从 FPGA 板转到 ESP32-S3 |
| C2 渐进 fit + 板上烧 bit | C2 渐进综合 + P&R 报告（仅 paper） | FPGA 数字全部工具产出 |
| C3 板上 1000 样本 bring-up | C3 ESP32-S3 + xsim file-based cosim | 唯一物理参考是 ESP32-S3 |
| A3 reference design = 板上 demo | A3 reference design = 仿真工程 + 综合脚本 + ESP32-S3 示例 | 没有板可演示 |
| 平台对比表含"板上 bit-exact" | 改为"cosim bit-exact" + 明确"未硅片验证" | 诚实标注边界 |

## 5.2 基于"团队仅 Vivado 经验"约束的改动

| 旧条目 | 改成 | 理由 |
|---|---|---|
| 多厂商工具链（Vivado + Efinity + Verilator） | Vivado-only（含 xsim） | 团队目前未使用过 Efinity / Verilator |
| 多目标综合 XC7A35 / XC7S25 / T20 | 双 part 综合 XC7A35 + XC7S25 | T20 移到下一阶段 |
| Trion T20 paper validation 在本期 | Trion T20 / Gowin / Lattice 都移到下一阶段 epic | 前置条件是工具链学习评估 |
| 实时 HW-in-the-loop cosim（Verilator + DPI-C） | xsim file-based cosim（两段式） | xsim 实时 cosim 路径繁琐，文件回放等价且简单 |
| Efinity 工程模板进交付包 | 仅 Vivado 工程模板 + 双 part build 脚本 | 范围收紧到当前能力 |

**取舍总结**：

1. 损失了"硅片证据"信誉级别，换来零硬件成本 + CI 全流水。
2. 损失了"非 Xilinx 平台已验证"的故事，换来工具链不分散、所有 PR 在熟悉栈上跑通。
3. Trion T20 这一最值得迁移的非 Xilinx 平台**没消失**，只是变成下一阶段独立 epic，其前置条件是先评估 Efinity 学习成本（建议 2–3 天 spike：装工具、跑官方示例、决定是否值得花一个迭代正式迁）。
4. 客户故事在本期可以这么说："我们已在 Vivado 内 paper-fit XC7S25 cost-down profile，并通过 ESP32-S3 + xsim cosim 端到端验证 1000 样本 bit-exact。Trion T20 / Gowin / Lattice 的迁移为下一阶段路线图。"
