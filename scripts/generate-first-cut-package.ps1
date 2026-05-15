# =============================================================================
# OPERATIONAL ROLE: Assembler + Verifier Launcher
# generate-first-cut-package.ps1
# =============================================================================
#
# THIS SCRIPT DOES NOT CREATE TRUTH
# This script is the ASSEMBLY LAYER between upstream compiler/scenario truth
# production and release verification. It reads canonical compiler-emitted
# evidence files and assembles them into a package for operator delivery.
#
# EXPLICIT RESPONSIBILITIES:
#   1. Read compiler-emitted truth files (release-evidence.json, determinism.json,
#      artifact.json, compile-execution-record.json)
#   2. Validate all upstream truth files exist and are readable
#   3. Copy them into package directory layout
#   4. Verify copy integrity (byte-for-byte match to source)
#   5. Assemble manifest.json with REFERENCES to canonical upstream hashes
#      (does NOT recalculate hashes)
#   6. Generate presentation artifacts (operator runbook, FreeCAD launcher)
#   7. Invoke verify-package-integrity.ps1 as HARD FAIL-CLOSED GATE
#   8. Throw error and halt if verifier reports ANY mismatch
#
# EXPLICIT NON-RESPONSIBILITIES (these belong UPSTREAM):
#   - Do NOT determine authority mode (read from release-evidence.json)
#   - Do NOT calculate or recompute digests (read from release-evidence.json)
#   - Do NOT determine package status (read from release-evidence.json)
#   - Do NOT infer determinism (read from determinism.json)
#   - Do NOT author compile-execution-record (read from compiler output)
#   - Do NOT validate compilation logic (compiler owns this)
#
# OPERATOR INTERPRETATION:
#   Package is READY FOR DELIVERY only when this script completes AND
#   verify-package-integrity.ps1 reports zero mismatches and authority=governed.
#   If this script throws an error, package assembly or verification failed.
#   If verifier fails, do NOT proceed to release council promotion.
#
# TRUTH PRODUCTION CHAIN:
#   [1. COMPILER] Emits canonical truth files (artifact.json, determinism.json,
#       compile-execution-record.json, release-evidence.json)
#   [2. SCENARIO] Sequences compiler invocation and validates compile success
#   [3. ASSEMBLER] (this script) Copies truth into package layout
#   [4. VERIFIER] (verify-package-integrity.ps1) Checks evidence consistency
#   [5. OPERATOR] Reads release-evidence.json + manifest.json + LIMITATIONS.md
#   [6. COUNCIL] Makes final promotion decision
#
# BOOTSTRAP NOTE:
#   This script is a temporary stand-in for functionality that belongs in three
#   separate Praxis subsystems. It exists only until those subsystems are built.
#   DO NOT grow this script. Every new feature added here is technical debt.
#
# FUTURE OWNER MAP:
#
#   [COMPILER]
#     - Validate input files (APT, STEP) at compile time
#     - Compute SHA256 digests for all compile inputs and outputs
#     - Emit release-evidence.json as a first-class compile output
#     - Determine and record package status (success / blocked)
#     - Emit determinism.json with vectorHash
#     CONTRACT: compiler emits { release-evidence.json, determinism.json,
#               compile-execution-record.json, compiler-output-artifact.json }
#               alongside the NC file. Packager reads these, does not generate them.
#
#   [APP / PACK MANAGER]
#     - Assemble delivery package from compiler outputs
#     - Generate manifest.json (artifact index + checksums)
#     - Generate package-summary.json (derived operator view)
#     - Copy NC + logs into versioned package folder structure
#     - Render blocked state to operator (BLOCKED.txt, failure-report.json)
#     CONTRACT: reads compiler output folder, writes to delivery package folder.
#               No business logic — purely assembly and presentation.
#
#   [SIMULATION ADAPTER PACK — FreeCAD]
#     - Generate launch_freecad_macro.bat
#     - Generate praxis_haas_vf4_macro.FCMacro
#     - Own all freecad/ folder contents
#     - Generate NON_AUTHORITATIVE_VISUAL_TOOLING.txt
#     CONTRACT: adapter pack ships as freecad-adapter@x.y.z.pxpkg.
#               Pack manager installs it; it is not generated at runtime.
#
#   [STATIC SHIPPED ASSETS — App installer]
#     - LIMITATIONS.md
#     - operator/operator-quickstart.md
#     - operator/blocked-run-guidance.md
#     CONTRACT: authored once, versioned with the app, not generated per compile.
#
# =============================================================================
param(
  [string]$Root = 'C:/dev/Praxis-HaasVF4-Public-Release',
  [string]$AptFile = '',
  [string]$StepFile = '',
  [string]$OutRoot = '',
  [string]$PackageRoot = '',
  [switch]$SkipIntegrityVerification
)

