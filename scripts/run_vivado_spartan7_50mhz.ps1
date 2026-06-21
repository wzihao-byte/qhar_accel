param(
    [string]$Vivado = ""
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

if (-not $Vivado) {
    $VivadoCmd = Get-Command vivado -ErrorAction SilentlyContinue
    if ($VivadoCmd) {
        $Vivado = $VivadoCmd.Source
    } elseif (Test-Path "D:\2025.2\Vivado\bin\vivado.bat") {
        $Vivado = "D:\2025.2\Vivado\bin\vivado.bat"
    } elseif (Test-Path "C:\Xilinx\Vivado\2025.2\bin\vivado.bat") {
        $Vivado = "C:\Xilinx\Vivado\2025.2\bin\vivado.bat"
    }
}

if (-not $Vivado) {
    Write-Warning "Vivado not found. Spartan-7 50 MHz build was not run locally."
    exit 0
}

$env:PATH = (Split-Path -Parent $Vivado) + ";" + $env:PATH
Write-Host "[Q-HAR-Accel] Running Spartan-7 S25 50 MHz COST PPA flow..."
& powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_ppa_matrix.ps1 `
    -Config "configs\synth\hw_tcn_csi_cost_s25.yaml"
if ($LASTEXITCODE -ne 0) { throw "Spartan-7 50 MHz Vivado flow failed." }

& python -m python.aggregate_ppa_matrix
if ($LASTEXITCODE -ne 0) { throw "PPA aggregation failed." }

Write-Host "[PASS] Spartan-7 S25 50 MHz flow completed. See reports\ppa_matrix\stage4_cost_s25 and reports\synthesis\ppa_matrix.md."
