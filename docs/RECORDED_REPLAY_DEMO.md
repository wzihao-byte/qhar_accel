# Recorded Replay Demo

The recorded replay path is the fallback demo for RC1:

```text
recorded CSI or test-set sample tensor -> preprocessing -> INT8 golden inference -> output class timeline
```

Run without live ESP32 capture:

```powershell
python scripts/run_recorded_replay.py
```

This calls `python.demo.replay_demo` and, by default, builds a synthetic stream
by concatenating benchmark test samples. If a permitted recorded CSI CSV is
available, pass it explicitly:

```powershell
python scripts/run_recorded_replay.py --csi_file demo_data/example_csi.csv
```

Expected output is a GIF under `reports/demo/`.

RC1 does not include customer live data. Do not commit customer CSI captures
unless the data ownership and redistribution rights are documented in writing.
