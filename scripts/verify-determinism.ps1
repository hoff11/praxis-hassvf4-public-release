$ErrorActionPreference = 'Stop'

$root = 'C:/dev/Praxis-HaasVF4-Public-Release'
$generator = "$root/scripts/generate-first-cut-package.ps1"
$manifestPath = "$root/test-output/Praxis-Haas-VF4-package/manifest.json"
$reportPath = "$root/logs/determinism-check.json"

if (-not (Test-Path $generator)) {
    throw "Missing generator script: $generator"
}

function Run-And-CaptureDigest() {
    powershell -NoProfile -ExecutionPolicy Bypass -File $generator | Out-Null
    if (-not (Test-Path $manifestPath)) {
        throw "Missing manifest after generation: $manifestPath"
    }
    $manifest = Get-Content -Raw $manifestPath | ConvertFrom-Json
    if ($null -eq $manifest.artifactDigests) {
        throw "Manifest missing artifactDigests"
    }
    return [pscustomobject]@{
        AptHash = [string]$manifest.artifactDigests.aptFileSha256
        StepHash = [string]$manifest.artifactDigests.stepFileSha256
        SourceCompileHash = [string]$manifest.artifactDigests.sourceCompileArtifactSha256
        SourceNcHash = [string]$manifest.artifactDigests.sourceNcSha256
        PackagedNcHash = [string]$manifest.artifactDigests.packagedNcSha256
        DeterministicVectorHash = [string]$manifest.artifactDigests.deterministicVectorHash
    }
}

$first = Run-And-CaptureDigest
$second = Run-And-CaptureDigest

$passed = (
    $first.AptHash -eq $second.AptHash -and
    $first.StepHash -eq $second.StepHash -and
    $first.SourceCompileHash -eq $second.SourceCompileHash -and
    $first.SourceNcHash -eq $second.SourceNcHash -and
    $first.PackagedNcHash -eq $second.PackagedNcHash -and
    $first.DeterministicVectorHash -eq $second.DeterministicVectorHash
)

$report = [pscustomobject]@{
    passed = $passed
    checkedAtUtc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    first = $first
    second = $second
}

$report | ConvertTo-Json -Depth 5 | Set-Content -Path $reportPath -Encoding UTF8

if (-not $passed) {
    Write-Error "Determinism check FAILED. See $reportPath"
    exit 1
}

Write-Host "Determinism check PASSED. Report: $reportPath"
