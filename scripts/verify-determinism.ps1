$ErrorActionPreference = 'Stop'

$root = 'C:/dev/Praxis-HaasVF4-Public-Release'
$generator = "$root/scripts/generate-first-cut-package.ps1"
$determinismPath = "$root/test-output/Praxis-Haas-VF4-package/logs/determinism.json"
$reportPath = "$root/logs/determinism-check.json"

if (-not (Test-Path $generator)) {
    throw "Missing generator script: $generator"
}

function Invoke-CaptureDigest() {
    powershell -NoProfile -ExecutionPolicy Bypass -File $generator | Out-Null
    if (-not (Test-Path $determinismPath)) {
        throw "Missing determinism evidence after generation: $determinismPath"
    }
    $determinism = Get-Content -Raw $determinismPath | ConvertFrom-Json
    if ($null -eq $determinism.deterministicVectorHash) {
        throw "Determinism evidence missing deterministicVectorHash"
    }
    $hashInputs = $determinism.hashInputs
    return [pscustomobject]@{
        DeterministicVectorHash = [string]$determinism.deterministicVectorHash
        RequestPayloadSha256 = [string]$hashInputs.requestPayloadSha256
        SourceContentSha256 = [string]$hashInputs.sourceContentSha256
        OutputArtifactSha256 = [string]$hashInputs.outputArtifactSha256
        NativeCodeSha256 = [string]$hashInputs.nativeCodeSha256
        MachineHash = [string]$hashInputs.machineHash
        AuthorityHash = [string]$hashInputs.authorityHash
        CompilerHash = [string]$hashInputs.compilerHash
    }
}

$first = Invoke-CaptureDigest
$second = Invoke-CaptureDigest

$passed = (
    $first.DeterministicVectorHash -eq $second.DeterministicVectorHash -and
    $first.RequestPayloadSha256 -eq $second.RequestPayloadSha256 -and
    $first.SourceContentSha256 -eq $second.SourceContentSha256 -and
    $first.OutputArtifactSha256 -eq $second.OutputArtifactSha256 -and
    $first.NativeCodeSha256 -eq $second.NativeCodeSha256 -and
    $first.MachineHash -eq $second.MachineHash -and
    $first.AuthorityHash -eq $second.AuthorityHash -and
    $first.CompilerHash -eq $second.CompilerHash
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
