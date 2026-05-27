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
    Write-Warning "Vivado not found. Artix-7 50 MHz build was not run locally."
    exit 0
}

$env:PATH = (Split-Path -Parent $Vivado) + ";" + $env:PATH
Write-Host "[Q-HAR-Accel] Running Artix-7 35T 50 MHz COST PPA flow..."
& powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_ppa_matrix.ps1 `
    -Config "configs\synth\hw_tcn_csi_cost.yaml"
if ($LASTEXITCODE -ne 0) { throw "Artix-7 50 MHz Vivado flow failed." }

& python -m python.aggregate_ppa_matrix
if ($LASTEXITCODE -ne 0) { throw "PPA aggregation failed." }

Write-Host "[PASS] Artix-7 35T 50 MHz flow completed. See reports\ppa_matrix\stage4_cost_35t and reports\synthesis\ppa_matrix.md."
