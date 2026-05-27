<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->

# Gate Review: Week 2 / V0.1 Baseline

Date: 2026-05-27 JST
Owner: Zihao / Codex
Decision: Conditional Go for controlled outreach

## Evidence

- `qhar_accel_final_product_improvement_plan.md`
- `docs/datasheet.md`
- `release/qhar_accel_eval_v0.1/manifest.md`
- `LICENSE_BOUNDARY.md`
- `PACKAGE_MANIFEST.md`
- `KNOWN_LIMITATIONS.md`
- `docs/STATUS_599_GAP_REPORT.md`
- `reports/synthesis/ppa_matrix.md`
- `docs/public_surface_audit.md`
- `docs/timing_claim_boundary.md`
- `reports/false_positive_budget.md`
- `reports/customer_domain_eval_template.md`
- Draft PR #6: `https://github.com/wzihao-byte/qhar_accel/pull/6`

## Passed Criteria

- Product is framed as WiFi CSI HAR INT8 RTL/IP evaluation package.
- 50 MHz Artix-7/Spartan-7 cost-profile evidence is the main timing claim.
- 100 MHz HWTcnCSI is excluded from production commitments.
- Split licensing boundary exists.
- Customer data and customer-derived assets are excluded from public upload.
- Smoke and environment checks pass locally.
- Public-surface audit now documents allowed claims, non-claims, and upload
  exclusions.
- PR #4 / packed4 / 100 MHz timing evidence boundary is documented.
- V0.2 false-positive budget tooling and report template now exist.

## Failed / Weak Criteria

- PR #6 is still draft and not merged.
- Actual customer target list is intentionally not committed.
- V0.2 false-positive budget flow has a benchmark dry run, but not a
  customer-domain dataset result.
- Production SDK, packaged IP, and DMA/driver flow remain future work.

## Open Blockers

- Merge or explicitly keep PR #6 as draft after manual review.
- Legal review for commercial evaluation terms.
- Verify GitHub Pages is disabled or points only to reviewed V0.1/Phase 5
  material.
- Store real customer target list outside the public repository.

## Required Fixes Before Next Gate

- Add real customer target list in private CRM or private ignored file.
- Replace benchmark false-positive dry run with customer-domain pilot data when
  available.
- Verify public GitHub Pages does not expose outdated or overclaiming material.
- Start Week 4 data/false-positive gate with customer adapter and target-domain
  evaluation template.

## Next Review Date

2026-06-03 JST
