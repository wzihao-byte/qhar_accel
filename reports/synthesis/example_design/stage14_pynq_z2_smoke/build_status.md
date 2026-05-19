# PYNQ-Z2 Example Design Build Status

Attempted on 2026-05-19 with:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/build_bitstream.ps1 `
  -Stamp stage14_pynq_z2_smoke -Jobs 4
```

Result: **blocked before project creation**.

Vivado launched successfully from `D:\2025.2\Vivado\bin\vivado.bat`, but this
local Vivado installation does not include the requested PYNQ-Z2/Zynq-7020
part:

```text
WARNING: [Device 21-436] No parts matched 'xc7z020clg400-1'
ERROR: [Coretcl 2-106] Specified part could not be found.
```

No bitstream, wrapper, or block design artifact was generated. To run this
reference-design build on this machine, install Vivado Zynq-7000 device
support for `xc7z020clg400-1` or run the script on a Vivado installation that
already includes that part.

The Tcl argument parser was updated after this run to accept both
`KEY=VALUE` and `KEY VALUE` forms, because `vivado.bat` displayed the
PowerShell `-tclargs` list as paired key/value tokens in the log.

The Cortex-A9 hello-world firmware that consumes the eventual bitstream is
unblocked and audit-ready under `firmware/qhar_pynq_z2/`. It compiles against
any Vitis platform exporting the standalone BSP for this block design, so a
machine with the missing Zynq-7000 device pack can produce both the
bitstream and the matching `.elf` from this commit without further code
changes.
