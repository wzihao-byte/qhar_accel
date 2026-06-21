# How to evaluate

This path is for an evaluator who wants to move from repository review to a
PYNQ-Z2 hello-world run. It assumes a machine with Vivado/Vitis and Zynq-7000
device support installed.

| Step | Goal | Command / action | Expected output |
| --- | --- | --- | --- |
| 1. clone | Get the exact package locally. | `git clone https://github.com/wzihao-byte/qhar_accel.git`<br>`cd qhar_accel` | Repository checkout with `docs/`, `rtl/`, `scripts/`, `tb/`, and `firmware/`. |
| 2. build_bitstream | Build the PYNQ-Z2 block design and bitstream. | `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/build_bitstream.ps1 -Stamp eval_pynq_z2 -Jobs 4` | `reports/synthesis/example_design/eval_pynq_z2/bitstream.bit`, `hardware.hwh`, `memory_map.json`, and Vivado reports. |
| 3. run firmware | Load weights/sample data, build the baremetal app, then run it over XSDB/UART. | `python firmware/qhar_pynq_z2/embed_weights.py --quant_dir reports/quantization/ut_har_hw_tcn_csi_int8 --vectors_dir tb/vectors/hw_tcn_csi --out firmware/qhar_pynq_z2/qhar_weights.c`<br>Build `firmware/qhar_pynq_z2/` against the exported Vitis standalone BSP, then run the XSDB sequence in `firmware/qhar_pynq_z2/README.md`. | UART prints `[qhar]` boot lines, loaded weight count, predicted class, and logits. Compare against `tb/vectors/hw_tcn_csi/logits_int8_sample_0.hex`. |

The current repository already includes the scripts and firmware source. A
successful hardware run still depends on the evaluator's local Vivado/Vitis
installation and board/device support; the local smoke attempt is documented in
`reports/synthesis/example_design/stage14_pynq_z2_smoke/build_status.md`.
