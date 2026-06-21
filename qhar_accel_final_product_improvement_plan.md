# Q-HAR-Accel 直通最终版产品改进计划

生成日期：2026-05-26（JST）
最后更新：2026-05-27（JST）
当前计划状态：Active execution draft（git baseline pending）
当前最高优先级：V0.1 Clean Evaluation Baseline
关联报告：`qhar_accel_sale_pitch_report.md`
目标：把当前 **WiFi CSI HAR INT8 RTL/IP evaluation package** 推进为可销售、可试点、可授权、可进入客户产品路线的最终版商业产品。

## 1. 最终版产品定义

最终版不应定义成“通用 WiFi 行为识别模型”或“医疗/安防成品”。最合理的最终版产品是：

**Q-HAR-Accel Production Evaluation & Integration Kit**

一句话定义：

> 面向 WiFi CSI activity sensing 的可重训练 INT8 RTL/IP + SDK + 数据适配 + 验证/PPA 证据包，帮助 WiFi sensing 公司、芯片厂、路由器/ISP 和 edge-AI 平台把 CSI-HAR 从研究模型推进到可集成、可评估、可授权的本地推理 IP。

最终版产品必须包含 6 个交付层：

| 层级 | 最终交付 |
| --- | --- |
| Model/Data | target-domain 数据采集 SOP、customer adapter、FP32 baseline、PTQ/QAT、unknown/no-activity、false-positive budget |
| RTL/IP | HWTcnCSI INT8 core、AXI4-Lite/AXI4-Stream wrapper、IP-XACT/Vivado packaged IP、runtime-loadable weights |
| SDK/Firmware | C/Python host API、AXI-DMA reference、PYNQ-Z2 demo、driver skeleton、batch inference API |
| Verification | PyTorch INT8 vs RTL bit-exact、AXI backpressure/reset/stall/random regression、coverage matrix、golden vectors |
| PPA/Power | Artix-7/Spartan-7 routed reports、Fmax/timing closure、power methodology、resource/power/Fmax credibility pack |
| Commercial | evaluation license、pilot SOW、commercial license boundary、FTO checklist、NDA deck、pricing sheet |

## 2. 当前差距

当前项目已经有强硬件化证据链，但还不是最终版产品。

| 维度 | 当前状态 | 最终版差距 |
| --- | --- | --- |
| 定位 | evaluation package 已成立 | 需要产品化成可授权 integration kit |
| 数据/模型 | UT-HAR、NTU-Fi 指标强；INT8 路径可复现 | 缺客户域数据流程、unknown/no-activity、长期 false-positive 指标 |
| RTL | HWTcnCSI core、AXI wrapper、Icarus regression 已有 | 缺完整 packaged IP、协议异常覆盖、客户级导入流程 |
| 时序 | 50 MHz COST profile routed-clean | 100 MHz HWTcnCSI 主线未闭环，需最高稳定 Fmax 和关键路径解释 |
| SDK | PYNQ-Z2 firmware/reference path 已有 | 缺 production-facing SDK、DMA/API、driver skeleton、系统级 demo |
| PPA/Power | Vivado PPA matrix 已有 | 缺 power methodology、版本/器件/约束统一的 credibility pack |
| Live Demo | ESP32 capture infrastructure 已有 | 缺可重复 live + recorded fallback demo |
| 商业 | MIT repo 和 pitch report 已有 | 缺 license boundary、pilot SOW、报价页、FTO 初筛、NDA 材料分级 |

## 3. 产品路线

### V0.1：Clean Evaluation Baseline（0-2 周）

目标：冻结一个可信、不会过度承诺的 baseline，能发给技术客户做初筛。

必须完成：

1. 公开入口只展示最新 Phase 5 evidence，下线或更新 `gh-pages` 旧内容。
2. 把 PR #4 标注为 experimental timing evidence，或合并后清楚区分 packed4/Tiny path 与主线 HWTcnCSI。
3. 冻结主线承诺：50 MHz COST profile routed-clean；100 MHz 只列为 optimization track。
4. 新增 `docs/datasheet.md`：功能、接口、输入格式、资源、时钟、准确率、限制。
5. 新增 `release/qhar_accel_eval_v0.1/manifest.md`：客户能拿到什么、不能承诺什么。
6. 新增 `LICENSE_BOUNDARY.md`：MIT reference 与 commercial add-on 边界。
7. 准备 NDA 版 8-10 页 pitch deck 和 paid evaluation 报价页。

