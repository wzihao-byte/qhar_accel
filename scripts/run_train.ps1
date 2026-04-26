param(
    [string]$Config = "configs/tiny_csi_cnn.yaml"
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

python -m python.train --config $Config
