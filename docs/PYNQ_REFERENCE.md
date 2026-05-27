# PYNQ-Z2 Reference

The PYNQ-Z2 material is provided as a reference evaluation path. It is not a
production SDK or production driver stack.

Primary paths:

```text
scripts/build_block_design.tcl
scripts/build_bitstream.ps1
firmware/qhar_pynq_z2/
reports/synthesis/example_design/
```

## Purpose

The PYNQ-Z2 path demonstrates how the AXI-Lite control surface and AXI DMA
style stream loading can drive one HWTcnCSI inference loop. It is meant for
evaluation and bring-up evidence, not production deployment.

## Current Flow

1. Build the block design and bitstream with Vivado containing Zynq-7000 device
   support:

   ```powershell
   .\scripts\build_bitstream.ps1
   ```

2. Generate firmware blobs from INT8 artifacts:

   ```powershell
   python firmware/qhar_pynq_z2/embed_weights.py `
       --quant_dir reports/quantization/ut_har_hw_tcn_csi_int8 `
       --vectors_dir tb/vectors/hw_tcn_csi `
       --out firmware/qhar_pynq_z2/qhar_weights.c
   ```

3. Build the Cortex-A9 baremetal firmware as described in
   `firmware/qhar_pynq_z2/README.md`.

4. Program the board and run the ELF with XSDB.

## Not Included

- Production driver.
- Interrupt-driven or scatter-gather DMA stack.
- Dynamic buffer allocator.
- Live CSI ingestion.
- Customer BSP integration.
- Lifecycle monitoring or update flow.
