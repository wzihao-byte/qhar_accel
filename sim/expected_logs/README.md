# Expected Logs

This directory stores small human-readable expected log snippets for the RC1
self-service flow. Actual generated logs remain under `reports/rtl_compare/`,
`reports/synthesis/`, and `reports/ppa_matrix/`.

The Icarus wrapper should end with:

```text
[OK] Compiled RTL smoke testbenches
[OK] Loaded golden vectors for HWTcnCSI block smoke
[OK] No FAIL markers found in smoke logs
[PASS] Icarus smoke regression completed
```

The INT8 wrapper should end with:

```text
[PASS] INT8 golden evaluation completed.
```
