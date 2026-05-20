"""ESP32-CSI-Tool recording loader.

Parses one CSV produced by :file:`scripts/capture_esp32_csi.ps1` into a
``[num_subcarriers, num_frames]`` amplitude array, plus the per-frame host
timestamps and a small set of side fields (RSSI, channel, etc.). Each row of
the input CSV has two columns:

* ``host_unix_ms`` — host wall clock when the line was received.
* ``raw`` — the verbatim ``CSI_DATA,...`` line emitted by the ESP32-S3 firmware,
  RFC-4180 quote-doubled.

Wire format of the ``raw`` cell follows the ESP32-CSI-Tool convention:

::

    CSI_DATA,<role>,<MAC>,<rssi>,<rate>,<sig_mode>,<mcs>,<bandwidth>,
    <smoothing>,<not_sounding>,<aggregation>,<stbc>,<fec_coding>,<sgi>,
    <noise_floor>,<ampdu_cnt>,<channel>,<secondary_channel>,
    <local_timestamp>,<ant>,<sig_len>,<rx_state>,<real_time_set>,
    <real_timestamp>,<len>,"[i0 i1 ... iN]"

The bracketed payload is space-separated signed bytes. ESP-IDF emits one CSI
frame as interleaved (imag, real) pairs per subcarrier, so ``len`` is twice the
number of subcarriers. Amplitude is reconstructed as ``sqrt(real^2 + imag^2)``
in float32, matching the UT-HAR / NTU-Fi convention of amplitude-only inputs.

The loader is split-agnostic: a capture is an unlabelled stream of frames, not
a train/val/test set. Use it from inference or replay code; classification
training stays on UT-HAR / NTU-Fi.
"""

from __future__ import annotations

import csv
from dataclasses import dataclass, field
from pathlib import Path
from typing import Iterator, Sequence

import numpy as np


# Field positions inside the CSI_DATA line, prior to the bracketed payload.
# The list mirrors the ESP32-CSI-Tool ordering documented in the capture
# script. We keep indices explicit so a future firmware tweak that adds or
# removes a column is loud rather than silent.
_FIELD_INDEX: dict[str, int] = {
    "tag": 0,
    "role": 1,
    "mac": 2,
    "rssi": 3,
    "rate": 4,
    "sig_mode": 5,
    "mcs": 6,
    "bandwidth": 7,
    "smoothing": 8,
    "not_sounding": 9,
    "aggregation": 10,
    "stbc": 11,
    "fec_coding": 12,
    "sgi": 13,
    "noise_floor": 14,
    "ampdu_cnt": 15,
    "channel": 16,
    "secondary_channel": 17,
    "local_timestamp": 18,
    "ant": 19,
    "sig_len": 20,
    "rx_state": 21,
    "real_time_set": 22,
    "real_timestamp": 23,
    "len": 24,
}

_PAYLOAD_FIELD_INDEX = 25


@dataclass
class ESP32CSIFrame:
    """One CSI frame parsed from a captured CSV row."""

    host_unix_ms: int
    rssi: int
    rate: int
    channel: int
    bandwidth: int
    local_timestamp: int
    sig_len: int
    payload_len: int
    iq: np.ndarray  # int8, shape (num_subcarriers, 2) -> (imag, real)


@dataclass
class ESP32CSIRecording:
    """A parsed capture session.

    Attributes
    ----------
    amplitude :
        ``[C, T]`` float32 amplitude array (``sqrt(real^2 + imag^2)`` per
        subcarrier, per frame). ``C`` is the number of subcarriers reported by
        the firmware; ``T`` is the number of CSI frames in the capture.
    host_unix_ms :
        ``[T]`` int64 array of host wall-clock timestamps (UTC ms).
    rssi :
        ``[T]`` int16 array of per-frame RSSI values, for downstream sanity
        plots.
    num_subcarriers :
        ``C`` for convenience.
    frames :
        The underlying :class:`ESP32CSIFrame` records, kept for callers that
        want richer metadata (e.g. replay demos that show RSSI / channel).
    """

    amplitude: np.ndarray
    host_unix_ms: np.ndarray
    rssi: np.ndarray
    num_subcarriers: int
    frames: list[ESP32CSIFrame] = field(default_factory=list)

    def __len__(self) -> int:
        return int(self.amplitude.shape[1])

    def sliding_windows(
        self,
        window: int,
        stride: int = 1,
    ) -> Iterator[tuple[int, np.ndarray]]:
        """Yield ``(start_frame_idx, [C, window])`` crops left-to-right."""

        if window <= 0:
            raise ValueError(f"window must be positive, got {window}.")
        if stride <= 0:
            raise ValueError(f"stride must be positive, got {stride}.")

        total_frames = self.amplitude.shape[1]
        if window > total_frames:
            return
        last_start = total_frames - window
        for start in range(0, last_start + 1, stride):
            yield start, self.amplitude[:, start : start + window]


