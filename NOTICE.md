# Notices

Q-HAR-Accel copyright notices, third-party notices, and attribution
requirements should be maintained here.

MIT-covered files must retain the MIT copyright and permission notice.

Commercial files may include separate copyright and confidentiality notices and
are governed by `LICENSE_BOUNDARY.md` and the applicable signed agreement.

Q-HAR-Accel Pro RC1 uses third-party tools and libraries for evaluation. Each
third-party component remains under its own upstream license.

## Python Dependencies

Declared in `requirements.txt`:

| Package | Use |
| --- | --- |
| `torch` | PyTorch model training, evaluation, INT8 golden execution. |
| `numpy` | Array handling, vector export, firmware blob generation. |
| `pyyaml` | YAML configuration parsing. |
| `scikit-learn` | Metrics and evaluation helpers. |
| `matplotlib` | Report figures and replay demo rendering. |
| `pytest` | Python test support where used. |

## External EDA And Firmware Tools

| Tool | Use | License source |
| --- | --- | --- |
| Icarus Verilog (`iverilog`, `vvp`) | RTL simulation | Upstream Icarus Verilog project. |
| AMD/Xilinx Vivado | FPGA synthesis, implementation, reports | AMD/Xilinx tool license. |
| ESP-IDF | ESP32 reference capture firmware | Espressif toolchain and component licenses. |
| Vitis / Xilinx embedded toolchain | PYNQ-Z2 reference firmware build | AMD/Xilinx tool license. |

## Repository License

See `LICENSE`, `LICENSE.md`, `LICENSE_BOUNDARY.md`, and
`LICENSE_MATRIX.md`. Preserve this file and all path-level license or
attribution notices when distributing evaluation material under a written
agreement.
