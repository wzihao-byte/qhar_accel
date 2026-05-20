# Golden Vector Corpora

`perf_baseline/` is the Track B/B0 frozen PERF corpus. It contains 200
deterministic INT8 inputs, shared weights, layer-boundary intermediate
results, logits, and final class outputs for the `qhar_tiny_int8_top_mc`
PERF regression shape.

Regenerate it with:

```powershell
python -m python.export_test_vectors --baseline_golden --out_dir tests/golden/perf_baseline --num_samples 200
```

Validate the checked-in corpus with:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_baseline_golden_check.ps1
```

The full Icarus regression compiles `tb_qhar_tiny_int8_top_mc_golden.v` and
runs the same corpus against the PERF profile.
