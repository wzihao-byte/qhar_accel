# Synthesis Summary

Values are read from Vivado utilization and timing reports under
`reports/synthesis/`. `N/A` means the corresponding field could not be
parsed; `status` describes whether reports were missing or malformed.

| top | LUT | FF | DSP | BRAM | WNS | target_clock_period_ns | estimated_fmax_mhz | status |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| qhar_tiny_int8_top_mc_impl | 4224 | 6461 | 15 | 11.5 | -5.727 | 10.0 | 63.585 | ok |