V0.1 验收标准：

| 指标 | 验收 |
| --- | --- |
| 外部叙事 | 不再出现 universal model、medical certified、100 MHz production IP 等过度说法 |
| 分支/页面 | 只保留清楚的主线和 active evidence；客户不会看到旧页面旧数值 |
| 技术资料 | datasheet、manifest、risk、license boundary 可直接发给客户 |
| 商业动作 | 能发出第一批 10-15 封 targeted outreach |

### V0.2：Customer-Domain Data & False-Positive Package（2-4 周）

目标：把最大技术风险从“泛化不清楚”变成“有客户域验证方法”。

必须完成：

1. 新增 `docs/customer_data_protocol.md`：设备、房间、距离、姿态、人数、空房、干扰、日期 split。
2. 新增 customer dataset adapter template，支持客户 CSI 格式映射到 `[C,T]` 或当前 `[1,90,250]` window。
3. 建立 unknown/no-activity/transition 类配置。
4. 增加 threshold sweep、open-set score、滑窗投票、event-level debounce。
5. 输出 `reports/false_positive_budget.md`，同时报告 FP/min、FP/hour、平均报警延迟、连续误报段数。

V0.2 验收标准：

| 指标 | 验收 |
| --- | --- |
| 客户域流程 | 客户给一批 CSI 后，能按 SOP 完成 train/eval/PTQ/vector export |
| 负类评估 | 不只报告 closed-set accuracy，必须有 unknown/no-activity 和 false-positive 指标 |
| Pitch 说法 | 能诚实说“我们不承诺开箱即用，但有客户域适配和误报预算流程” |

### V0.3：Packaged RTL/IP & Verification Package（4-6 周）

目标：让 RTL 从研究代码变成客户 EDA 团队能导入、能验证、能评估的 IP 包。

必须完成：

1. 做 Vivado packaged IP 和 IP-XACT metadata。
2. 补 AXI4-Lite register map、AXI4-Stream 输入/权重/输出时序图。
3. 提供 example block design。
4. 增加 AXI BFM testbench。
5. 扩展 Icarus regression：reset、backpressure、stall、AXIS 断流、饱和、边界长度、random cfg order、soft reset mid-transfer。
6. 输出 `reports/verification_coverage.md` 和 customer-readable PASS summary。

V0.3 验收标准：

| 指标 | 验收 |
| --- | --- |
| IP 导入 | Vivado 能一键导入 packaged IP 和 example block design |
| 协议覆盖 | reset/backpressure/stall/异常 cfg 不是空白 |
| bit-exact | PyTorch INT8 vs RTL 关键 case 100% pass |
| 客户可读 | 非 RTL 作者能看懂 PASS/FAIL 和 mismatch 定位 |

### V0.4：SDK / DMA / Board Demo（6-8 周）

目标：客户不只看到 RTL 仿真，而是看到软件如何把 CSI tensor 推进硬件并读出 logits/class。

必须完成：

1. C host API：load_weights、load_input、start、poll_done、read_logits、read_class。
2. Python host wrapper：用于 quick eval 和 demo script。
3. AXI-DMA reference flow：buffer format、alignment、batch inference API。
4. PYNQ-Z2 端到端 demo：weight load -> input DMA -> inference -> logits/class print。
5. ESP32 live capture + recorded fallback demo：现场失败时也能用 recorded CSI 复现链路。
6. `docs/integration_guide.md`：clock/reset、DMA、register、driver、known failure modes。

V0.4 验收标准：

| 指标 | 验收 |
| --- | --- |
| 软件闭环 | 一条命令完成 input -> inference -> logits/class |
| Demo 可重复 | recorded fallback 100% 可复现，live demo 10 分钟内可跑通 |
| 集成资料 | 客户 FAE/firmware 工程师能按 guide 复现 |

### V0.5：Timing / PPA / Power Credibility Pack（8-10 周）

目标：让 PPA 数字可审计，100 MHz 风险有工程闭环或明确边界。

