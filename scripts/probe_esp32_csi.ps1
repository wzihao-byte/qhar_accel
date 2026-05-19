param(
    [string[]]$Port = @(),
    [int]$BaudRate = 921600,
    [int]$DurationSec = 2,
    [int]$PreviewLines = 3,
    [switch]$Json
)

$ErrorActionPreference = "Stop"

if ($Port.Count -eq 0) {
    $Port = [System.IO.Ports.SerialPort]::GetPortNames() | Sort-Object
}

$Rows = @()
foreach ($PortName in $Port) {
    $PortName = $PortName.ToUpper()
    $SerialPort = New-Object System.IO.Ports.SerialPort $PortName,$BaudRate,([System.IO.Ports.Parity]::None),8,([System.IO.Ports.StopBits]::One)
    $SerialPort.ReadTimeout = 250
    $SerialPort.NewLine = "`n"

    $CsiCount = 0
    $OtherCount = 0
    $StatusCount = 0
    $WaitingTrafficCount = 0
    $Preview = New-Object System.Collections.Generic.List[string]
    $OpenError = $null

    try {
        $SerialPort.Open()
        $Deadline = (Get-Date).AddSeconds($DurationSec)
        while ((Get-Date) -lt $Deadline) {
            try {
                $Line = $SerialPort.ReadLine()
            } catch [System.TimeoutException] {
                continue
            }
            if ($null -eq $Line) { continue }
            $Trimmed = $Line.Trim()
            if ($Trimmed -eq "") { continue }

            if ($Trimmed.Contains("CSI_DATA")) {
                $CsiCount++
            } else {
                $OtherCount++
                if ($Trimmed.StartsWith("CSI_STATUS") -or $Trimmed.StartsWith("QHAR_CSI_STATUS")) { $StatusCount++ }
                if ($Trimmed.Contains("state=waiting_traffic")) { $WaitingTrafficCount++ }
                if ($Preview.Count -lt $PreviewLines) {
                    if ($Trimmed.Length -gt 180) {
                        $Trimmed = $Trimmed.Substring(0, 180)
                    }
                    $Preview.Add($Trimmed) | Out-Null
                }
            }
        }
    } catch {
        $OpenError = $_.Exception.Message
    } finally {
        if ($SerialPort.IsOpen) { $SerialPort.Close() }
        $SerialPort.Dispose()
    }

    $Diagnosis = "no_data"
    if ($OpenError) {
        $Diagnosis = "open_failed"
    } elseif ($CsiCount -gt 0) {
        $Diagnosis = "csi_data"
    } elseif ($WaitingTrafficCount -gt 0) {
        $Diagnosis = "waiting_traffic"
    } elseif ($StatusCount -gt 0) {
        $Diagnosis = "status_only"
    } elseif ($OtherCount -gt 0) {
        $Diagnosis = "non_csi_only"
    }

    $Rows += [pscustomobject]@{
        port                  = $PortName
        baud_rate             = $BaudRate
        duration_sec          = $DurationSec
        csi_data_lines        = $CsiCount
        non_csi_lines         = $OtherCount
        csi_status_lines      = $StatusCount
        waiting_traffic_lines = $WaitingTrafficCount
        diagnosis             = $Diagnosis
        open_error            = $OpenError
        preview               = @($Preview)
    }
}

if ($Json) {
    $Rows | ConvertTo-Json -Depth 5
} else {
    $Rows | Format-Table -AutoSize -Wrap
}
