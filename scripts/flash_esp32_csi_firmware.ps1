param(
    [ValidateSet("rx", "tx")]
    [string]$Role = "rx",
    [Parameter(Mandatory=$true)]
    [string]$Port,
    [int]$BaudRate = 921600,
    [string]$IdfPath = "C:\esp\v5.5.3\esp-idf",
    [switch]$SkipBuild,
    [switch]$Erase,
    [switch]$Monitor
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$ProjectDir = Join-Path $RepoRoot "firmware\esp32_csi_raw"
$BuildDir = Join-Path $ProjectDir "build_$Role"
$SdkConfig = Join-Path $BuildDir "sdkconfig"
$Defaults = @(
    (Join-Path $ProjectDir "sdkconfig.defaults"),
    (Join-Path $ProjectDir "sdkconfig.defaults.$Role")
) -join ";"

if (-not $SkipBuild) {
    & (Join-Path $PSScriptRoot "build_esp32_csi_firmware.ps1") -Role $Role -IdfPath $IdfPath
    if ($LASTEXITCODE -ne 0) { throw "firmware build failed" }
}

if (-not (Test-Path (Join-Path $IdfPath "export.ps1"))) {
    throw "ESP-IDF export.ps1 not found at $IdfPath"
}

Set-Location $ProjectDir
. (Join-Path $IdfPath "export.ps1")

$ConfigHeader = Join-Path $BuildDir "config\sdkconfig.h"
$ExpectedRole = "CONFIG_QHAR_CSI_ROLE_$($Role.ToUpperInvariant())"
if (-not (Test-Path $ConfigHeader)) {
    throw "Missing build config: $ConfigHeader. Re-run without -SkipBuild."
}
if (-not (Select-String -Path $ConfigHeader -Pattern "#define $ExpectedRole 1" -Quiet)) {
    throw "Build role mismatch in $ConfigHeader; expected $ExpectedRole. Re-run without -SkipBuild."
}

if ($Erase) {
    Write-Host "[esp32_csi] Erasing $Port"
    idf.py -B $BuildDir -D "SDKCONFIG=$SdkConfig" -D "SDKCONFIG_DEFAULTS=$Defaults" -p $Port -b $BaudRate erase-flash
    if ($LASTEXITCODE -ne 0) { throw "idf.py erase-flash failed" }
}

Write-Host "[esp32_csi] Flashing role=$Role to $Port"
idf.py -B $BuildDir -D "SDKCONFIG=$SdkConfig" -D "SDKCONFIG_DEFAULTS=$Defaults" -p $Port -b $BaudRate flash
if ($LASTEXITCODE -ne 0) { throw "idf.py flash failed" }

if ($Monitor) {
    idf.py -B $BuildDir -D "SDKCONFIG=$SdkConfig" -D "SDKCONFIG_DEFAULTS=$Defaults" -p $Port monitor
}
