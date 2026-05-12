param(
  [string]$PackageRoot = 'C:/dev/Praxis-HaasVF4-Public-Release/test-output/Praxis-Haas-VF4-package',
  [switch]$ReportOnly
)

$ErrorActionPreference = 'Stop'

function Get-Sha256Hex([string]$path) {
  return (Get-FileHash -Path $path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Add-Mismatch {
  param(
    [ref]$List,
    [string]$Code,
    [string]$Message
  )
  $List.Value += [pscustomobject]@{ code = $Code; message = $Message }
}

if (-not (Test-Path $PackageRoot)) {
  throw "Package root not found: $PackageRoot"
}

$required = @(
  "$PackageRoot/release-evidence.json",
  "$PackageRoot/manifest.json",
  "$PackageRoot/logs/compiler-output-artifact.json",
  "$PackageRoot/logs/compile-request.governed.json",
  "$PackageRoot/logs/compile-execution-record.json",
  "$PackageRoot/logs/determinism.json",
  "$PackageRoot/logs/package-summary.json"
)

$mismatches = @()
foreach ($path in $required) {
  if (-not (Test-Path $path)) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'missing-file' -Message "Required file missing: $path"
  }
}

if ($mismatches.Count -eq 0) {
  $release = Get-Content -Raw "$PackageRoot/release-evidence.json" | ConvertFrom-Json
  $manifest = Get-Content -Raw "$PackageRoot/manifest.json" | ConvertFrom-Json
  $artifact = Get-Content -Raw "$PackageRoot/logs/compiler-output-artifact.json" | ConvertFrom-Json
  $request = Get-Content -Raw "$PackageRoot/logs/compile-request.governed.json" | ConvertFrom-Json
  $cer = Get-Content -Raw "$PackageRoot/logs/compile-execution-record.json" | ConvertFrom-Json
  $determinism = Get-Content -Raw "$PackageRoot/logs/determinism.json" | ConvertFrom-Json
  $summary = Get-Content -Raw "$PackageRoot/logs/package-summary.json" | ConvertFrom-Json

  $requestHash = [string]$release.executionRequestHash
  if ([string]$determinism.hashInputs.requestPayloadSha256 -ne $requestHash) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'request-hash-release-determinism-mismatch' -Message 'release.executionRequestHash does not match determinism.hashInputs.requestPayloadSha256'
  }
  $manifestRequestHash = [string]$manifest.artifactDigests.compileRequestPayloadSha256
  if (-not [string]::IsNullOrWhiteSpace($manifestRequestHash)) {
    $normalizedManifestRequestHash = if ($manifestRequestHash.StartsWith('sha256:')) { $manifestRequestHash } else { "sha256:$manifestRequestHash" }
    if ($normalizedManifestRequestHash -ne $requestHash) {
      Add-Mismatch -List ([ref]$mismatches) -Code 'request-hash-manifest-mismatch' -Message 'manifest compileRequestPayloadSha256 does not match release.executionRequestHash'
    }
  }

  $requestId = [string]$request.requestId
  if ([string]$artifact.requestId -ne $requestId) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'request-id-artifact-mismatch' -Message 'artifact.requestId does not match compile request requestId'
  }
  if ([string]$cer.input.requestId -ne $requestId) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'request-id-cer-mismatch' -Message 'CER input.requestId does not match compile request requestId'
  }
  if ([string]$release.compileExecutionRecordRef.requestId -ne $requestId) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'request-id-release-mismatch' -Message 'release.compileExecutionRecordRef.requestId does not match compile request requestId'
  }

  $intentMode = [string]$request.policies.authorityMode
  $artifactRequestedMode = [string]$artifact.metadata.requestedAuthorityMode
  if ($artifactRequestedMode -ne $intentMode) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'authority-intent-mismatch' -Message "requested authority '$artifactRequestedMode' does not match compile request intent '$intentMode'"
  }

  $artifactEffective = [string]$artifact.metadata.effectiveAuthorityMode
  $releaseEffective = [string]$release.authority.mode
  $summaryEffective = [string]$summary.authority.effectiveMode
  $manifestEffective = [string]$manifest.effectiveAuthorityMode
  if ($releaseEffective -ne $artifactEffective) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'authority-effective-release-mismatch' -Message 'release authority mode does not match compiler artifact effective authority mode'
  }
  if ($summaryEffective -ne $artifactEffective) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'authority-effective-summary-mismatch' -Message 'package summary authority mode does not match compiler artifact effective authority mode'
  }
  if ($manifestEffective -ne $artifactEffective) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'authority-effective-manifest-mismatch' -Message 'manifest authority mode does not match compiler artifact effective authority mode'
  }

  $artifactNonGov = [bool]$artifact.metadata.nonGovernedExecution
  if ([bool]$release.authority.nonGovernedExecution -ne $artifactNonGov) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'non-governed-release-mismatch' -Message 'release nonGovernedExecution does not match compiler artifact metadata.nonGovernedExecution'
  }
  if ([bool]$summary.authority.nonGovernedExecution -ne $artifactNonGov) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'non-governed-summary-mismatch' -Message 'package summary nonGovernedExecution does not match compiler artifact metadata.nonGovernedExecution'
  }

  $expectedBlocked = (-not [bool]$artifact.admissibilityPassed) -or (-not [bool]$artifact.validation.passed) -or $artifactNonGov -or ($artifactEffective -ne 'governed')
  $expectedStatus = if ($expectedBlocked) { 'blocked' } else { 'success' }
  if ([string]$release.packageStatus -ne $expectedStatus) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'package-status-release-mismatch' -Message "release.packageStatus should be '$expectedStatus'"
  }
  if ([string]$summary.compile.packageStatus -ne $expectedStatus) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'package-status-summary-mismatch' -Message "package-summary packageStatus should be '$expectedStatus'"
  }
  if ([string]$manifest.packageStatus -ne $expectedStatus) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'package-status-manifest-mismatch' -Message "manifest packageStatus should be '$expectedStatus'"
  }

  $blockedMarkerExists = Test-Path "$PackageRoot/BLOCKED.txt"
  if ($expectedStatus -eq 'blocked' -and -not $blockedMarkerExists) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'blocked-marker-missing' -Message 'BLOCKED.txt is required for blocked package status'
  }
  if ($expectedStatus -eq 'success' -and $blockedMarkerExists) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'blocked-marker-unexpected' -Message 'BLOCKED.txt present for successful package status'
  }

  $artifactHash = 'sha256:' + (Get-Sha256Hex "$PackageRoot/logs/compiler-output-artifact.json")
  if ([string]$release.compilerOutputArtifactRef.sha256 -ne $artifactHash) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'artifact-hash-release-mismatch' -Message 'release compilerOutputArtifactRef.sha256 does not match packaged compiler output artifact hash'
  }
  if ([string]$determinism.hashInputs.outputArtifactSha256 -ne $artifactHash) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'artifact-hash-determinism-mismatch' -Message 'determinism outputArtifactSha256 does not match packaged compiler output artifact hash'
  }
  if ([string]$manifest.artifactDigests.sourceCompileArtifactSha256 -ne ($artifactHash -replace '^sha256:', '')) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'artifact-hash-manifest-mismatch' -Message 'manifest sourceCompileArtifactSha256 does not match packaged compiler output artifact hash'
  }

  $releaseCerPath = [string]$release.compileExecutionRecordRef.path
  $releaseCerCandidateA = Join-Path $PackageRoot $releaseCerPath
  $releaseCerCandidateB = Join-Path "$PackageRoot/logs" $releaseCerPath
  if (-not ((Test-Path $releaseCerCandidateA) -or (Test-Path $releaseCerCandidateB))) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'cer-path-missing' -Message 'release compileExecutionRecordRef.path does not resolve to a packaged CER path'
  }

  $cerCompilerIdentity = [string]$cer.deploymentCompilerIdentityRef.identityId
  $releaseCompilerIdentity = [string]$release.deploymentCompilerRef.id
  if ($releaseCompilerIdentity -ne $cerCompilerIdentity) {
    Add-Mismatch -List ([ref]$mismatches) -Code 'compiler-identity-mismatch' -Message 'release deploymentCompilerRef.id does not match CER deploymentCompilerIdentityRef.identityId'
  }
}

$report = [pscustomobject]@{
  passed = ($mismatches.Count -eq 0)
  checkedAtUtc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
  packageRoot = $PackageRoot
  mismatchCount = $mismatches.Count
  mismatches = $mismatches
}

$reportPath = "$PackageRoot/logs/package-integrity-check.json"
$report | ConvertTo-Json -Depth 8 | Set-Content -Path $reportPath -Encoding UTF8

if ($mismatches.Count -gt 0 -and -not $ReportOnly) {
  throw "Package integrity verification failed ($($mismatches.Count) mismatches). See $reportPath"
}

Write-Host "Package integrity verification $(if ($report.passed) { 'PASSED' } else { 'FAILED' }). Report: $reportPath"