必须完成：

1. 固定 Vivado 版本、part、约束、clock、开关率假设。
2. 对 Artix-7、Spartan-7 输出统一 PPA matrix：LUT、FF、BRAM、DSP、Fmax、WNS、TNS、power。
3. 100 MHz timing closure 专项：pipeline 切分、BRAM/DSP 约束、requant path、关键路径解释。
4. 如果 100 MHz 未达成，输出最高稳定 Fmax，不许写成 production promise。
5. 输出 `reports/power_methodology.md`：estimate/routed/measured 区分。
6. 准备 ASIC/SoC portability note：哪些是 FPGA-specific，哪些可迁移。

V0.5 验收标准：

| 指标 | 验收 |
| --- | --- |
| 50 MHz | 主线 HWTcnCSI 50 MHz COST profile clean 可复现 |
| 100 MHz | 要么 WNS >= 0/TNS = 0，要么给出最高稳定 Fmax 和阻塞路径 |
| Power | 每个 power 数字都有条件、版本、开关率说明 |
| Pitch | 不混淆 FPGA routed evidence 与 ASIC signoff |

### V0.6：Commercial Pilot Package（10-12 周）

目标：把技术资产变成可以收费的 4-8 周 paid evaluation / pilot 包。

必须完成：

1. Evaluation license：repo access、使用边界、禁止再分发、到期机制。
2. Pilot SOW：客户数据采集、重训练、INT8 指标、RTL regression、FP budget、PPA/integration report、付款里程碑。
3. Data Processing Appendix：客户数据归属、保留期限、删除机制、是否允许样本进入报告。
4. FTO/802.11bf 初筛 memo：不能宣传的边界、需要律师确认的 claim。
5. Pricing sheet：Evaluation USD 15k-50k；Pilot USD 50k-150k；Custom integration USD 75k-200k NRE；Production license 另谈。
6. NDA materials tiering：public teaser、NDA deck、paid package、private customer repo。

V0.6 验收标准：

| 指标 | 验收 |
| --- | --- |
| 可报价 | 有清楚三档商业包和价格区间 |
| 可签约 | NDA、evaluation license、SOW、DPA 初稿齐全 |
| 可保护 | 私有 RTL、客户数据、权重、wrapper 不进入公开 MIT repo |
| 可转化 | 能把 15 分钟 technical call 推进到 paid evaluation ask |

## 4. 最终版 V1.0 Release Gate

只有同时满足下面条件，才可以称为最终版产品。

| Gate | 必须满足 |
| --- | --- |
| Product Gate | 有清晰产品名、datasheet、manifest、integration guide、demo guide、license boundary |
| Data Gate | 有 customer-domain SOP、unknown/no-activity、false-positive budget、target-domain eval template |
| RTL Gate | Packaged IP 可导入；AXI register/stream 文档完整；runtime-loadable weights 可复现 |
| Verification Gate | bit-exact regression + protocol stress regression + customer-readable PASS summary |
| SDK Gate | C/Python host API + DMA reference + PYNQ demo + recorded fallback demo |
| PPA Gate | 50 MHz clean 可复现；100 MHz 结果诚实；PPA/power methodology 完整 |
| Legal Gate | MIT/commercial boundary、NDA、SOW、DPA、FTO 初筛齐全 |
| Sales Gate | 有 10-15 家目标客户清单、outreach email、deck、pricing sheet、pilot ask |

V1.0 仍然不能承诺：

1. 不能承诺 universal pretrained WiFi sensing。
2. 不能承诺医疗认证、跌倒检测合规或生命安全报警。
3. 不能承诺 ASIC signoff。
4. 不能在未闭环前承诺 100 MHz HWTcnCSI production IP。
5. 不能把客户数据、客户权重、客户 wrapper 放进公开 MIT repo。

## 5. 执行控制计划（Execution Control Layer）

本计划从 2026-05-27 起按“路线图 + 执行台账 + Gate Review”方式维护。任何任务只有在对应输出文件、命令结果、截图、报告或客户动作可验证时，才允许标记为 Done。

### 5.1 状态字段定义

