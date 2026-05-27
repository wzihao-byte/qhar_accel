<!-- SPDX-License-Identifier: LicenseRef-QHAR-Commercial -->

# Gate Review: Week 4 / Customer Data & False-Positive

Date: TBD
Owner: Zihao / Codex
Decision: Not started

## Evidence

- `docs/customer_data_protocol.md`
- `reports/customer_domain_eval_template.md`
- `reports/false_positive_budget.md`
- `scripts/compute_false_positive_budget.py`

## Passed Criteria

-

## Failed / Weak Criteria

- No customer-domain CSI dataset has been evaluated yet.
- Current false-positive budget report is a benchmark dry run, not a field
  result.
- Event-level latency cannot be computed until timestamp/event annotations are
  available.

## Open Blockers

- Customer CSI format and adapter.
- no-activity / unknown / transition samples from customer environment.
- SOW/DPA boundary for data ownership, retention, deletion, and derived
  weights.
- Customer acceptance thresholds for FP/hour, debounce, and latency.

## Required Fixes Before Next Gate

- Implement or document the customer dataset adapter.
- Run threshold sweep on customer negative/no-activity windows.
- Add event IDs or timestamps for latency and longest false alarm metrics.
- Export representative customer-domain golden vectors and rerun RTL
  regression.

## Next Review Date

TBD
