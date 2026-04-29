param(
    [string]$Seeds = "42,52,62",
    [string]$Models = "tiny_csi_cnn,hw_tcn_csi",
    [switch]$Force
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

function Parse-List {
    param([string]$Value)
    return ($Value -split "[,\s]+") | Where-Object { $_ -and $_.Trim().Length -gt 0 }
}

$ModelMap = @{
    "tiny_csi_cnn" = @{
        "config"     = "configs/ut_har_tiny_csi_cnn.yaml"
        "model_dir"  = "ut_har_tiny_csi_cnn"
        "display"    = "TinyCSIConvNet"
    }
    "hw_tcn_csi"   = @{
        "config"     = "configs/ut_har_hw_tcn_csi.yaml"
        "model_dir"  = "ut_har_hw_tcn_csi"
        "display"    = "HWTcnCSI"
    }
}

$SeedList  = Parse-List $Seeds
$ModelList = Parse-List $Models

if ($SeedList.Count -eq 0) { throw "No seeds provided." }
if ($ModelList.Count -eq 0) { throw "No models provided." }
foreach ($seedRaw in $SeedList) {
    [void][int]$seedRaw
}

$MultiseedRoot = Join-Path $RepoRoot "reports\multiseed"
$ConfigDir     = Join-Path $MultiseedRoot "configs"
New-Item -ItemType Directory -Force -Path $MultiseedRoot | Out-Null
New-Item -ItemType Directory -Force -Path $ConfigDir | Out-Null

function New-SeedConfig {
    param(
        [string]$BaseConfig,
        [int]$Seed,
        [string]$OutDir,
        [string]$ConfigPath
    )

    $lines = Get-Content -Raw -Path (Join-Path $RepoRoot $BaseConfig)
    # Replace train.seed
    $patternSeed   = "(?ms)(^\s*seed:\s*)\d+"
    $lines = [System.Text.RegularExpressions.Regex]::Replace($lines, $patternSeed, "`${1}$Seed")
    # Replace output.out_dir
    $escapedOut = $OutDir.Replace('\\','/').Replace('\','/')
    $patternOut = "(?ms)(^\s*out_dir:\s*).+$"
    $lines = [System.Text.RegularExpressions.Regex]::Replace($lines, $patternOut, "`${1}$escapedOut")
    Set-Content -Path $ConfigPath -Value $lines -Encoding UTF8 -NoNewline:$false
}

function Get-RepoRelativePath {
    param([string]$Path)

    $fullPath = [System.IO.Path]::GetFullPath($Path)
    $rootPath = [System.IO.Path]::GetFullPath($RepoRoot)
    if (-not $rootPath.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
        $rootPath = $rootPath + [System.IO.Path]::DirectorySeparatorChar
    }
    if (-not $fullPath.StartsWith($rootPath, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Path '$fullPath' is not under repository root '$rootPath'."
    }
    return $fullPath.Substring($rootPath.Length).Replace("\", "/")
}

function Test-Required-Files {
    param(
        [string]$Fp32Dir,
        [string]$Int8Dir
    )

    $required = @(
        (Join-Path $Fp32Dir "checkpoint_best.pt"),
        (Join-Path $Fp32Dir "metrics.json"),
        (Join-Path $Fp32Dir "test_metrics.json"),
        (Join-Path $Int8Dir "quant_params.json"),
        (Join-Path $Int8Dir "weights_int8.npz"),
        (Join-Path $Int8Dir "biases_int32.npz"),
        (Join-Path $Int8Dir "int8_test_metrics.json"),
        (Join-Path $Int8Dir "fp32_vs_int8_summary.json")
    )
    foreach ($p in $required) {
        if (-not (Test-Path $p)) { return $false }
    }
    return $true
}

foreach ($modelKey in $ModelList) {
    if (-not $ModelMap.ContainsKey($modelKey)) {
        throw "Unknown model '$modelKey'. Supported: tiny_csi_cnn, hw_tcn_csi."
    }
    $modelInfo = $ModelMap[$modelKey]
    $modelDir  = Join-Path $MultiseedRoot $modelInfo["model_dir"]

    foreach ($seedRaw in $SeedList) {
        $seed       = [int]$seedRaw
        $seedDir    = Join-Path $modelDir "seed_$seed"
        $fp32Dir    = Join-Path $seedDir "fp32"
        $int8Dir    = Join-Path $seedDir "int8"
        $seedConfig = Join-Path $ConfigDir ("$($modelInfo["model_dir"])_seed_$seed.yaml")

        New-Item -ItemType Directory -Force -Path $fp32Dir | Out-Null
        New-Item -ItemType Directory -Force -Path $int8Dir | Out-Null

        if ((Test-Required-Files -Fp32Dir $fp32Dir -Int8Dir $int8Dir) -and (-not $Force)) {
            Write-Host "[skip] $($modelInfo["display"]) seed=$seed already complete (use -Force to rerun)."
            continue
        }

        if ($Force) {
            Write-Host "[rerun] $($modelInfo["display"]) seed=$seed because -Force was supplied."
        } else {
            Write-Host "[run] $($modelInfo["display"]) seed=$seed missing one or more required files."
        }

        $relativeFp32 = Get-RepoRelativePath -Path $fp32Dir
        New-SeedConfig -BaseConfig $modelInfo["config"] -Seed $seed -OutDir $relativeFp32 -ConfigPath $seedConfig

        Write-Host "[$($modelInfo["display"]) seed=$seed] FP32 training"
        & python -m python.train --config $seedConfig
        if ($LASTEXITCODE -ne 0) { throw "FP32 training failed ($modelKey seed=$seed)." }

        Write-Host "[$($modelInfo["display"]) seed=$seed] FP32 evaluation"
        & python -m python.evaluate --config $seedConfig --checkpoint (Join-Path $fp32Dir "checkpoint_best.pt")
        if ($LASTEXITCODE -ne 0) { throw "FP32 evaluation failed ($modelKey seed=$seed)." }

        Write-Host "[$($modelInfo["display"]) seed=$seed] INT8 PTQ"
        & python -m python.quantize_ptq --config $seedConfig `
            --checkpoint (Join-Path $fp32Dir "checkpoint_best.pt") `
            --out_dir $int8Dir `
            --num_calib_batches 8
        if ($LASTEXITCODE -ne 0) { throw "INT8 PTQ failed ($modelKey seed=$seed)." }

        Write-Host "[$($modelInfo["display"]) seed=$seed] INT8 golden evaluation"
        & python -m python.golden_int8 --config $seedConfig `
            --checkpoint (Join-Path $fp32Dir "checkpoint_best.pt") `
            --quant_dir $int8Dir `
            --out_dir $int8Dir `
            --max_layer_dump_samples 4
        if ($LASTEXITCODE -ne 0) { throw "INT8 golden evaluation failed ($modelKey seed=$seed)." }
    }
}

Write-Host "Aggregating multi-seed UT-HAR summary..."
& python -m python.aggregate_multiseed --seeds $Seeds --models ($ModelList -join ",")
if ($LASTEXITCODE -ne 0) { throw "Multi-seed aggregation failed." }

Write-Host "Done. Key outputs:"
Write-Host "  Per-seed results: $MultiseedRoot"
Write-Host "  Multi-seed CSV:   $RepoRoot\reports\comparison\ut_har_multiseed_summary.csv"
Write-Host "  Multi-seed MD:    $RepoRoot\reports\comparison\ut_har_multiseed_summary.md"
Write-Host "  Multi-seed JSON:  $RepoRoot\reports\comparison\ut_har_multiseed_summary.json"