| 字段 | 取值 / 说明 |
| --- | --- |
| Priority | P0 = 立即阻塞商业化；P1 = 1-2 周内必须补齐；P2 = 2-6 周内增强转化率 |
| Owner | Zihao / Codex / Legal TBD / Customer TBD / External Advisor TBD |
| Status | Not started / In progress / Blocked / Done / Deferred |
| Start | 实际开始日期，JST |
| Due | 明确截止日期，JST |
| Output | 具体文件、目录、命令、报告或销售材料 |
| Acceptance Evidence | 可审计证据路径，不接受“已完成”这种主观描述 |
| Dependency | 依赖分支、PR、客户数据、硬件、工具链、法律审查等 |
| Gate | Product / Data / RTL / Verification / SDK / PPA / Legal / Sales |

### 5.2 当前执行原则

1. **先 V0.1，后 V0.2-V0.6**：当前第一目标不是继续扩写路线，而是冻结可发给技术客户的 Clean Evaluation Baseline。
2. **50 MHz 是当前主线承诺，100 MHz 是 optimization track**：未闭环前不得写成 HWTcnCSI production promise。
3. **公开材料只允许讲 evaluation package**：不得承诺 universal pretrained WiFi sensing、medical/fall-detection certification、ASIC signoff、或跨设备开箱即用。
4. **所有客户域能力都必须以 paid pilot 表述**：客户 CSI 数据、negative cases、target hardware constraints 是进入 pilot 的前提。
5. **商业材料与技术材料同步发布**：datasheet、manifest、license boundary、pricing sheet、outreach list 必须成套出现。

### 5.3 Week 0-2 V0.1 执行台账

| Priority | Task | Owner | Status | Due | Output | Acceptance Evidence | Dependency | Gate |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| P0 | Commit 当前两个计划/报告文件，建立基线 diff | Zihao | Not started | 2026-05-27 | git commit | `git log --oneline -1`、`git status` clean | 当前两个 md 文件 | Product |
| P0 | 清理或下线 `gh-pages` 旧页面 | Zihao/Codex | Not started | 2026-05-28 | updated Pages config / disabled Pages | 客户公开入口只显示 Phase 5 / V0.1 evidence，无旧数值 | GitHub Pages access | Product |
| P0 | 处理 PR #4 叙事边界 | Zihao/Codex | Not started | 2026-05-28 | PR #4 decision note | 明确写入：PR #4 是 experimental packed4/Tiny timing evidence，不是 HWTcnCSI mainline 100 MHz production closure | PR #4 | PPA |
| P0 | 冻结 V0.1 可承诺 baseline | Zihao/Codex | Not started | 2026-05-29 | `release/qhar_accel_eval_v0.1/manifest.md` | manifest 明确 included / excluded / known limits / reproducibility commands | main branch evidence | Product |
| P0 | 新增一页客户可读 datasheet | Codex | Not started | 2026-05-29 | `docs/datasheet.md` | 包含 product scope、input format、model、INT8、AXI、PPA、limits、non-claims | manifest baseline | Product |
| P0 | 新增 MIT/commercial 授权边界 | Codex | Not started | 2026-05-30 | `LICENSE_BOUNDARY.md` | 明确 public MIT reference、private add-ons、customer adapters、weights、support、production wrapper 边界 | legal review later | Legal |
| P0 | 新增商业材料分级 | Codex | Not started | 2026-05-30 | `commercial/material_tiers.md` | public teaser / NDA deck / paid package / private customer repo / production license 分级清楚 | `LICENSE_BOUNDARY.md` | Legal/Sales |
| P0 | 新增报价页 | Codex | Not started | 2026-05-31 | `commercial/pricing_sheet.md` | Evaluation / Pilot / Custom NRE / Production license 四档价格和交付边界清楚 | product scope | Sales |
| P0 | 新增第一批 10-15 家客户 outreach 台账 | Zihao/Codex | Not started | 2026-05-31 | `commercial/outreach_targets_v0.1.md` | 每家公司有 segment、target role、fit reason、status、next action | pitch report target list | Sales |
| P0 | 新增 paid evaluation 邮件和 call script | Codex | Not started | 2026-06-01 | `commercial/outreach_email_v0.1.md`、`commercial/customer_call_script_v0.1.md` | 邮件结尾 ask 固定为 customer CSI + platform constraints + paid evaluation | pricing sheet | Sales |
| P1 | 新增 customer data protocol skeleton | Codex | Not started | 2026-06-02 | `docs/customer_data_protocol.md` | 写清 CSI format、negative cases、split、privacy、pilot KPI | V0.2 detailed work later | Data |
| P1 | 新增 customer platform matrix | Codex | Not started | 2026-06-02 | `docs/customer_platform_matrix.md` | PYNQ-Z2、Artix-7、Spartan-7、ESP32 capture、future Lattice/Efinix 状态清楚 | existing reports | Product |
| P1 | 新增 V0.1 gate review | Zihao | Not started | 2026-06-03 | `reports/gates/week02_v0.1_baseline_gate.md` | Decision = Go / Conditional Go / No-Go；列 evidence 和 blockers | all V0.1 docs | Product/Sales |

