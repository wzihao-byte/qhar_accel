<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->

# Q-HAR-Accel License Boundary

Last updated: 2026-05-27 JST

## Summary

Q-HAR-Accel uses a split licensing model. Public reference materials may be
licensed under MIT where explicitly marked. Commercial evaluation,
customer-specific integration, production RTL/IP, private reports, optimized
weights, customer adapters, and paid support materials are not covered by MIT
unless a file explicitly says so.

This document controls interpretation when repository-level license display is
ambiguous.

## MIT-Covered Public Materials

The following may be MIT-licensed when marked with
`SPDX-License-Identifier: MIT` or located under a directory with an MIT
directory license:

- Public reference Python scripts
- Public training/evaluation utilities
- Public documentation under `docs/public/`
- Public demo scripts
- Public non-customer sample data or synthetic vectors
- Public CI helper scripts

MIT-covered files must retain copyright notices and the MIT license text.

## Commercial / Proprietary Materials

The following are not MIT-covered unless explicitly stated otherwise:

- Commercial RTL wrappers and production RTL/IP
- Vivado packaged IP, IP-XACT metadata, encrypted netlists, and customer-ready
  integration packages
- Customer dataset adapters and customer-specific preprocessing code
- Customer data, customer-derived weights, customer reports, and private
  golden vectors
- Production SDK, board support packages, DMA/driver integration deliverables
- Private PPA/power/timing reports created for a paid evaluation or customer
  platform
- NDA pitch deck, SOW, pricing sheets, FTO memos, DPA, and commercial
  contracts
- Any files marked `SPDX-License-Identifier: LicenseRef-QHAR-Commercial`

## Repository Layout Policy

| Path | Default license intent |
| --- | --- |
| `docs/public/` | MIT if marked |
| `docs/` outside `docs/public/` | Per-file SPDX or release manifest; evaluation docs are not automatically MIT |
| `python/` | Per-file SPDX; public reference may be MIT |
| `scripts/` | Per-file SPDX; public reproducibility helpers may be MIT |
| `rtl/reference/` | MIT only if explicitly marked |
| `rtl/` outside `rtl/reference/` | Commercial / evaluation by default unless explicitly marked |
| `rtl/commercial/` | Commercial / proprietary; do not publish publicly |
| `ip/` | Commercial / proprietary by default |
| `sdk/` | Commercial/pilot by default unless explicitly marked MIT |
| `commercial/` | Commercial / confidential by default |
| `release/qhar_accel_eval_v*/` | Governed by its manifest and evaluation license |
| `release/qhar_accel_pro_*/` | Governed by its manifest and evaluation license |
| `customer/` or customer-named paths | Customer confidential; do not publish publicly |

## Public Repo Rule

The public repository should contain only materials that can safely be
disclosed. Do not commit customer data, customer-specific weights, customer
adapters, private RTL wrappers, commercial packaged IP, or NDA-only documents
to the public MIT repository.

## Commercial Evaluation Package

A paid evaluation package may include private artifacts under a separate
evaluation license, including RTL/IP, scripts, vectors, reports, integration
support, and customer-domain adaptation work. Access may be time-limited and
redistribution may be prohibited by contract.

## Production License

Production rights, redistribution rights, support SLA, encrypted netlist/source
access, royalties, exclusivity, and field-of-use restrictions must be
negotiated in a separate commercial agreement.

## No Implied Rights

A file is not MIT-licensed merely because it appears near MIT-licensed files.
When in doubt, use the file-level SPDX identifier, directory license file,
release manifest, or signed agreement.

## Prior MIT Releases

If any prior version was distributed under MIT or another license, that prior
license continues to govern recipients' rights to that prior version. New
versions can use different license terms, but already-granted rights to prior
copies are not retroactively withdrawn.

## Legal Review Required

This document is an engineering and commercial planning boundary, not legal
advice. Attorney review is required before production IP licensing, FTO claims,
802.11bf-related claims, medical/security claims, or customer data processing
agreements.
