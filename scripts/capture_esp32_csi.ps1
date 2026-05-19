# capture_esp32_csi.ps1
# -----------------------------------------------------------------------------
# Stream CSI samples from an ESP32 running the ESP32-CSI-Tool firmware over
# USB serial, append each frame to a timestamped CSV under data/captured/.
#
# Frame format expected on the wire (single-line "CSI_DATA" records produced by
# ESP32-CSI-Tool, fields are comma-separated):
#
#   CSI_DATA,<role>,<MAC>,<rssi>,<rate>,<sig_mode>,<mcs>,<bandwidth>,<smoothing>,
#     <not_sounding>,<aggregation>,<stbc>,<fec_coding>,<sgi>,<noise_floor>,
#     <ampdu_cnt>,<channel>,<secondary_channel>,<local_timestamp>,<ant>,
#     <sig_len>,<rx_state>,<real_time_set>,<real_timestamp>,<len>,"[i0 i1 ... iN]"
#
# We persist the raw line verbatim plus a host-side wall-clock timestamp; the
# downstream parser in python/datasets/esp32_csi.py (stage 12 follow-up) will
# do the bracketed payload tokenisation. Keeping host I/O dumb so reruns from
# the same CSV are deterministic.

param(
    [string]$Port = "COM5",
    [int]$BaudRate = 921600,
    [int]$DurationSec = 30,
    [string]$OutDir = "data/captured",
    [string]$Tag = "",
    [int]$PreviewNonCsiLines = 8
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

$AbsOutDir = Join-Path $RepoRoot $OutDir
New-Item -ItemType Directory -Force -Path $AbsOutDir | Out-Null

$Stamp = (Get-Date).ToString("yyyyMMdd_HHmmss")
$Suffix = if ($Tag -ne "") { "_${Tag}" } else { "" }
$OutFile = Join-Path $AbsOutDir "esp32_csi_${Stamp}${Suffix}.csv"
$MetaFile = [System.IO.Path]::ChangeExtension($OutFile, ".meta.json")

Write-Host "[capture_esp32_csi] Port=$Port BaudRate=$BaudRate Duration=${DurationSec}s"
Write-Host "[capture_esp32_csi] Out=$OutFile"

$Port = $Port.ToUpper()
$SerialPort = New-Object System.IO.Ports.SerialPort $Port,$BaudRate,([System.IO.Ports.Parity]::None),8,([System.IO.Ports.StopBits]::One)
$SerialPort.ReadTimeout = 2000
$SerialPort.NewLine = "`n"

try {
    $SerialPort.Open()
} catch {
    throw "Failed to open ${Port}: $($_.Exception.Message). Confirm the ESP32 is plugged in and not held open by another process."
}

# CSV header carries the host-side wall clock plus the raw ESP32 line.
"host_unix_ms,raw" | Set-Content -Path $OutFile -Encoding UTF8

$StartUtc = (Get-Date).ToUniversalTime()
$DeadlineUtc = $StartUtc.AddSeconds($DurationSec)
$FrameCount = 0
$DroppedCount = 0
$StatusCount = 0
$WaitingTrafficCount = 0
$NonCsiPreview = New-Object System.Collections.Generic.List[string]

try {
    while ((Get-Date).ToUniversalTime() -lt $DeadlineUtc) {
        try {
            $Line = $SerialPort.ReadLine()
        } catch [System.TimeoutException] {
            continue
        }
        if ($null -eq $Line) { continue }
        $Trimmed = $Line.Trim()
        if ($Trimmed -eq "") { continue }

        $CsiIndex = $Trimmed.IndexOf("CSI_DATA")
        if ($CsiIndex -lt 0) {
            $DroppedCount++
            if ($Trimmed.StartsWith("CSI_STATUS") -or $Trimmed.StartsWith("QHAR_CSI_STATUS")) { $StatusCount++ }
            if ($Trimmed.Contains("state=waiting_traffic")) { $WaitingTrafficCount++ }
            if ($NonCsiPreview.Count -lt $PreviewNonCsiLines) {
                $Preview = $Trimmed
                if ($Preview.Length -gt 180) {
                    $Preview = $Preview.Substring(0, 180)
                }
                $NonCsiPreview.Add($Preview) | Out-Null
            }
            continue
        }

        if ($CsiIndex -gt 0) {
            $Trimmed = $Trimmed.Substring($CsiIndex)
        }

        $UnixMs = [int64]((Get-Date).ToUniversalTime() - (Get-Date "1970-01-01Z").ToUniversalTime()).TotalMilliseconds
        $Escaped = $Trimmed.Replace('"','""')
        "$UnixMs,`"$Escaped`"" | Add-Content -Path $OutFile -Encoding UTF8
        $FrameCount++
    }
} finally {
    if ($SerialPort.IsOpen) { $SerialPort.Close() }
    $SerialPort.Dispose()
}

$EndUtc = (Get-Date).ToUniversalTime()
$DurationActual = ($EndUtc - $StartUtc).TotalSeconds

$Meta = [ordered]@{
    port                = $Port
    baud_rate           = $BaudRate
    requested_duration_sec = $DurationSec
    actual_duration_sec    = [math]::Round($DurationActual, 3)
    started_at_utc      = $StartUtc.ToString("o")
    ended_at_utc        = $EndUtc.ToString("o")
    output_csv          = $OutFile
    csi_data_lines      = $FrameCount
    dropped_non_csi_lines = $DroppedCount
    csi_status_lines    = $StatusCount
    waiting_traffic_lines = $WaitingTrafficCount
    non_csi_preview     = @($NonCsiPreview)
    tag                 = $Tag
}
($Meta | ConvertTo-Json -Depth 4) | Set-Content -Path $MetaFile -Encoding UTF8

Write-Host "[capture_esp32_csi] Captured $FrameCount CSI_DATA lines (dropped $DroppedCount non-CSI lines)."
Write-Host "[capture_esp32_csi] Meta: $MetaFile"

if ($FrameCount -eq 0) {
    if ($NonCsiPreview.Count -gt 0) {
        Write-Warning "Non-CSI preview:"
        foreach ($Preview in $NonCsiPreview) {
            Write-Warning "  $Preview"
        }
    }
    if ($WaitingTrafficCount -gt 0) {
        Write-Warning "ESP32 firmware reports state=waiting_traffic. The board is alive, but raw CSI_DATA is not being emitted. Start TX traffic on the same channel or flash/configure the raw ESP32-CSI-Tool receiver firmware."
    } elseif ($StatusCount -gt 0) {
        Write-Warning "CSI_STATUS lines were seen, but no raw CSI_DATA payloads. Confirm the firmware has raw CSI output enabled."
    } else {
        Write-Warning "No CSI_DATA frames were captured. Verify firmware role (TX/RX), selected COM port, and that the channel is active."
    }
    exit 2
}