### 5.4 V0.1 Gate Review 标准

V0.1 只有满足以下条件，才能进入对外 outreach：

| Gate | Go 条件 | No-Go 条件 |
| --- | --- | --- |
| Product | `docs/datasheet.md` 和 `manifest.md` 可直接发给技术客户 | 产品仍被描述成通用 WiFi sensing 成品 |
| Evidence | 50 MHz COST profile、UT-HAR/NTU-Fi、INT8/RTL 证据边界清楚 | 100 MHz 被写成主线 production promise |
| Public Surface | README / Pages / public docs 无旧数值、旧 story、医疗/安防过度 claim | 客户可能看到冲突叙事 |
| Legal | `LICENSE_BOUNDARY.md`、`material_tiers.md` 初版存在 | MIT 与商业资产边界不清 |
| Sales | 有 10-15 家目标客户清单、邮件模板、pricing sheet、pilot ask | 只能泛泛说“找公司合作” |
| Data | `customer_data_protocol.md` skeleton 存在 | 第一通 call 说不清需要客户提供什么 CSI 数据 |

### 5.5 Gate Review 文件命名

所有 Gate Review 统一放入 `reports/gates/`：

| Gate | 文件 |
| --- | --- |
| Week 2 / V0.1 baseline | `reports/gates/week02_v0.1_baseline_gate.md` |
| Week 4 / data & FP | `reports/gates/week04_data_fp_gate.md` |
| Week 6 / IP & verification | `reports/gates/week06_ip_verification_gate.md` |
| Week 8 / SDK & demo | `reports/gates/week08_sdk_demo_gate.md` |
| Week 10 / timing & PPA | `reports/gates/week10_timing_ppa_gate.md` |
| Week 12 / sales | `reports/gates/week12_sales_gate.md` |

每个 Gate Review 文件必须使用以下模板：

```markdown
# Gate Review: <Gate Name>

Date:
Owner:
Decision: Go / Conditional Go / No-Go / Pivot

## Evidence
-

## Passed Criteria
-

## Failed / Weak Criteria
-

## Open Blockers
-

## Required Fixes Before Next Gate
-

## Next Review Date
-
```

### 5.6 文件命名与目录规则

| 目录 | 用途 |
| --- | --- |
| `docs/` | 客户可读技术文档、公开或 NDA 技术说明 |
| `reports/` | 实验报告、PPA、verification、gate evidence |
| `reports/gates/` | Stop/Go gate review 记录 |
| `commercial/` | 报价、SOW、NDA material tier、outreach、sales pipeline |
| `release/` | 固定版本 evaluation package manifest、checksums、known limits |
| `ip/` | Vivado packaged IP、IP-XACT、example block design |
| `sdk/` | C/Python host API、batch inference API |
| `firmware/` | board-specific demo、PYNQ-Z2、DMA reference |
| `tb/` | testbench、AXI BFM、regression |
| `configs/` | model/data/quantization/no-activity 配置 |

### 5.7 当前禁止性表述

在 V0.1-V0.6 未全部完成前，所有 public / NDA / sales 材料禁止使用以下表述：

1. “universal WiFi sensing model”
2. “works out-of-the-box across routers / homes / users”
3. “medical-grade fall detection”
4. “security alarm replacement”
5. “100 MHz HWTcnCSI production IP”
6. “ASIC signoff-ready”
7. “patent-clean / 802.11bf certified”
8. “customer data can be used freely”
9. “MIT license covers all commercial/private assets”
10. “production SDK complete”

