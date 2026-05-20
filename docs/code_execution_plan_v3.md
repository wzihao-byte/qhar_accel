# Q-HAR-Accel Code Execution Plan v3 — Phase 5 / 14 Push

按时间顺序编排的代码层执行计划，承接 [code_execution_plan_v2.md](code_execution_plan_v2.md)
之后的工作。本 v3 的目标是**把 IP 从"技术 demo 70%"推到"早期评估包 80%+"**，
对齐 [commercial_ip_roadmap.md](commercial_ip_roadmap.md) Phase 5 与 Phase 14
的验收条款。

起算日期：2026-05-19。

## 背景与战略

v2 已闭环阶段 1-11、13。商业 roadmap 自评显示：

- Phase 1 (量化合同)：done
- Phase 2/3 (RTL engines + top)：done
- Phase 4 (PPA evidence)：done @ 50 MHz / 35T COST + S25
- Phase 5 (company evaluation package)：**缺口集中点**
- Phase 6 (productization)：3-12 个月，明确不在本计划范围

**ESP32 跨设备推理（v2 阶段 12 W6）明确延后到 Phase 6**。理由：跨设备
0-shot transfer 在 WiFi-CSI 文献里是公认难题（intra-device 85-95% vs cross-
device < 30%），该限制是行业普适，不是本 IP 的瑕疵。客户用所交付的训练+
量化工具链在自家硬件上重训是 IP 商业模式的标准前提，与 Synopsys NPU /
Sony IMX500 / GreenWaves GAP9 的卖法一致。在 Phase 5 风险文档里把这点说
透即可。已写完的 [python/datasets/esp32_csi.py](../python/datasets/esp32_csi.py)
与 [python/data_prep/csi_to_uthar.py](../python/data_prep/csi_to_uthar.py)
作为 "Phase 6 infrastructure already in place" 的证据保留，不再投入。

## 总览

- 时长：4 周（到 2026-06-16 前后）
- 关键路径：Track A (Phase 5 文档包) → Track B (Phase 14 参考板)
- Track C 在 Track A 早期完成 v2 遗留工件的 commit
- Track A 与 B 可在 W2 末并行

## 文件命名约定

- 新文档：[docs/](.)
- 新 RTL wrapper：[rtl/](../rtl/)（仅 Track B 用，且尽量不动现有引擎）
- 新脚本：[scripts/](../scripts/)
- 新固件：`firmware/`（Phase 14 启动后才创建）
- 产物：[reports/synthesis/example_design/](../reports/synthesis/)

---

## Track A — Phase 5 Company Evaluation Package

目标：让评估方在 30 分钟内读懂 accuracy / RTL 架构 / 资源开销 / 性能上限 /
接入界面 / 已知限制。

### A1 IP interface description — `docs/ip_interface_spec.md`

抽取 [rtl/qhar_axi_lite_regs.v](../rtl/qhar_axi_lite_regs.v)、
[rtl/qhar_axi_stream_in.v](../rtl/qhar_axi_stream_in.v)、
[rtl/qhar_axi_stream_weight.v](../rtl/qhar_axi_stream_weight.v) 的实际寄存器
与端口，写成评估方可直接用的接入手册：

- AXI4-Lite 寄存器图谱：偏移 / 位域 / 读写权限 / reset 值
- AXI4-Stream 通道：输入激活 / 权重加载 / `tdata` / `tlast` / `tuser` 语义
- 中断 / 状态时序图（ASCII 即可）
- 集成示例：典型 SoC 接线 + 4 步推理时序
- 时钟 / 复位 / power-on 约束

A1 与 RTL 必须一一对照——任何偏离都视为 A1 的缺陷。

### A2 Risk and limitation list — `docs/risk_and_limitations.md`

- **Cross-device transfer**：直接引用文献区间（intra 85-95%, cross 0-shot
  < 30%），声明客户需在目标硬件采集 + 重训；交付的训练 / PTQ / golden
  pipeline 把这一步压到"1-2 周/设备"。
- **Dataset limitations**：UT-HAR (Intel 5300, 5 GHz)、NTU-Fi (Atheros 9580)
  都是 lab 数据集；production 场景的 accuracy 要客户自己测。
- **Fmax envelope**：目前 50 MHz timing-clean @ 35T COST；100 MHz 需进一步切
  流水（W7 决策已锁 50 MHz）。
