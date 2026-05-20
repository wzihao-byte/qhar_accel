# data/captured

Host-side landing zone for raw CSI captures streamed from the ESP32-S3 over
USB serial. Files here are produced by `scripts/capture_esp32_csi.ps1` and
consumed by the parser at `python/datasets/esp32_csi.py` (stage 12 follow-up).

## File layout

```
esp32_csi_<YYYYMMDD_HHMMSS>[_<tag>].csv         # raw lines + host wall clock
esp32_csi_<YYYYMMDD_HHMMSS>[_<tag>].meta.json   # capture metadata
```

CSV columns:

| column | meaning |
| --- | --- |
| `host_unix_ms` | Host-side wall clock (UTC ms since epoch) when the line was read. |
| `raw` | Verbatim `CSI_DATA,...` line from the ESP32-S3, with quotes doubled per RFC 4180. |

The CSI payload (bracketed I/Q array) stays inside the `raw` cell. Downstream
parsing tokenises it on demand so the on-disk format remains lossless.

## ESP32-S3 firmware

The on-device backbone must be authored as a C++ project (ESP-IDF
`set(SRCS ... main.cpp)`), not C. Reasons:

- We use STL containers (`std::vector`, `std::span`) for CSI ring buffers.
- The serialiser will pull in template-heavy helpers for compile-time field
  layout checks against the host CSV schema below.
- Mixing C/C++ across the firmware boundary has been ruled out for this
  project — keep the whole backbone (`main/`, `components/csi_tap/`, etc.) in
  `.cpp` / `.hpp`.

Firmware emits one CSV-like line per CSI frame:

```
CSI_DATA,<role>,<MAC>,<rssi>,<rate>,<sig_mode>,<mcs>,<bandwidth>,<smoothing>,
<not_sounding>,<aggregation>,<stbc>,<fec_coding>,<sgi>,<noise_floor>,
<ampdu_cnt>,<channel>,<secondary_channel>,<local_timestamp>,<ant>,
<sig_len>,<rx_state>,<real_time_set>,<real_timestamp>,<len>,"[i0 i1 ... iN]"
```

Any line not prefixed with `CSI_DATA` is dropped by the host script and
counted in `dropped_non_csi_lines` of the meta JSON.

## Wiring / flashing checklist

1. Flash the C++ firmware (Sender role on one board, Receiver on the other) at
   the baud rate matching `-BaudRate` (default 921600).
2. Confirm both boards are on the same channel and bandwidth.
3. Plug the Receiver into the host PC; let Windows assign a COM port.
4. Pass that COM port to `-Port` (default `COM5`).

## Capture command

```powershell
powershell -ExecutionPolicy Bypass -File scripts/capture_esp32_csi.ps1 `
  -Port COM5 -BaudRate 921600 -DurationSec 30 -Tag walk
```

Successful runs exit 0 with at least one `CSI_DATA` line; zero captures exit 2
so the calling job fails loudly.
