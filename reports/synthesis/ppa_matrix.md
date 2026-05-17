# HWTcnCSI Stage 4 PPA Matrix

Generated from `reports/ppa_matrix/stage4_*` Vivado reports.

| tag | profile | part | top | clock_period_ns | LUT | FF | DSP | BRAM | synth_WNS | routed_WNS | synth_dynamic_mw | synth_static_mw | routed_dynamic_mw | routed_static_mw | routed_io_mw | routed_clock_mw | routed_clean | status | report_dir |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| stage4_cost_35t | COST | xc7a35tcpg236-1 | hw_tcn_csi_top_mc_seq_impl | 20 | 8003 | 2203 | 84 | 30 | 1.183 | 0.261 | 126.0 | 72.0 | 120.0 | 72.0 | 1.0 | 6.0 | yes | ok | reports\ppa_matrix\stage4_cost_35t |
| stage4_cost_s25 | COST | xc7s25csga225-1 | hw_tcn_csi_top_mc_seq_impl | 20 | 7942 | 2232 | 74 | 30 | 1.368 | 0.106 | 125.0 | 62.0 | N/A | N/A | N/A | N/A | yes | missing power_routed.rpt | reports\ppa_matrix\stage4_cost_s25 |
| stage4_perf_35t | PERF | xc7a35tcpg236-1 | hw_tcn_csi_top_mc_seq_impl | 10 | 8286 | 2203 | 84 | 30 | -8.817 | -9.826 | N/A | N/A | N/A | N/A | N/A | N/A | no | missing power.rpt; missing power_routed.rpt | reports\ppa_matrix\stage4_perf_35t |
| stage4_perf_s25 | PERF | xc7s25csga225-1 | hw_tcn_csi_top_mc_seq_impl | 10 | 8263 | 2232 | 74 | 30 | -8.632 | -9.537 | N/A | N/A | N/A | N/A | N/A | N/A | no | missing power.rpt; missing power_routed.rpt | reports\ppa_matrix\stage4_perf_s25 |
