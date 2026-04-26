# Runs python/visualize_results.py to produce:
#   - reports/figures/*.png       (one PNG per figure)
#   - qhar_accel_results_report.pdf  (every figure bundled into one PDF)
#
# Usage from the repo root:
#   .\scripts\run_visualize.ps1
#
# Activate the qhar conda environment first if needed:
#   conda activate qhar

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $repoRoot

python -m pip install --quiet matplotlib pandas numpy
python -m python.visualize_results

Write-Host ""
Write-Host "Figures saved to: $repoRoot\reports\figures"
Write-Host "Report PDF: $repoRoot\qhar_accel_results_report.pdf"