- **Resource budget**：21k params / 5M MACs / LUT/FF/BRAM 数字直接引 Phase 4
  报告。
- **Customer responsibilities**：数据采集、域适应训练、量化校准集、bitstream
  烧录、产品级 SDK。

### A3 Commercial summary — `docs/commercial_summary.md`

一页纸定位：

- 目标客户：WiFi 芯片厂商（MediaTek / Espressif）、CSI 传感整合厂商
  （Origin Wireless 替代）、白牌路由器 / IoT 网关厂商
- 交付物清单：RTL IP（含 AXI wrapper）+ 训练 pipeline + PTQ + golden +
  PPA 报告 + 参考板设计（Track B 产物）
- 竞品对照表：通用 NPU（Hailo / Ambiq）vs 本 IP（CSI-specialized、更小、
  BOM 更低）
- 评估 → 集成 → 量产路径：1-2 周评估、1-2 月集成、3-6 月量产

### A4 GitHub Pages overview — `docs/pages/index.md` + `docs/pages/_config.yml`

落 GitHub Pages（jekyll-minimal 主题），首页含：

- 一段口号 + 一张架构图（直接复用 [docs/hw_tcn_csi_rtl_architecture.md](hw_tcn_csi_rtl_architecture.md)
  里的 ASCII 图，转 SVG/PNG 视情况）
- PPA 高亮三个数字（accuracy / Fmax / area）
- replay demo gif（已有 commit 94b2950 产物）
- 链接到 A1/A2/A3 + 现有 architecture / verification 文档

不引入静态生成依赖之外的任何代码。

### A5 复核既有架构 / 验证文档

[docs/hw_tcn_csi_rtl_architecture.md](hw_tcn_csi_rtl_architecture.md) 与
[docs/verification_plan.md](verification_plan.md) 在 W4-W11 期间持续被 RTL
变更追赶。A5 的工作是逐节对照当前 RTL 实状，**只在不一致处改**：

- 模块清单与 [rtl/](../rtl/) 实际文件比对
- FSM 状态图与 [rtl/hw_tcn_csi_top_mc.v](../rtl/hw_tcn_csi_top_mc.v) 当前
  实现比对
- 验证矩阵与 [scripts/run_iverilog.ps1](../scripts/run_iverilog.ps1) 实际 TB
  列表比对

不重写、不扩页数。

---

## Track B — Phase 14 Reference Example Design

目标：评估方下载仓库后，一条命令产生可烧的 bitstream + 最小固件 hex，
板子上能跑一帧 hello-world 推理并打印类别。

### B1 决策：参考板选型（W3 W1 前完成）

候选：

| 选项 | 优点 | 缺点 |
|---|---|---|
| PYNQ-Z2（Zynq-7020） | 有 ARM PS，固件熟悉度高，社区资源多 | 不是 Phase 4 验过的 Artix-7 35T |
| Arty A7-35T（MicroBlaze） | 与 Phase 4 PPA 报告 part 完全一致 | MicroBlaze 工程链路繁，烧录工具链对评估方门槛高 |
| Arty A7-100T（MicroBlaze） | 部分容易过；同系列；评估方常备 | 资源用量看起来比 Phase 4 报告冗余 |

**默认选 PYNQ-Z2**：减少评估方搭建摩擦的优先级 > 与 Phase 4 part 严格一致；
PPA 报告作为独立证据继续引用 35T 数字。决策点见下方。

### B2 Vivado IPI block design — `scripts/build_block_design.tcl`

- Zynq PS + AXI Interconnect + [rtl/hw_tcn_csi_top_axi.v](../rtl/hw_tcn_csi_top_axi.v)
- 地址映射：AXI4-Lite 控制 @ 0x4000_0000；AXI4-Stream（激活 / 权重）通过
  HP 端口走 DMA
- 时钟：PS 出 50 MHz 给 PL
- 输出 `bd.tcl`、`wrapper.v`

### B3 Bitstream build orchestration — `scripts/build_bitstream.ps1`

- 调 B2 的 tcl 生成 block design
- 调 [scripts/run_vivado_synth.ps1](../scripts/run_vivado_synth.ps1) /
  [scripts/run_vivado_impl.ps1](../scripts/run_vivado_impl.ps1) 复用现成流程
- 产 `reports/synthesis/example_design/<stamp>/{bitstream.bit, memory_map.json,
  timing_summary.rpt, utilization.rpt}`

