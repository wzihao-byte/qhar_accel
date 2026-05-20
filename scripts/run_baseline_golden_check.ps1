param(
    [string]$GoldenDir = "tests/golden/perf_baseline",
    [int]$MinSamples = 200
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

$GoldenPath = Join-Path $RepoRoot $GoldenDir
$ManifestPath = Join-Path $GoldenPath "manifest.json"

if (!(Test-Path -LiteralPath $ManifestPath)) {
    throw "Missing PERF baseline golden manifest: $ManifestPath"
}

$Manifest = Get-Content -Raw -Path $ManifestPath | ConvertFrom-Json
$SampleCount = [int]$Manifest.num_samples

if ($Manifest.mode -ne "perf_baseline_golden") {
    throw "Unexpected golden mode '$($Manifest.mode)' in $ManifestPath"
}
if ($Manifest.baseline_tag -ne "v_perf_baseline") {
    throw "Unexpected baseline_tag '$($Manifest.baseline_tag)' in $ManifestPath"
}
if ($Manifest.baseline_commit -ne "3e0a1e0242d66ca8b9f9b0b1804b4a4369fc1893") {
    throw "Unexpected baseline_commit '$($Manifest.baseline_commit)' in $ManifestPath"
}
if ($SampleCount -lt $MinSamples) {
    throw "Expected at least $MinSamples golden samples, found $SampleCount"
}

function Assert-LineCount {
    param(
        [string]$RelativePath,
        [int]$ExpectedLines
    )

    $Path = Join-Path $GoldenPath $RelativePath
    if (!(Test-Path -LiteralPath $Path)) {
        throw "Missing golden file: $Path"
    }
    $ActualLines = (Get-Content -Path $Path | Measure-Object -Line).Lines
    if ($ActualLines -ne $ExpectedLines) {
        throw "Unexpected line count for $RelativePath`: expected $ExpectedLines found $ActualLines"
    }
}

$CIn = 2
$TIn = 16
$C1 = 4
$K1 = 3
$C2 = 5
$K2 = 3
$NumClasses = 3

Assert-LineCount "weights\conv1_weight_int8.hex" ($C1 * $CIn * $K1)
Assert-LineCount "weights\conv1_bias_int32.hex" $C1
Assert-LineCount "weights\conv2_weight_int8.hex" ($C2 * $C1 * $K2)
Assert-LineCount "weights\conv2_bias_int32.hex" $C2
Assert-LineCount "weights\fc_weight_int8.hex" ($NumClasses * $C2)
Assert-LineCount "weights\fc_bias_int32.hex" $NumClasses
Assert-LineCount "weights\requant_params.hex" 8

Assert-LineCount "tensors\input_int8_samples.hex" ($SampleCount * $CIn * $TIn)
Assert-LineCount "tensors\conv1_acc_int32_expected.hex" ($SampleCount * $C1 * $TIn)
Assert-LineCount "tensors\conv1_requant_int8_expected.hex" ($SampleCount * $C1 * $TIn)
Assert-LineCount "tensors\conv1_relu_int8_expected.hex" ($SampleCount * $C1 * $TIn)
Assert-LineCount "tensors\conv2_acc_int32_expected.hex" ($SampleCount * $C2 * $TIn)
Assert-LineCount "tensors\conv2_requant_int8_expected.hex" ($SampleCount * $C2 * $TIn)
Assert-LineCount "tensors\conv2_relu_int8_expected.hex" ($SampleCount * $C2 * $TIn)
Assert-LineCount "tensors\gap_sum_int32_expected.hex" ($SampleCount * $C2)
Assert-LineCount "tensors\gap_int8_expected.hex" ($SampleCount * $C2)
Assert-LineCount "tensors\fc_acc_int32_expected.hex" ($SampleCount * $NumClasses)
Assert-LineCount "tensors\logits_expected.hex" ($SampleCount * $NumClasses)
Assert-LineCount "tensors\class_out_expected.hex" $SampleCount
Assert-LineCount "labels.csv" ($SampleCount + 1)

foreach ($HashEntry in $Manifest.file_hashes_sha256.PSObject.Properties) {
    $RelativePath = [string]$HashEntry.Name
    $ExpectedHash = ([string]$HashEntry.Value).ToLowerInvariant()
    $Path = Join-Path $GoldenPath ($RelativePath -replace "/", "\")
    if (!(Test-Path -LiteralPath $Path)) {
        throw "Missing hashed golden file: $Path"
    }
    $ActualHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
    if ($ActualHash -ne $ExpectedHash) {
        throw "SHA256 mismatch for $RelativePath`: expected $ExpectedHash found $ActualHash"
    }
}

Write-Host "PERF baseline golden corpus OK: samples=$SampleCount dir=$GoldenDir"
