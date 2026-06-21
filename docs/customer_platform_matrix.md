<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->

# Customer Platform Matrix

Last updated: 2026-05-27 JST

| Platform | Current status | Supported claim | Remaining work |
| --- | --- | --- | --- |
| Windows laptop | Supported for self-service eval | Python/INT8/smoke/Icarus/Vivado wrappers where tools are installed | Installer polish |
| Icarus Verilog | Supported for RTL regression | Golden-vector and AXI-shell simulation entry points | Wider protocol stress |
| Artix-7 35T | 50 MHz routed-clean evidence | Evaluation PPA evidence | Customer constraints and board-specific integration |
| Spartan-7 S25 | 50 MHz routed-clean evidence | Evaluation PPA evidence | Customer constraints and board-specific integration |
| PYNQ-Z2 | Reference firmware path | Evaluation reference only | DMA/driver/BSP hardening |
| ESP32 CSI capture | Reference capture infrastructure | Data-capture reference only | Robust live demo and customer SOP |
| ASIC/SoC | Not supported as signoff | Architecture discussion only | STA/DFT/physical/legal/commercial work |

No platform entry should be interpreted as a production deployment commitment
without a separate signed agreement and customer-domain validation.