def parse_esp32_csi_line(raw: str) -> ESP32CSIFrame | None:
    """Parse a single ``CSI_DATA,...`` line into a frame.

    Returns ``None`` if the line is empty, malformed, or carries a zero-length
    payload — callers should skip these rather than abort the whole capture.
    """

    if not raw:
        return None
    stripped = raw.strip()
    if not stripped.startswith("CSI_DATA"):
        return None

    open_bracket = stripped.find("[")
    close_bracket = stripped.rfind("]")
    if open_bracket == -1 or close_bracket == -1 or close_bracket <= open_bracket:
        return None

    head = stripped[:open_bracket].rstrip(",").rstrip()
    payload_str = stripped[open_bracket + 1 : close_bracket]

    fields = head.split(",")
    if len(fields) < _PAYLOAD_FIELD_INDEX:
        return None

    try:
        rssi = int(fields[_FIELD_INDEX["rssi"]])
        rate = int(fields[_FIELD_INDEX["rate"]])
        channel = int(fields[_FIELD_INDEX["channel"]])
        bandwidth = int(fields[_FIELD_INDEX["bandwidth"]])
        local_timestamp = int(fields[_FIELD_INDEX["local_timestamp"]])
        sig_len = int(fields[_FIELD_INDEX["sig_len"]])
        payload_len = int(fields[_FIELD_INDEX["len"]])
    except (ValueError, IndexError):
        return None

    tokens = payload_str.split()
    if len(tokens) == 0 or len(tokens) % 2 != 0:
        # ESP-IDF guarantees an even count (imag/real pairs); odd → corrupt frame.
        return None
    if payload_len != 0 and payload_len != len(tokens):
        # `len` is the declared byte count; mismatch means a truncated line
        # (which can happen on serial drops at 921600).
        return None

    try:
        iq_flat = np.fromiter(
            (int(token) for token in tokens),
            dtype=np.int8,
            count=len(tokens),
        )
    except ValueError:
        return None

    iq = iq_flat.reshape(-1, 2)  # (num_subcarriers, [imag, real])

    return ESP32CSIFrame(
        host_unix_ms=0,
        rssi=rssi,
        rate=rate,
        channel=channel,
        bandwidth=bandwidth,
        local_timestamp=local_timestamp,
        sig_len=sig_len,
        payload_len=len(tokens),
        iq=iq,
    )


def load_esp32_csi_csv(
    csv_path: str | Path,
    expected_subcarriers: int | None = None,
) -> ESP32CSIRecording:
    """Parse a captured CSV into an :class:`ESP32CSIRecording`.

    Frames whose subcarrier count differs from the first-seen frame (or from
    ``expected_subcarriers`` when provided) are dropped. This keeps the output
    array rectangular without silently mixing different firmware modes
    (HT20 vs HT40 emit different ``len``).
    """

    path = Path(csv_path).expanduser()
    if not path.is_file():
        raise FileNotFoundError(f"ESP32 CSI capture not found: {path}")

    frames: list[ESP32CSIFrame] = []
    locked_subcarriers = expected_subcarriers

    with path.open("r", encoding="utf-8-sig", newline="") as fh:
        reader = csv.DictReader(fh)
        required = {"host_unix_ms", "raw"}
        if reader.fieldnames is None or not required.issubset(set(reader.fieldnames)):
            raise ValueError(
                f"{path}: expected CSV with columns {sorted(required)}, "
                f"got {reader.fieldnames!r}."
            )

        for row in reader:
            raw = row.get("raw") or ""
            try:
                host_ms = int(row.get("host_unix_ms") or 0)
            except ValueError:
                continue

            frame = parse_esp32_csi_line(raw)
            if frame is None:
                continue
            frame.host_unix_ms = host_ms

            subcarriers = int(frame.iq.shape[0])
            if locked_subcarriers is None:
                locked_subcarriers = subcarriers
            elif subcarriers != locked_subcarriers:
                # Mixed-mode frame; skip so the [C, T] tensor stays rectangular.
                continue
            frames.append(frame)

    if not frames:
        raise ValueError(
            f"{path}: no valid CSI_DATA frames parsed. Confirm the capture "
            f"contains non-empty bracketed payloads."
        )

    num_subcarriers = int(locked_subcarriers or 0)
    amplitude, host_ms_arr, rssi_arr = _stack_frames(frames, num_subcarriers)
    return ESP32CSIRecording(
        amplitude=amplitude,
        host_unix_ms=host_ms_arr,
        rssi=rssi_arr,
        num_subcarriers=num_subcarriers,
        frames=frames,
    )


def _stack_frames(
    frames: Sequence[ESP32CSIFrame],
    num_subcarriers: int,
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    iq_stack = np.stack([frame.iq for frame in frames], axis=0).astype(np.float32)
    # iq_stack shape: [T, C, 2] with last axis (imag, real).
    imag = iq_stack[..., 0]
    real = iq_stack[..., 1]
    amplitude_tc = np.sqrt(real * real + imag * imag).astype(np.float32)
    amplitude = np.ascontiguousarray(amplitude_tc.T)  # [C, T]

    host_ms = np.asarray([frame.host_unix_ms for frame in frames], dtype=np.int64)
    rssi = np.asarray([frame.rssi for frame in frames], dtype=np.int16)
    assert amplitude.shape == (num_subcarriers, len(frames))
    return amplitude, host_ms, rssi


__all__ = [
    "ESP32CSIFrame",
    "ESP32CSIRecording",
    "load_esp32_csi_csv",
    "parse_esp32_csi_line",
]
