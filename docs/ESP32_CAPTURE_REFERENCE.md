# ESP32 Capture Reference

The ESP32 CSI material is reference capture infrastructure. It is not a
production capture SDK and RC1 does not guarantee live demo success in a new
customer site.

Primary paths:

```text
firmware/esp32_csi_raw/
scripts/build_esp32_csi_firmware.ps1
scripts/flash_esp32_csi_firmware.ps1
scripts/capture_esp32_csi.ps1
python/datasets/esp32_csi.py
python/data_prep/csi_to_uthar.py
```

## Recommended Evaluation Policy

Use recorded replay for demos and live ESP32 capture as a reference path:

```powershell
python scripts/run_recorded_replay.py
```

Live capture depends on:

- ESP32 board revision and firmware;
- channel and traffic conditions;
- antenna placement;
- room geometry;
- distance to subject;
- timestamp and label discipline;
- RF interference.

## Capture Metadata To Record

Every capture should record:

- device model and firmware commit;
- room and approximate dimensions;
- AP/channel/bandwidth;
- subject distance and orientation;
- activity label and start/stop time;
- empty-room and non-target movement periods;
- date/time and environment notes.

Data conversion into model input currently targets `[90, 250]` windows. A
customer hardware format may need a separate adapter and retraining.
