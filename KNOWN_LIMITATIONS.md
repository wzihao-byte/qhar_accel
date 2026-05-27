# Known Limitations

Q-HAR-Accel Pro RC1 is an evaluation package. These limitations are part of
the product boundary and should be carried into customer-facing material.

1. Cross-device generalization is not guaranteed. CSI distributions vary by
   chipset, antenna, firmware, channel bandwidth, placement, and environment.
2. Cross-room generalization is not guaranteed. Target-domain data collection
   and calibration are expected for each customer deployment class.
3. Customer-domain data is not included in the $599 package.
4. Unknown/no-activity behavior needs additional target-domain evaluation.
5. False positives require long-duration testing and must be reported as
   event-level rates such as FP/hour or FP/day, not only closed-set accuracy.
6. The trusted FPGA baseline is 50 MHz COST profile on Artix-7 35T and
   Spartan-7 S25. The 100 MHz PERF profile is not timing-clean in RC1.
7. Production SDK, DMA driver, customer BSP, deployment monitoring, and
   lifecycle tooling are not included.
8. ESP32 live capture is reference infrastructure and may not run successfully
   in a new environment on the first attempt.
9. PPA and power numbers are FPGA evaluation evidence. ASIC/SoC power and
   timing must be re-estimated in the customer's flow.
10. FTO, patent, 802.11bf, medical, safety, and security certification work is
    not complete and is not included.
11. Medical, eldercare, security, or emergency-response deployment decisions
    remain customer responsibilities. RC1 is not a single source of alarm or
    diagnosis.
12. Customer data adaptation, custom retraining, platform integration, and
    production license work require a separate SOW.

See also `docs/risk_and_limitations.md` for the engineering rationale and
`docs/FAQ.md` for customer-facing short answers.