$ErrorActionPreference = 'Stop'

$root = $Root
if ([string]::IsNullOrWhiteSpace($AptFile)) {
  $aptFile = "$root/test-inputs/haas-pocket-smoke.apt"
} else {
  $aptFile = $AptFile
}
if ([string]::IsNullOrWhiteSpace($StepFile)) {
  $stepFile = "$root/test-inputs/VF-4_STEP_2019-01.STEP"
} else {
  $stepFile = $StepFile
}
if ([string]::IsNullOrWhiteSpace($OutRoot)) {
  $outRoot = "$root/test-output"
} else {
  $outRoot = $OutRoot
}

$aptFileJson = $aptFile -replace '\\', '/'
$stepFileJson = $stepFile -replace '\\', '/'

if ([string]::IsNullOrWhiteSpace($PackageRoot)) {
  $packageRoot = "$outRoot/Praxis-Haas-VF4-package"
} else {
  $packageRoot = $PackageRoot
}
$scenarioRoot = 'C:/dev/praxis-scenarios/compiler-machine-deployment/out'
$scenarioCompileArtifact = "$scenarioRoot/artifact-run2.json"
$scenarioNcFile = "$scenarioRoot/compiled.nc"
$scenarioCompileRequest = "$scenarioRoot/compile-kernel.resolved.json"
$scenarioCerFile = "$scenarioRoot/compile-execution-record.json"
$scenarioReleaseEvidenceFile = "$scenarioRoot/release-evidence.json"
$scenarioDeterminismFile = "$scenarioRoot/determinism.json"

