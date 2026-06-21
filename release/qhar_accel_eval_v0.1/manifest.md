<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->

# Q-HAR-Accel Evaluation v0.1 Manifest

Status: clean evaluation baseline draft
Last updated: 2026-05-27 JST

## Purpose

This release manifest defines the minimum customer-readable evaluation
baseline for Q-HAR-Accel. It is an RTL/IP evaluation package boundary, not a
production SDK, turnkey WiFi sensing product, medical/security system, or ASIC
signoff package.

## Included Evaluation Materials

- Public project overview and quick evaluation instructions
- INT8 model evaluation and golden-vector reproduction scripts
- RTL simulation entry points and expected pass/fail summaries
- AXI interface documentation and register/stream format notes
- 50 MHz FPGA PPA evidence for supported Artix-7/Spartan-7 cost profiles
- Known limitations and risk boundary documents
- Licensing overview, license boundary, notice, and third-party dependency
  notice summary

## Excluded Materials

- Production SDK, production driver stack, support SLA, or board support
  package
- Customer data, customer-derived reports, customer-specific adapters, and
  customer-specific weights
- Commercial RTL wrappers, production RTL/IP, packaged IP-XACT deliverables,
  encrypted netlists, and private customer integration packages
- Medical, safety, security, emergency-response, patent, FTO, or 802.11bf
  certification claims
- Any commitment that HWTcnCSI is production-ready at 100 MHz

## License Boundary

This package is governed by:

- `LICENSE`
- `LICENSE.md`
- `LICENSE_BOUNDARY.md`
- `LICENSE_MATRIX.md`
- `COMMERCIAL_EVALUATION_LICENSE.md` or a later signed evaluation agreement

MIT-covered files are only those explicitly marked by SPDX, directory notice,
or release manifest. Commercial evaluation and customer-specific materials are
not covered by MIT unless explicitly stated.

## Reproducibility Entry Points

See `repro_commands.md` in this directory for the canonical v0.1 command list.

## Known Limits

See `known_limits.md` in this directory and the root `KNOWN_LIMITATIONS.md`.
