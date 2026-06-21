<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->

# Public Surface Audit

Last updated: 2026-05-27 JST

## Decision

Conditional Go for controlled technical outreach after PR #6 review. The
public-facing story is now an evaluation package story, not a universal WiFi
sensing product story.

## Audited Entry Points

| Surface | Status | Action |
| --- | --- | --- |
| `README.md` | Acceptable | Split licensing and RC1 quick eval are explicit. |
| `QUICKSTART.md` | Acceptable | Evaluation-only commands and boundaries are clear. |
| `PACKAGE_MANIFEST.md` | Acceptable | Included/excluded scope is listed. |
| `LICENSE_BOUNDARY.md` | Acceptable | MIT/commercial split is explicit. |
| `docs/datasheet.md` | Acceptable | Non-claims and 50 MHz boundary are explicit. |
| `docs/pages/index.md` | Needs review before Pages publish | Contains correct narrow framing, but should be republished only after PR #6 is merged. |
| `docs/pitch/` and `reports/pitch/` | Not uploaded in PR #6 | Generated pitch artifacts are ignored until manually reviewed. |
| `reports/pro_review/` | Not uploaded | External review screenshots/prompts stay local. |

## Claim Rules

Allowed public claims:

- WiFi CSI HAR INT8 RTL/IP evaluation package.
- 50 MHz COST profile routed-clean evidence on documented FPGA parts.
- INT8 benchmark evidence with stated dataset and benchmark boundaries.
- Icarus and Vivado reproduction scripts where local tools are installed.
- Customer-domain adaptation is a paid pilot path, not an included guarantee.

Disallowed public claims:

- universal pretrained WiFi sensing.
- operation across arbitrary routers, homes, users, or rooms without customer data.
- medical, eldercare, security, emergency-response, patent, FTO, or 802.11bf certification.
- HWTcnCSI production readiness at 100 MHz.
- ASIC signoff readiness.
- MIT coverage for commercial/private assets.

## Upload Boundary

Do not upload:

- customer data, customer weights, customer adapters, or customer reports
- signed agreements, private pricing negotiations, or named contact details
- private RTL wrappers, packaged commercial IP, or customer integration packages
- generated Pro review artifacts or handoff prompts
- generated pitch PDFs/HTML until manually reviewed

## Remaining V0.1 Public-Surface Work

- Confirm GitHub Pages is disabled or points only to reviewed V0.1/Phase 5 material.
- Review historical README sections before treating them as customer-facing.
- Keep PR #6 draft until final manual review of public pages and generated assets.