允许使用的替代表述：

> Q-HAR-Accel is a retrainable INT8 RTL/IP evaluation and integration package for WiFi CSI activity sensing. Current evidence supports a reproducible PyTorch-to-INT8-to-RTL path, bit-exact regression, documented AXI interfaces, and FPGA PPA evidence. Customer deployment requires target-domain CSI data, negative-case calibration, and a paid evaluation / pilot.

## 6. Workstream 执行计划

### A. Data / ML

| Priority | Task | Owner | Status | Due | Output | Acceptance Evidence | Dependency | Gate |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| P0 | customer data protocol | Codex | Not started | 2026-06-02 | `docs/customer_data_protocol.md` | 包含设备、房间、距离、姿态、人数、空房、干扰、day/user/room split、negative cases、privacy、pilot KPI | none | Data |
| P0 | customer adapter template | Codex | Not started | 2026-06-07 | `python/customer_adapter_template.py` | 能把示例客户 CSI 映射到 `[C,T]` 或 `[1,90,250]`，并输出 train/eval manifest | customer protocol | Data |
| P0 | unknown/no-activity configs | Codex | Not started | 2026-06-10 | `configs/no_activity_real.yaml` | 包含 no-activity、unknown、transition 类和 threshold 配置 | negative corpus definition | Data |
| P0 | false-positive budget | Codex | Not started | 2026-06-14 | `reports/false_positive_budget.md` | 同时报告 FP/min、FP/hour、平均报警延迟、连续误报段数 | eval script | Data |
| P1 | QAT/fine-tune recipe | Codex | Not started | 2026-06-18 | `docs/customer_retrain_ptq_qat.md` | 客户域 retrain -> PTQ/QAT -> vector export 路径可复现 | adapter template | Data |
| P1 | target-domain evaluation template | Codex | Not started | 2026-06-18 | `reports/customer_domain_eval_template.md` | 包含 accuracy、macro-F1、per-class recall、confusion matrix、FP budget | customer protocol | Data |

### B. RTL / IP

| Priority | Task | Owner | Status | Due | Output | Acceptance Evidence | Dependency | Gate |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| P0 | Vivado packaged IP | Codex | Not started | 2026-06-24 | `ip/qhar_accel/` | Vivado 可导入 packaged IP，无手工 patch | RTL source stable | RTL |
| P0 | IP-XACT metadata | Codex | Not started | 2026-06-24 | `ip/component.xml` | component.xml 与端口、寄存器、AXI interface 一致 | packaged IP | RTL |
| P0 | AXI register map | Codex | Not started | 2026-06-20 | `docs/register_map.md` | 包含 address、field、reset value、R/W、side effects | AXI wrapper | RTL |
| P0 | AXI stream timing | Codex | Not started | 2026-06-20 | `docs/axi_stream_protocol.md` | input/weight/output stream sequence 和 backpressure 行为清楚 | AXI wrapper | RTL |
| P1 | example block design | Codex | Not started | 2026-06-28 | `examples/pynq_z2_block_design/` | Vivado block design 可打开、可连接 AXI/DMA | packaged IP | RTL |
| P1 | 100 MHz optimization track | Codex | Not started | 2026-07-08 | `reports/timing_closure_plan.md` | WNS/TNS 或最高稳定 Fmax + blocker path；不得写入主线承诺 | PR #4 policy | PPA |

### C. Verification

| Priority | Task | Owner | Status | Due | Output | Acceptance Evidence | Dependency | Gate |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| P0 | AXI BFM stress tests | Codex | Not started | 2026-06-26 | `tb/axi/` | backpressure、stall、AXIS 断流、非法 cfg、soft reset case 可运行 | AXI protocol docs | Verification |
| P0 | reset/backpressure/stall/random regression | Codex | Not started | 2026-06-27 | updated regression scripts | CI/customer script 输出 PASS/FAIL summary | AXI BFM | Verification |
| P0 | coverage matrix | Codex | Not started | 2026-06-28 | `reports/verification_coverage.md` | 覆盖 primitive/block/top/AXI/protocol/error cases | regression complete | Verification |
| P1 | customer-readable PASS summary | Codex | Not started | 2026-06-28 | `reports/ci_pass_summary.md` | 非 RTL 作者能看懂 pass/fail/mismatch 定位 | coverage matrix | Verification |
| P1 | mismatch debug guide | Codex | Not started | 2026-07-01 | `docs/debug_mismatch.md` | 包含 PyTorch INT8 vs RTL mismatch 定位流程 | golden vectors | Verification |

