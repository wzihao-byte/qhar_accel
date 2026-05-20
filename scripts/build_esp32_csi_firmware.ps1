param(
    [ValidateSet("rx", "tx")]
    [string]$Role = "rx",
    [string]$IdfPath = "C:\esp\v5.5.3\esp-idf",
    [string]$Target = "esp32s3"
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

if (-not (Test-Path (Join-Path $IdfPath "export.ps1"))) {
    throw "ESP-IDF export.ps1 not found at $IdfPath"
}

New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null

Set-Location $ProjectDir
. (Join-Path $IdfPath "export.ps1")

Write-Host "[esp32_csi] Role=$Role Target=$Target BuildDir=$BuildDir"
Write-Host "[esp32_csi] SDKCONFIG=$SdkConfig"
Write-Host "[esp32_csi] SDKCONFIG_DEFAULTS=$Defaults"

idf.py -B $BuildDir -D "SDKCONFIG=$SdkConfig" -D "SDKCONFIG_DEFAULTS=$Defaults" set-target $Target
if ($LASTEXITCODE -ne 0) { throw "idf.py set-target failed" }

idf.py -B $BuildDir -D "SDKCONFIG=$SdkConfig" -D "SDKCONFIG_DEFAULTS=$Defaults" build
if ($LASTEXITCODE -ne 0) { throw "idf.py build failed" }

Write-Host "[esp32_csi] Build complete: $BuildDir"
