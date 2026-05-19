# Reference Board Decision

Phase 14 reference-design work will default to **PYNQ-Z2**.

## Decision

Use PYNQ-Z2 for the first downloadable reference example design, while keeping
the Phase 4 PPA evidence anchored to the measured Artix-7 35T and Spartan-7
S25 Vivado runs.

## Rationale

| Board | Pros | Cons | Decision |
| --- | --- | --- | --- |
| PYNQ-Z2 | Zynq PS, familiar ARM-side firmware path, lower evaluator setup friction | Not the same part as the 35T PPA evidence | Default |
| Arty A7-35T | Matches the 35T part family used in Phase 4 evidence | MicroBlaze flow adds setup friction for external evaluators | Fallback if evaluator requires 35T-only demo |
| Arty A7-100T | More common headroom for demos | Makes the design look less cost-constrained than the Phase 4 package | Not first choice |

The goal of the reference design is to reduce evaluation friction: one command
should produce a bitstream and a minimal firmware image that can run a
hello-world inference. PPA claims remain separate and should cite the existing
35T/S25 reports instead of the PYNQ-Z2 board.

## Implementation Defaults

- AXI4-Lite control window: `0x4000_0000`.
- PL clock target: 50 MHz.
- IP block: `rtl/hw_tcn_csi_top_axi.v`.
- Firmware language for the FPGA-side hello-world remains C unless an
  evaluator specifically asks for C++.

## Reopen Criteria

Revisit this decision only if an evaluator explicitly requires an Artix-7 35T
board demo or rejects Zynq/PYNQ as non-representative of their integration
environment.