### B4 最小固件 — `firmware/main.cpp` + `firmware/CMakeLists.txt`

注意：v2 阶段 14 描述写的是 `firmware/main.c`，但项目 memory 记录显示
FPGA 侧 `firmware/` 仍是 C（与 ESP32-S3 端 C++ 区分）。**B4 继续用 C**：
ESP32-S3 backbone 才是 C++，FPGA 这边维持 C。

固件职责：

- 通过 AXI4-Lite 配置 IP（reset → load weights → load activations → start）
- 读 `CLASS_OUT` + 7 个 logits，UART 打印
- 不实现 DMA / 中断 driver；轮询 `STATUS[done]` 即可

如确实需要 C++（B4 启动前用户确认），改用 `main.cpp` + `extern "C"` 包装 BSP。

### B5 example_design 报告整合

- 把 B3 产物链入 A4 GitHub Pages
- 在 [README.md](../README.md) 加"Quick eval"段：3 行命令从零到 bitstream

---

## Track C — 提交 v2 遗留工件

不写新代码；只把已有改动按阶段拆 commit。

### C1 Stage 9 commit — NTU-Fi 跨数据集证据

文件清单：

- [python/datasets/ntu_fi.py](../python/datasets/ntu_fi.py)（新）
- [python/datasets/__init__.py](../python/datasets/__init__.py)（仅 NTU-Fi 行）
- [configs/ntu_fi_hw_tcn_csi.yaml](../configs/ntu_fi_hw_tcn_csi.yaml)
- [scripts/run_ntu_fi_hw_tcn_compare.ps1](../scripts/run_ntu_fi_hw_tcn_compare.ps1)
- [reports/accuracy/ntu_fi_hw_tcn_csi_fp32/](../reports/accuracy/ntu_fi_hw_tcn_csi_fp32/)
- [reports/quantization/ntu_fi_hw_tcn_csi_int8/](../reports/quantization/ntu_fi_hw_tcn_csi_int8/)
- [reports/comparison/ntu_fi_hw_tcn.md](../reports/comparison/ntu_fi_hw_tcn.md)

`__init__.py` 拆分：先回退 ESP32 那几行，commit Stage 9，再加回 ESP32 行做 C2。

### C2 Stage 12 W5 commit — ESP32 capture loader infrastructure

文件清单：

- [python/datasets/esp32_csi.py](../python/datasets/esp32_csi.py)
- [python/data_prep/csi_to_uthar.py](../python/data_prep/csi_to_uthar.py)
- [python/datasets/__init__.py](../python/datasets/__init__.py)（剩余 ESP32 行）

commit message 明确："Stage 12 W5 infrastructure for future Phase 6
cross-device retraining. Not used by Phase 4/5 evaluation path."

### C3 其他未 commit 工件 audit

`git status` 显示多个 untracked / modified 跨多个阶段：

- `reports/cdc/*` `reports/lint/*` `reports/implementation/power_routed.rpt`
  `reports/synthesis/_archive/*` `reports/synthesis/hw_tcn_csi_seq_cost_s25.*`
  `reports/synthesis/power.rpt` — 应在 Stage 4/6/7 已有 commit 之内，但
  branch state 不一致；逐个比对最近 commit 判断是否补 commit
- `data/UT_HAR_unknown/*` — Stage 10 产物，commit 09620ef 是否已包含？需确认
- `data/captured/*` — 仅 README，跟 C2 同 commit 或单独 commit
- `reports/multiseed/*` — Stage 8 commit 历史里是否完整？补全
- `reports/comparison/ut_har_multiseed_summary.*` modified — 是 Stage 8/9
  跑动态生成的产物，跟 Stage 9 commit 一起
- `tight_setup_hold_pins.txt` — 不明来源，先 `git diff` 看内容再决定

C3 一次性完成 audit，给出"补 N 个 commit"清单，不要散在 Track A 周次里。

---

## Track D — 明确不做

- ESP32 跨设备推理 / W6 `--csi_file` 入口（Phase 6）
- 新模型 / 新数据集（包括 WiFi 6 子载波适配、SignFi、Widar 等）
- QAT 二轮调优（commit b9f0ef2 已 close）
- ASIC tape-out / DFT / scan
- 多人 / 多目标 / unknown 类扩展（Stage 10 已 close）
- 100 MHz 时序冲刺（W7 决策已锁 50 MHz）

