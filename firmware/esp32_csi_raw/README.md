# QHAR ESP32-S3 Raw CSI Firmware

This ESP-IDF project provides the Stage 12 board firmware expected by
`scripts/capture_esp32_csi.ps1`.

- RX build: starts a SoftAP and prints raw `CSI_DATA,...,"[iq]"` lines over USB
  serial for every CSI callback.
- TX build: joins the RX SoftAP and sends UDP packets at a fixed interval so the
  RX board has Wi-Fi traffic to measure.

Default link settings:

- SSID: `QHAR_CSI`
- Password: open network
- Channel: `6`
- UDP port: `3333`
- TX interval: `20 ms`

Build examples from the repo root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/build_esp32_csi_firmware.ps1 -Role rx
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/build_esp32_csi_firmware.ps1 -Role tx
```

Flash examples:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/flash_esp32_csi_firmware.ps1 -Role rx -Port COM13
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/flash_esp32_csi_firmware.ps1 -Role tx -Port COM14
```
