# Q-HAR-Accel Pro 599 RC1 Release Manifest

This release directory is a pointer manifest for the self-service RC1 package.
The actual source, RTL, vectors, reports, and documents remain in their normal
repository locations.

Read in this order:

1. `QUICKSTART.md`
2. `PACKAGE_MANIFEST.md`
3. `KNOWN_LIMITATIONS.md`
4. `LICENSE`
5. `LICENSE.md`
6. `LICENSE_BOUNDARY.md`
7. `LICENSE_MATRIX.md`
8. `COMMERCIAL_EVALUATION_LICENSE.md`
9. `docs/STATUS_599_GAP_REPORT.md`
10. `docs/RELEASE_CHECKLIST_599.md`

Validation commands:

```powershell
python scripts/check_env.py
python scripts/run_qhar_pro_smoke.py
.\scripts\run_int8_eval.ps1
.\scripts\run_icarus_regression.ps1
.\scripts\run_vivado_artix7_50mhz.ps1
.\scripts\run_vivado_spartan7_50mhz.ps1
```

RC1 claims only the current evaluation scope. It does not claim production
readiness, 100 MHz timing closure, customer-domain generalization, production
SDK support, medical/security certification, or patent/FTO clearance.

License boundary: MIT applies only to files explicitly marked by SPDX,
directory notice, or manifest. Commercial RTL/IP, customer-specific adapters,
optimized weights, private reports, SDK/integration deliverables, and paid
evaluation artifacts are not covered by MIT unless a file or signed agreement
explicitly says so.
