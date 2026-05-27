<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->

# Timing Claim Boundary

Last updated: 2026-05-27 JST

## Decision

The V0.1 and RC1 timing claim is:

> HWTcnCSI COST profile has documented 50 MHz routed-clean FPGA evidence on the
> listed Artix-7 and Spartan-7 parts.

The V0.1 and RC1 timing non-claim is:

> HWTcnCSI is not offered as timing-closed production IP at 100 MHz.

## PR #4 / Packed4 Policy

Any packed4 or TinyCSIConvNet timing work, including PR #4-style evidence,
must be described as experimental timing evidence unless it is explicitly
rebased into the active HWTcnCSI mainline, routed clean, documented, and
validated by the same release gate.

Do not mix these categories:

| Category | May claim | Must not claim |
| --- | --- | --- |
| HWTcnCSI COST 50 MHz | Current sellable/evaluation timing envelope | Production SDK or ASIC readiness |
| HWTcnCSI PERF 100 MHz | Optimization target and blocker evidence | Timing-closed production IP |
| TinyCSIConvNet / packed4 experiments | Engineering evidence for possible future optimization | Active HWTcnCSI production closure |

## Customer-Facing Wording

Use:

- "50 MHz COST profile routed-clean evidence"
- "100 MHz remains an optimization track"
- "higher clocks require a separate timing-closure project"
- "ASIC/SoC estimates require customer flow and signoff work"

Avoid:

- "100 MHz production IP"
- "timing-closed HWTcnCSI at 100 MHz"
- wording that implies ASIC signoff readiness
- "drop-in production accelerator"

## Required Evidence Before Upgrading The Claim

- fresh Vivado run with fixed version, part, constraints, and clock
- WNS >= 0 and TNS = 0 after implementation
- stable resource and power methodology
- updated PPA table and blocker-path explanation
- Icarus regression unchanged or revalidated
- gate review entry under `reports/gates/`