如果评估方在 pitch 后明确要求上面任一项，再开 v4 计划。

---

## 周次编排

| 周 | Track A | Track B | Track C |
|---|---|---|---|
| W1 (5/19-5/25) | A1 + A2 | — | C1 + C2 + C3 audit |
| W2 (5/26-6/1) | A3 + A4 + A5 | B1 决策 | C3 补 commit 完成 |
| W3 (6/2-6/8) | A4 收尾 | B2 + B3 | — |
| W4 (6/9-6/15) | — | B4 + B5 | — |

## 关键检查点

| 周末 | 检查项 |
|---|---|
| W1 | A1/A2 第一稿落地；v2 遗留 commit 全部入仓；`git status` 干净 |
| W2 | A3/A4/A5 完成；pitch 包可发外；B1 选板决策落字 |
| W3 | bitstream build 跑通；example_design report 落地 |
| W4 | 板上 hello-world 推理 PASS；README quick-eval 段可复现 |

## 决策点

- **B1（W2 前）**：PYNQ-Z2 vs Arty A7-35T。默认 PYNQ-Z2；若评估方明确说
  只看 Artix-7 35T 数据 → 回 Arty A7-35T。
- **A4（W2 中）**：GitHub Pages vs 直接 README + docs/ 自托管。若仓库
  未来要走私有评估流程（不公开 Pages）→ 跳过 jekyll，A4 改写 `docs/pitch_overview.md`
  一页 markdown。
- **B4（W4 启动前）**：固件用 C 还是 C++。默认 C，与 ESP32-S3 端区分；
  仅在评估方明确要求 C++ 时切换。

## 模型与思考深度建议

| 阶段 | 任务摘要 | 复杂度 | 模型 | 思考深度 | 理由 |
|---|---|---|---|---|---|
| A1 | AXI 寄存器映射文档 | 中 | Sonnet 4.6 | think | 必须严格对照 RTL；表格规整；偏离 = 客户集成失败 |
| A2 | Risk / limitation list | 中 | Sonnet 4.6 | think | 措辞影响 pitch 信誉；要诚实但不自贬 |
| A3 | Commercial summary | 中 | Sonnet 4.6 | think hard | 定位 + 竞品对照需要业务判断 |
| A4 | GitHub Pages 落地 | 低 | Haiku 4.5 | default | 套模板 |
| A5 | 文档复核 | 低 | Sonnet 4.6 | default | 对照 RTL 改不一致处 |
| B1 | 选板决策 | 低 | Sonnet 4.6 | default | 短文 |
| B2 | Vivado IPI tcl | 高 | Opus 4.7 | think hard | IPI 命令长且不容错；地址映射要前后一致 |
| B3 | bitstream 编排脚本 | 中 | Sonnet 4.6 | think | 包 wraper 已有流程；主要是路径与产物归集 |
| B4 | 最小固件 | 中 | Opus 4.7 | think | BSP / AXI 偏移 / 启动顺序易错 |
| B5 | 报告整合 | 低 | Haiku 4.5 | default | 链接 + readme 段 |
| C1-C3 | commit 拆分 | 低 | Sonnet 4.6 | default | 机械 `git add` + 编 commit message |

### 触发模板

```
读 docs/code_execution_plan_v3.md 的 "<Track X / 任务 Y>" 部分。
think，然后按里面的"新建/修改"清单依次开工。
A 类任务做完后让评估方角度自检：30 分钟读懂否？
B 类任务做完后跑一次 scripts/build_bitstream.ps1 验证产物落地。
```

## 成功判据

W4 末本计划闭环时，外部评估方应能：

1. 30 分钟内回答清楚 [commercial_ip_roadmap.md:209-216](commercial_ip_roadmap.md#L209-L216)
   六个问题（accuracy / 架构 / 资源 / 性能 / 接入 / 限制）
2. 用 [scripts/build_bitstream.ps1](../scripts/build_bitstream.ps1) 重现
   bitstream
3. 用 [README.md](../README.md) Quick eval 段在 PYNQ-Z2 上看到 hello-world
   推理输出
4. 在 [docs/risk_and_limitations.md](risk_and_limitations.md) 里找到
   "cross-device transfer 是客户任务" 的明确声明，不需要去翻 issue 或邮件
   确认

达成上述 4 条 → Phase 5 close，IP 进入 "early company evaluation 80%+" 状态。
