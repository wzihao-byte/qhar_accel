<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->

# Gate Review: Week 2 / V0.1 Baseline

Date: 2026-05-27 JST
Owner: Zihao / Codex
Decision: Conditional Go

## Evidence

- `qhar_accel_final_product_improvement_plan.md`
- `docs/datasheet.md`
- `release/qhar_accel_eval_v0.1/manifest.md`
- `LICENSE_BOUNDARY.md`
- `PACKAGE_MANIFEST.md`
- `KNOWN_LIMITATIONS.md`
- `docs/STATUS_599_GAP_REPORT.md`
- `reports/synthesis/ppa_matrix.md`

## Passed Criteria

- Product is framed as WiFi CSI HAR INT8 RTL/IP evaluation package.
- 50 MHz Artix-7/Spartan-7 cost-profile evidence is the main timing claim.
- 100 MHz HWTcnCSI is excluded from production commitments.
- Split licensing boundary exists.
- Customer data and customer-derived assets are excluded from public upload.
- Smoke and environment checks pass locally.

## Failed / Weak Criteria

- GitHub CLI is not installed, so draft PR creation is blocked.
- Actual customer target list is intentionally not committed.
- V0.2 false-positive budget flow is still skeleton-only.
- Production SDK, packaged IP, and DMA/driver flow remain future work.

## Open Blockers

- Confirm GitHub authentication or install `gh` for PR workflow.
- Legal review for commercial evaluation terms.
- Decide whether GitHub remote is private enough for protected commercial
  planning drafts.

## Required Fixes Before Next Gate

- Add real customer target list in private CRM or private ignored file.
- Complete false-positive budget report template.
- Decide PR #4 / timing evidence narrative.
- Verify public GitHub Pages does not expose outdated or overclaiming material.

## Next Review Date

2026-06-03 JST