function Get-Sha256Hex([string]$path) {
  return (Get-FileHash -Path $path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Assert-CopiedFileIntegrity([string]$sourcePath, [string]$targetPath, [string]$label) {
  if (-not (Test-Path $sourcePath)) {
    throw "$label source missing: $sourcePath"
  }
  if (-not (Test-Path $targetPath)) {
    throw "$label target missing: $targetPath"
  }
  $sourceHash = Get-Sha256Hex $sourcePath
  $targetHash = Get-Sha256Hex $targetPath
  if ($sourceHash -ne $targetHash) {
    throw "$label copy verification failed: source hash $sourceHash != target hash $targetHash"
  }
}

# [COMPILER] — input validation belongs in the compiler, not here
if (-not (Test-Path $aptFile)) {
    throw "Missing APT input: $aptFile"
}
if (-not (Test-Path $stepFile)) {
    throw "Missing STEP input: $stepFile"
}
if (-not (Test-Path $scenarioCompileArtifact)) {
  throw "Missing scenario compile artifact: $scenarioCompileArtifact"
}
if (-not (Test-Path $scenarioNcFile)) {
  throw "Missing scenario NC output: $scenarioNcFile"
}
if (-not (Test-Path $scenarioCompileRequest)) {
  throw "Missing scenario compile request: $scenarioCompileRequest"
}
if (-not (Test-Path $scenarioCerFile)) {
  throw "Missing scenario compile execution record: $scenarioCerFile"
}
if (-not (Test-Path $scenarioReleaseEvidenceFile)) {
  throw "Missing compiler-emitted release evidence: $scenarioReleaseEvidenceFile"
}
if (-not (Test-Path $scenarioDeterminismFile)) {
  throw "Missing compiler-emitted determinism evidence: $scenarioDeterminismFile"
}

if ($PSBoundParameters.ContainsKey('ForceFailureReason')) {
  throw "ForceFailureReason is removed in SR-P2-1. Package truth must come from canonical compiler-emitted evidence."
}

if (Test-Path $packageRoot) {
    Remove-Item -Recurse -Force $packageRoot
}

$dirs = @(
    "$packageRoot/mcd",
    "$packageRoot/freecad/macro",
    "$packageRoot/operator",
    "$packageRoot/logs"
)
$dirs | ForEach-Object { New-Item -ItemType Directory -Force -Path $_ | Out-Null }

$generatedAt = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
Copy-Item -Force $scenarioCompileArtifact "$packageRoot/logs/compiler-output-artifact.json"
Copy-Item -Force $scenarioCerFile "$packageRoot/logs/compile-execution-record.json"
Copy-Item -Force $scenarioCompileRequest "$packageRoot/logs/compile-request.governed.json"
Copy-Item -Force $scenarioReleaseEvidenceFile "$packageRoot/release-evidence.json"
Copy-Item -Force $scenarioDeterminismFile "$packageRoot/logs/determinism.json"

Assert-CopiedFileIntegrity $scenarioCompileArtifact "$packageRoot/logs/compiler-output-artifact.json" "compile artifact"
Assert-CopiedFileIntegrity $scenarioCerFile "$packageRoot/logs/compile-execution-record.json" "compile execution record"
Assert-CopiedFileIntegrity $scenarioCompileRequest "$packageRoot/logs/compile-request.governed.json" "governed compile request"
Assert-CopiedFileIntegrity $scenarioReleaseEvidenceFile "$packageRoot/release-evidence.json" "release evidence"
Assert-CopiedFileIntegrity $scenarioDeterminismFile "$packageRoot/logs/determinism.json" "determinism evidence"

$compileArtifactObj = Get-Content -Raw "$packageRoot/logs/compiler-output-artifact.json" | ConvertFrom-Json
$releaseEvidenceObj = Get-Content -Raw "$packageRoot/release-evidence.json" | ConvertFrom-Json
$determinismObj = Get-Content -Raw "$packageRoot/logs/determinism.json" | ConvertFrom-Json
$cerObj = Get-Content -Raw "$packageRoot/logs/compile-execution-record.json" | ConvertFrom-Json

$packageStatus = [string]$releaseEvidenceObj.packageStatus
if ([string]::IsNullOrWhiteSpace($packageStatus)) {
  throw "Canonical release-evidence.json missing packageStatus"
}
$failureReason = [string]$releaseEvidenceObj.failureReason
$effectiveAuthorityMode = [string]$releaseEvidenceObj.authority.mode
$nonGovernedExecution = [bool]$releaseEvidenceObj.authority.nonGovernedExecution
$admissibilityPassed = [bool]$releaseEvidenceObj.authority.admissibilityPassed
$validationPassed = [bool]$releaseEvidenceObj.authority.validationPassed
$packageSucceeded = ($packageStatus -eq 'success')

$machineCapabilityId = [string]$releaseEvidenceObj.targetSelection.machineProfile.id
if ([string]::IsNullOrWhiteSpace($machineCapabilityId)) {
  $machineCapabilityId = [string]$compileArtifactObj.machineCapabilityId
}
if ([string]::IsNullOrWhiteSpace($machineCapabilityId)) {
  $machineCapabilityId = 'haas-vf4'
}

if ($packageSucceeded) {
  Copy-Item -Force $scenarioNcFile "$packageRoot/mcd/haas-pocket-smoke.nc"
  Assert-CopiedFileIntegrity $scenarioNcFile "$packageRoot/mcd/haas-pocket-smoke.nc" "compiled NC"
}

$deterministicVectorHash = [string]$determinismObj.deterministicVectorHash
if ([string]::IsNullOrWhiteSpace($deterministicVectorHash)) {
  $deterministicVectorHash = [string]$determinismObj.vectorHash
}
if ([string]::IsNullOrWhiteSpace($deterministicVectorHash)) {
  throw "Compiler-emitted determinism.json missing deterministicVectorHash/vectorHash"
}
$requestPayloadHash = [string]$determinismObj.hashInputs.requestPayloadSha256
if ([string]::IsNullOrWhiteSpace($requestPayloadHash)) {
  throw "Compiler-emitted determinism.json missing hashInputs.requestPayloadSha256"
}

$compilerOutputArtifactSha256 = [string]$releaseEvidenceObj.compilerOutputArtifactRef.sha256
if ([string]::IsNullOrWhiteSpace($compilerOutputArtifactSha256)) {
  throw "Canonical release-evidence.json missing compilerOutputArtifactRef.sha256"
}
$deploymentCompilerDigest = [string]$cerObj.deploymentCompilerIdentityRef.digest
if ([string]::IsNullOrWhiteSpace($deploymentCompilerDigest)) {
  throw "Canonical compile-execution-record.json missing deploymentCompilerIdentityRef.digest"
}

# [APP / PACK MANAGER] — mcd/machine-compile-data.json is a delivery artifact, assembled by the app from compiler outputs
if ($packageSucceeded) {
@"
{
  "machineCapabilityId": "$machineCapabilityId",
  "policyBinding": "Praxis Shop Policy",
  "effectiveAuthorityMode": "$effectiveAuthorityMode",
  "admissibilityPassed": $($admissibilityPassed.ToString().ToLower()),
  "validationPassed": $($validationPassed.ToString().ToLower()),
  "sourceAptFile": "$aptFileJson",
  "sourceStepFile": "$stepFileJson",
  "sourceNcFile": "mcd/haas-pocket-smoke.nc",
  "generatedAt": "$generatedAt"
}
"@ | Set-Content -Path "$packageRoot/mcd/machine-compile-data.json" -Encoding UTF8
}

# [SIMULATION ADAPTER PACK — FreeCAD] — launcher, macro, and freecad/ folder belong in freecad-adapter@x.y.z.pxpkg
@"
@echo off
setlocal
set "SCRIPT_DIR=%~dp0"
set "MACRO_FILE=%SCRIPT_DIR%macro\praxis_haas_vf4_macro.FCMacro"
set "LOG_FILE=%SCRIPT_DIR%..\logs\freecad-launch.log"
set "FREECAD_BIN="

if not exist "%MACRO_FILE%" (
  echo [%DATE% %TIME%] ERROR Missing macro file: %MACRO_FILE%>>"%LOG_FILE%"
  echo Macro file missing: %MACRO_FILE%
  exit /b 1
)

if defined FREECAD_EXE if exist "%FREECAD_EXE%" set "FREECAD_BIN=%FREECAD_EXE%"
if not defined FREECAD_BIN if exist "C:\Program Files\FreeCAD 1.0\bin\FreeCAD.exe" set "FREECAD_BIN=C:\Program Files\FreeCAD 1.0\bin\FreeCAD.exe"
if not defined FREECAD_BIN if exist "C:\Program Files\FreeCAD 0.21\bin\FreeCAD.exe" set "FREECAD_BIN=C:\Program Files\FreeCAD 0.21\bin\FreeCAD.exe"
if not defined FREECAD_BIN if exist "C:\Program Files\FreeCAD\bin\FreeCAD.exe" set "FREECAD_BIN=C:\Program Files\FreeCAD\bin\FreeCAD.exe"

if not defined FREECAD_BIN (
  echo [%DATE% %TIME%] ERROR FreeCAD.exe not found. Set FREECAD_EXE to full path.>>"%LOG_FILE%"
  echo FreeCAD.exe not found. Set FREECAD_EXE to full path.
  exit /b 1
)

echo [%DATE% %TIME%] INFO Launching FreeCAD: %FREECAD_BIN% with macro %MACRO_FILE%>>"%LOG_FILE%"
start "Praxis FreeCAD Macro" "%FREECAD_BIN%" "%MACRO_FILE%"
if errorlevel 1 (
  echo [%DATE% %TIME%] ERROR FreeCAD launch command failed.>>"%LOG_FILE%"
  exit /b 1
)
echo [%DATE% %TIME%] INFO FreeCAD launch command submitted successfully.>>"%LOG_FILE%"
endlocal
"@ | Set-Content -Path "$packageRoot/freecad/launch_freecad_macro.bat" -Encoding ASCII

@"
# Praxis Haas VF4 baseline macro placeholder
print('Praxis Haas VF4 macro placeholder loaded')
"@ | Set-Content -Path "$packageRoot/freecad/macro/praxis_haas_vf4_macro.FCMacro" -Encoding UTF8

@"
NON-AUTHORITATIVE VISUAL TOOLING

The FreeCAD launcher and macro are convenience tooling only.
They are not part of governed execution authority and must not be
treated as release proof of machine-physics validity.
"@ | Set-Content -Path "$packageRoot/freecad/NON_AUTHORITATIVE_VISUAL_TOOLING.txt" -Encoding ASCII

# [STATIC SHIPPED ASSETS] — operator docs are authored once and ship with the app; not generated per compile
@'
# Praxis - Haas VF4 Operator Runbook (v1)

## Scope and safety intent

Use this runbook to decide executable vs diagnostic-only status.

- Gate 1 authority-valid output only.
- Not simulation-grade or geometry-authoritative machine truth.
- If package is blocked, do not execute NC.

## Required checks before execution

1. Confirm machine target is Haas VF4 and program/job identity matches intent.
2. Confirm package root has `release-evidence.json`, `manifest.json`, and `LIMITATIONS.md`.
3. Confirm `release-evidence.json` authority block is governed and passing.
4. Confirm no blocked-run notice exists at package root.
5. Confirm NC payload under `mcd/` matches expected part/program context.

## Authority hierarchy (use this order)

1. `release-evidence.json` (canonical package truth record)
2. `logs/compiler-output-artifact.json` (authoritative compiler output)
3. `logs/compile-execution-record.json` (authoritative execution evidence)
4. `logs/package-summary.json` (package summary)

## If the package is blocked

1. Do not execute machine code from this bundle.
2. Read `logs/failure-report.json` if present.
3. Review `release-evidence.json`, `logs/compiler-output-artifact.json`, and `logs/compile-execution-record.json`.
4. Escalate to engineering if authority is non-governed or failure cause is unclear.

## Visual tooling boundary

`freecad/` is explicitly NON-AUTHORITATIVE VISUAL TOOLING.
It is convenience tooling only and not execution proof.

## Troubleshooting

1. If FreeCAD does not launch, inspect `logs/freecad-launch.log` and verify `FREECAD_EXE` or standard install paths.
2. If artifacts are missing, regenerate package and re-check `manifest.json` plus `logs/`.
3. If output is blocked, treat that as intentional safety stop, not packaging ambiguity.

## Truth boundary

This package is Gate 1 authority-valid output and must not be interpreted as machine-physics truth.
'@ | Set-Content -Path "$packageRoot/operator/operator-quickstart.md" -Encoding UTF8

@'
# Praxis - Haas VF4 Package Limitations

## What this package proves

- Governed compile metadata is preserved.
- Authority, validation, and determinism evidence are included.
- Package structure is suitable for beta operator evaluation.

## What this package does not prove

- It does not prove simulation-grade machine truth.
- It does not provide collision detection.
- It does not establish geometry-authoritative kinematics.
- It does not prove multi-machine or dynamic-policy support.

## Fidelity boundary

Current fidelity level: Gate 1 - Semantic Scaffold.

Interpretation:
- Execution authority may be valid.
- Machine physics truth is not claimed by this package.

## FreeCAD macro surface

- The package includes a launcher and macro surface for operator/developer convenience only.
- freecad/ is NON-AUTHORITATIVE VISUAL TOOLING and is not part of governed execution proof.
- Rich jog/playback behavior is not a release-critical proof point for v1 unless explicitly upgraded and documented.

## Failure behavior

- A blocked package is a valid output state.
- Blocked packages must be reviewed, not executed.

## Operator responsibility

- Follow shop SOP before any machine execution.
- Review logs and package status before using NC output.
'@ | Set-Content -Path "$packageRoot/LIMITATIONS.md" -Encoding UTF8

if (-not $packageSucceeded) {
@"
# Praxis - Haas VF4 Blocked Run Guidance

This package is a blocked run package. Do not execute any machine code from this bundle.

Failure reason: $failureReason

Required operator actions:
1. Review release-evidence.json, logs/compiler-output-artifact.json, and logs/compile-execution-record.json.
2. Confirm authority mode, admissibility result, and validation result.
3. Escalate to engineering if authority is non-governed or diagnostics are unclear.

This blocked package is still Gate 1 documentation output. It is not machine-ready.
"@ | Set-Content -Path "$packageRoot/operator/blocked-run-guidance.md" -Encoding UTF8
}

# [APP / PACK MANAGER] — package-summary.json is a derived presentation artifact, assembled by the app
@"
{
  "machineCapabilityId": "$machineCapabilityId",
  "policyBinding": "Haas VF4 + Praxis Shop Policy",
  "truthSource": "release-evidence.json",
  "authority": {
    "effectiveMode": "$effectiveAuthorityMode",
    "nonGovernedExecution": $($nonGovernedExecution.ToString().ToLower())
  },
  "compile": {
    "admissibilityPassed": $($admissibilityPassed.ToString().ToLower()),
    "validationPassed": $($validationPassed.ToString().ToLower()),
    "packageStatus": "$packageStatus",
    "failureReason": "$failureReason"
  },
  "safetyChecks": ["feed_clamp", "spindle_sanity", "unsafe_rapid_guard"],
  "kinematicsSanity": {
    "status": "recorded",
    "gateLevel": "semantic-scaffold",
    "claim": "authority-valid-not-physics-authoritative"
  },
  "sources": {
    "aptFile": "$aptFileJson",
    "stepFile": "$stepFileJson",
    "ncFile": "mcd/haas-pocket-smoke.nc"
  },
  "generatedAt": "$generatedAt"
}
"@ | Set-Content -Path "$packageRoot/logs/package-summary.json" -Encoding UTF8

if (-not $packageSucceeded) {
  # [APP / PACK MANAGER] — failure-report.json inline diagnostics extraction belongs in the app; shim assembles it here
  $failedChecks = @()
  if ($null -ne $compileArtifactObj.validation -and $null -ne $compileArtifactObj.validation.checks) {
    $failedChecks = @($compileArtifactObj.validation.checks | Where-Object { $_.status -ne 'pass' } | ForEach-Object {
      [PSCustomObject]@{ check = $_.check; detail = $_.detail; status = $_.status }
    })
  }
  $inlineDiagnostics = @()
  if ($null -ne $compileArtifactObj.diagnostics) {
    $inlineDiagnostics = @($compileArtifactObj.diagnostics)
  }
  $failureReportObj = [ordered]@{
    packageStatus         = $packageStatus
    failureReason         = $failureReason
    effectiveAuthorityMode = $effectiveAuthorityMode
    admissibilityPassed   = $admissibilityPassed
    validationPassed      = $validationPassed
    failedChecks          = $failedChecks
    diagnostics           = $inlineDiagnostics
    recommendedAction     = 'Do not execute machine code. Review diagnostics and authority summary.'
    generatedAt           = $generatedAt
  }
  $failureReportObj | ConvertTo-Json -Depth 6 | Set-Content -Path "$packageRoot/logs/failure-report.json" -Encoding UTF8
}



# [APP / PACK MANAGER] — manifest.json (artifact index + checksums) is assembled by the app's pack manager
@"
{
  "packageName": "Praxis - Haas VF4",
  "packageVersion": "v1-first-cut",
  "packageStatus": "$packageStatus",
  "failureReason": "$failureReason",
  "machineCapabilityId": "$machineCapabilityId",
  "policyBinding": "Haas VF4 + Praxis Shop Policy",
  "sourceStepFile": "$stepFileJson",
  "sourceCompileArtifact": "logs/compiler-output-artifact.json",
  "effectiveAuthorityMode": "$effectiveAuthorityMode",
  "admissibilityPassed": $($admissibilityPassed.ToString().ToLower()),
  "validationPassed": $($validationPassed.ToString().ToLower()),
  "generatedAt": "$generatedAt",
  "canonicalTruthRefs": {
    "releaseEvidence": "release-evidence.json",
    "determinism": "logs/determinism.json",
    "compileExecutionRecord": "logs/compile-execution-record.json",
    "compilerOutputArtifact": "logs/compiler-output-artifact.json",
    "compileRequest": "logs/compile-request.governed.json"
  },
  "canonicalHashes": {
    "executionRequestHash": "$requestPayloadHash",
    "compilerOutputArtifactSha256": "$compilerOutputArtifactSha256",
    "deterministicVectorHash": "$deterministicVectorHash",
    "deploymentCompilerDigest": "$deploymentCompilerDigest"
  },
  "artifactDigests": {
    "sourceCompileArtifactSha256": "$($compilerOutputArtifactSha256 -replace '^sha256:', '')",
    "compileRequestPayloadSha256": "$requestPayloadHash"
  },
  "fidelity": {
    "level": "semantic-scaffold",
    "cadDerived": false
  }
}
"@ | Set-Content -Path "$packageRoot/manifest.json" -Encoding UTF8

if (-not $packageSucceeded) {
@"
Praxis - Haas VF4 blocked package

Failure reason: $failureReason
Do not execute this package on a machine.
Review logs/failure-report.json, logs/compiler-output-artifact.json, logs/compile-execution-record.json, and logs/package-summary.json.
"@ | Set-Content -Path "$packageRoot/BLOCKED.txt" -Encoding UTF8
}

# Hard fail-closed verifier: package intent/evidence/artifact consistency must hold.
if (-not $SkipIntegrityVerification) {
  $integrityVerifier = "$root/scripts/verify-package-integrity.ps1"
  if (-not (Test-Path $integrityVerifier)) {
    throw "Missing package integrity verifier script: $integrityVerifier"
  }
  & $integrityVerifier -PackageRoot $packageRoot
}

Write-Host "First-cut package generated at: $packageRoot"