### D. SDK / Demo

| Priority | Task | Owner | Status | Due | Output | Acceptance Evidence | Dependency | Gate |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| P0 | C host API | Codex | Not started | 2026-07-05 | `sdk/c/` | `load_weights/load_input/start/poll_done/read_logits/read_class` API stub + demo | register map | SDK |
| P0 | Python wrapper | Codex | Not started | 2026-07-05 | `sdk/python/` | 一条 Python command 可运行 replay inference path | C API / sim path | SDK |
| P0 | AXI-DMA reference | Codex | Not started | 2026-07-08 | `firmware/qhar_pynq_z2/dma_demo/` | buffer format、alignment、batch inference flow 文档和 demo | packaged IP | SDK |
| P0 | live + recorded fallback demo | Codex/Zihao | Not started | 2026-07-12 | `reports/demo/live_capture_manifest.md` | recorded fallback 100% 可复现；live demo 有日志和故障清单 | ESP32 capture | SDK |
| P1 | integration guide | Codex | Not started | 2026-07-12 | `docs/integration_guide.md` | FAE/firmware 工程师可按 guide 复现 clock/reset/DMA/register path | SDK demo | SDK |

### E. Commercial / Legal

| Priority | Task | Owner | Status | Due | Output | Acceptance Evidence | Dependency | Gate |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| P0 | license boundary | Codex | Not started | 2026-05-30 | `LICENSE_BOUNDARY.md` | MIT reference 与 commercial add-on 边界清楚 | none | Legal |
| P0 | paid evaluation SOW | Codex | Not started | 2026-06-07 | `commercial/pilot_sow_template.md` | 包含数据采集、重训练、RTL regression、FP budget、PPA report、付款里程碑 | pricing sheet | Sales/Legal |
| P0 | pricing sheet | Codex | Not started | 2026-05-31 | `commercial/pricing_sheet.md` | Evaluation / Pilot / Custom NRE / Production license 四档清楚 | product scope | Sales |
| P0 | NDA material tiering | Codex | Not started | 2026-05-30 | `commercial/material_tiers.md` | public teaser / NDA deck / paid package / private customer repo 分级 | license boundary | Legal |
| P0 | outreach targets | Zihao/Codex | Not started | 2026-05-31 | `commercial/outreach_targets_v0.1.md` | 至少 10-15 家，含 target role、status、next action | pitch report | Sales |
| P1 | FTO/802.11bf initial memo | Legal TBD/Codex | Not started | 2026-07-15 | `commercial/fto_80211bf_initial_memo.md` | 明确不能宣传的 claim，需要律师确认项 | legal advisor | Legal |
| P1 | data processing appendix | Legal TBD/Codex | Not started | 2026-06-15 | `commercial/data_processing_appendix.md` | 客户数据归属、保留期限、删除机制、访问控制 | SOW | Legal |

## 7. 12 周执行顺序

| 周期 | 主目标 | 完成条件 |
| --- | --- | --- |
| Week 1 | 清理公开展示与产品边界 | Pages、manifest、datasheet、license boundary 初版 |
| Week 2 | 锁定可销售 baseline | 50 MHz/PPA/accuracy/limits 全部可审计 |
| Week 3 | 客户数据协议和负类评估 | customer SOP、adapter、false-positive budget 初版 |
| Week 4 | unknown/no-activity 和 target-domain eval | 能跑客户域模板评估 |
| Week 5 | Packaged IP | Vivado packaged IP + register map + AXI timing |
| Week 6 | Verification expansion | reset/backpressure/random regression 和 coverage matrix |
| Week 7 | SDK/DMA | C/Python API + DMA reference |
| Week 8 | Demo | PYNQ + ESP32 live/recorded fallback demo |
| Week 9 | PPA/power | credibility pack + power methodology |
| Week 10 | 100 MHz track | clean closure 或最高稳定 Fmax + blocker report |
| Week 11 | Commercial package | SOW、DPA、pricing、NDA deck、FTO 初筛 |
| Week 12 | Customer pilot launch | 1-2 家 paid evaluation/pilot 进入立项 |

