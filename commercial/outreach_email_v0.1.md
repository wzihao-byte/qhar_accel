<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->

# V0.1 Outreach Email Draft

Subject: INT8 RTL evaluation path for WiFi CSI activity sensing

Hi `<Name>`,

I am building Q-HAR-Accel, a WiFi CSI HAR evaluation and integration kit that
turns CSI activity-sensing workloads into a reproducible INT8 RTL/IP path.

The current evaluation package includes:

- PyTorch to INT8 golden-vector flow
- Verilog RTL and AXI interface documentation
- Icarus regression entry points
- 50 MHz FPGA PPA evidence on Artix-7 and Spartan-7 cost profiles
- clear limitations around customer-domain data, false positives, and
  production licensing

It is not a universal WiFi sensing product and does not claim medical/security
certification or production-ready 100 MHz HWTcnCSI.

The useful next step is a short technical call to see whether your CSI format,
target activity taxonomy, negative/no-activity cases, and platform constraints
fit a paid evaluation or pilot.

Would you be open to a 30-minute technical review?

Best,
Zihao
