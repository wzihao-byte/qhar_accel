# Synthesis Summary

The latest full-size run targeted `qhar_tiny_int8_top_mc_synth`.
`synth_design` completed, but the run was intentionally stopped before formal
`report_utilization` and `report_timing_summary` files were produced because
the synthesis log already showed an infeasible LUT/FF footprint.

| top | LUT | FF | DSP | BRAM | WNS | target_clock_period_ns | estimated_fmax_mhz | status |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| qhar_tiny_int8_top_mc_synth | N/A | N/A | N/A | N/A | N/A | 10.0 | N/A | synth_design completed; formal reports stopped |

Evidence from `vivado_synth.log`:

| item | value |
| --- | ---: |
| elapsed synthesis time | 2:20:57 |
| peak memory MB | 17052 |
| top-level cell area | 1747513 |
| LUT primitives | 711248 |
| FF primitives | 723646 |
| DSP48E1 | 17 |
| MUXF7 + MUXF8 | 310730 |