## 8. 最终版产品的销售形态

| 版本 | 客户 | 内容 | 收费 |
| --- | --- | --- | --- |
| Evaluation License | sensing 公司、芯片厂、FPGA 平台初筛 | repo access、docs、RTL、scripts、2-4 次技术会议 | USD 15k-50k |
| Pilot / Custom IP | 有目标 CSI 数据和平台约束的客户 | retrain/PTQ/QAT、vectors、RTL regression、false-positive budget、PPA/integration report | USD 50k-150k |
| Custom Integration NRE | 芯片厂、router/ISP、FPGA 平台 | SDK/DMA/driver、packaged IP、board demo、platform porting | USD 75k-200k+ |
| Production IP License | 成熟客户 | commercial RTL、support SLA、bugfix、model update、optional encrypted netlist | annual license + royalty |
| Acquisition / Strategic Transfer | WiFi sensing 公司或芯片厂 | full technical asset + roadmap + support transition | 另行谈判 |

## 9. Stop/Go 决策点

| 时间 | Go 条件 | Stop / Pivot 条件 |
| --- | --- | --- |
| Week 2 | baseline 清楚、报告可信、客户材料可发 | 页面/分支/数值混乱，无法安全发给客户 |
| Week 4 | false-positive 评估可跑，客户数据流程清楚 | 只能报 closed-set accuracy，无法解释误报 |
| Week 6 | Packaged IP 和 verification 扩展跑通 | AXI/IP 仍然像研究代码，客户难以导入 |
| Week 8 | SDK/DMA/demo 可复现 | 只能离线仿真，无法展示系统闭环 |
| Week 10 | 100 MHz 有 clean 结果或清楚 blocker | 继续把 100 MHz 混入主线承诺 |
| Week 12 | 至少有 1 家愿意进入 paid evaluation | outreach 只得到免费试用要求或无数据客户 |

Gate review evidence 必须写入 `reports/gates/`，对应文件如下：

| 时间 | Gate review 文件 |
| --- | --- |
| Week 2 | `reports/gates/week02_v0.1_baseline_gate.md` |
| Week 4 | `reports/gates/week04_data_fp_gate.md` |
| Week 6 | `reports/gates/week06_ip_verification_gate.md` |
| Week 8 | `reports/gates/week08_sdk_demo_gate.md` |
| Week 10 | `reports/gates/week10_timing_ppa_gate.md` |
| Week 12 | `reports/gates/week12_sales_gate.md` |

## 10. 最终版 Pitch 主线

最终版 pitch 应该只围绕一条主线：

> Q-HAR-Accel is not a universal WiFi sensing product. It is a production-facing evaluation and integration kit for turning customer CSI activity sensing workloads into retrainable INT8 RTL/IP, with documented AXI interfaces, bit-exact verification, FPGA PPA evidence, SDK/demo support, and a paid pilot path to customer-domain validation.

中文：

> Q-HAR-Accel 不是通用 WiFi sensing 成品，而是把客户 CSI 活动识别 workload 做成可重训练 INT8 RTL/IP 的产品化评估与集成包：有 AXI 接口、bit-exact 验证、FPGA PPA、SDK/demo 和客户域 paid pilot 路线。

## 11. 最短成功路径

最短路径不是先做完整量产产品，而是按下面顺序拿到商业验证：

1. **先做可信 evaluation package**：客户愿意认真看。
2. **再做 customer-domain data path**：客户相信它能适配自己的数据。
3. **再做 packaged IP + SDK/demo**：客户工程团队能导入和跑通。
4. **再做 paid pilot**：客户用钱验证需求。
5. **最后谈 production license 或 acquisition**：用 pilot 结果而不是口头愿景定价。

只要 V0.1-V0.6 严格完成，Q-HAR-Accel 就可以从“好看的研究/评估仓库”变成“可卖、可试点、可授权的最终版产品包”。
