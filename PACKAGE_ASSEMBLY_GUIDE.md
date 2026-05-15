# Praxis Package Assembly & Verification Guide

## Quick Reference: What is `generate-first-cut-package.ps1`?

**Role:** Assembler + Verifier Launcher  
**Does:** Reads compiler-emitted truth, copies to package layout, invokes verifier  
**Does NOT:** Create authority, calculate digests, determine status, recompute determinism  
**Outcome:** Package ready for release council promotion OR error thrown  

---

## Execution Steps (Operator Workflow)

### Step 1: Understand the Truth Production Chain

Before running the script, know that truth is created *upstream*:

```
┌─────────────┐
│  COMPILER   │ ← Creates canonical truth
│             │   • release-evidence.json (authority, status)
│             │   • determinism.json (vector hash)
│             │   • artifact.json (compile output metadata)
│             │   • compile-execution-record.json (deployment ID)
└──────┬──────┘
       │
       ↓
┌─────────────────────────┐
│ SCENARIO ORCHESTRATOR   │ ← Sequences compile, validates success
│                         │
│ (praxis-scenarios/)     │ ← Outputs stored in: out/
└──────┬──────────────────┘
       │
       ↓
┌─────────────────────────────────────────────────────┐
│ PACKAGE ASSEMBLER (generate-first-cut-package.ps1) │ ← YOU ARE HERE
│                                                     │
│ • Reads compiler-emitted files from scenario/out/  │
│ • Copies them to package layout                    │
│ • Assembles manifest.json with truth references   │
│ • INVOKES VERIFIER (step 4)                        │
└──────┬────────────────────────────────────────────┘
       │
       ↓
┌──────────────────────────────┐
│ VERIFIER                     │ ← HARD GATE
│ verify-package-integrity.ps1 │   (promoted only if PASS)
│                              │   (zero mismatches)
│                              │   (authority=governed)
└──────┬───────────────────────┘
       │
       ↓ (if PASS)
┌──────────────────────────┐
│ RELEASE COUNCIL          │ ← Final promotion decision
│ (external authority)     │
└──────────────────────────┘
```

### Step 2: Verify Upstream Compilation Completed

The assembler reads from `praxis-scenarios/compiler-machine-deployment/out/`.  
**Before running the assembler, ensure:**

```powershell
# Check that scenario has run and produced truth files
Test-Path C:/dev/praxis-scenarios/compiler-machine-deployment/out/release-evidence.json
Test-Path C:/dev/praxis-scenarios/compiler-machine-deployment/out/determinism.json
Test-Path C:/dev/praxis-scenarios/compiler-machine-deployment/out/artifact-run2.json
Test-Path C:/dev/praxis-scenarios/compiler-machine-deployment/out/compile-execution-record.json
```

All must return `True`.

### Step 3: Run the Assembler

```powershell
cd C:/dev/Praxis-HaasVF4-Public-Release
.\scripts\generate-first-cut-package.ps1
```

**Expected output on success:**
```
First-cut package generated at: C:/dev/Praxis-HaasVF4-Public-Release/test-output/Praxis-Haas-VF4-package
```

**What it did:**
- ✓ Validated all upstream truth files exist
- ✓ Copied them to package layout
- ✓ Verified copy integrity (SHA256 match)
- ✓ Generated manifest.json (references to canonical hashes, does not recalculate)
- ✓ Generated presentation artifacts (operator docs, FreeCAD launcher)
- ✓ **Invoked verifier and confirmed zero mismatches**

### Step 4: Verify the Verifier Output

The assembler invoked the verifier automatically. Check the result:

```powershell
$report = Get-Content -Raw C:/dev/Praxis-HaasVF4-Public-Release/test-output/Praxis-Haas-VF4-package/logs/package-integrity-check.json | ConvertFrom-Json
$report.passed  # Must be: True
$report.mismatchCount  # Must be: 0
```

If either condition fails, do NOT promote to release council.

---

## Understanding the Package Structure

After successful assembly, you have:

```
Praxis-Haas-VF4-package/
├── mcd/                              # Machine compile data
│   ├── haas-pocket-smoke.nc          # Compiled output
│   └── machine-compile-data.json      # Metadata (if succeeded)
│
├── logs/                             # Evidence files (canonical truth)
│   ├── compiler-output-artifact.json      # From compiler
│   ├── compile-execution-record.json      # From compiler
│   ├── compile-request.governed.json      # From scenario
│   ├── determinism.json                   # From compiler
│   ├── failure-report.json                # (if blocked)
│   ├── package-summary.json               # Derived presentation
│   ├── package-integrity-check.json       # VERIFIER OUTPUT (hard gate)
│   └── freecad-launch.log                 # (if FreeCAD used)
│
├── freecad/                          # Visual tooling (NON-AUTHORITATIVE)
│   ├── launch_freecad_macro.bat
│   ├── macro/
│   │   └── praxis_haas_vf4_macro.FCMacro
│   └── NON_AUTHORITATIVE_VISUAL_TOOLING.txt
│
├── operator/                         # Operator-facing docs
│   ├── operator-quickstart.md
│   └── blocked-run-guidance.md       # (if blocked)
│
├── release-evidence.json             # CANONICAL TRUTH (from compiler)
├── manifest.json                     # ARTIFACT INDEX (references canonical)
├── LIMITATIONS.md                    # Fidelity boundary
├── BLOCKED.txt                       # (if blocked)
└── README.md                         # (if present)
```

---

## Critical Truth Boundaries

### What Is Canonical Truth?

Canonical truth files are **created upstream by the compiler**:

- **`release-evidence.json`** — Authority mode, validation result, determinism status, package status
- **`determinism.json`** — Vector hash, request payload hash
- **`logs/compiler-output-artifact.json`** — Compile output metadata, validation checks
- **`logs/compile-execution-record.json`** — Deployment compiler identity

**This assembler script does NOT modify or recalculate these files.**

### What Is Manifest.json?

**`manifest.json`** is an **artifact index** assembled by this script.  
It contains:
- References (paths) to canonical truth files (e.g., `"releaseEvidence": "release-evidence.json"`)
- **Copies of hash values from canonical files** (not recalculated)
- `canonicalTruthRefs` section listing where to find each truth file
- `canonicalHashes` section listing hash values read from upstream (not recomputed)

**Key point:** The assembler reads these hashes from upstream files and references them in manifest.json. It never recalculates or regenerates them.

---

## Failure Scenarios

### Scenario A: Assembler Throws Error

Example:
```
throw "Missing compiler-emitted release evidence: C:/dev/praxis-scenarios/compiler-machine-deployment/out/release-evidence.json"
```

**Interpretation:** Upstream compilation did not complete or produced incomplete truth.

**Action:**
1. Verify scenario orchestration completed successfully
2. Check `praxis-scenarios/compiler-machine-deployment/out/` for all required files
3. Re-run scenario if necessary
4. Re-run assembler

### Scenario B: Verifier Reports Mismatches

Example:
```json
{
  "passed": false,
  "mismatchCount": 1,
  "mismatches": [
    {
      "code": "artifact-hash-manifest-mismatch",
      "message": "manifest sourceCompileArtifactSha256 does not match packaged compiler output artifact hash"
    }
  ]
}
```

**Interpretation:** Package truth is internally inconsistent. Do NOT promote.

**Action:**
1. Review the mismatch code and message carefully
2. Check the referenced files in `logs/`
3. Escalate to engineering — this indicates a data integrity issue
4. DO NOT proceed to release council

### Scenario C: Package Marked as Blocked

Example: `BLOCKED.txt` exists in package root.

**Interpretation:** Upstream compilation failed but produced a blocked-package output (intentional safety behavior).

**Action:**
1. Read `operator/blocked-run-guidance.md`
2. Read `logs/failure-report.json`
3. Review `logs/compiler-output-artifact.json` validation checks
4. Escalate to engineering if reason is unclear
5. DO NOT execute machine code from this package

---

## Promotion Decision Checklist

### Before Promoting Package to Release Council

- [ ] Assembler script completed without error
- [ ] `logs/package-integrity-check.json` has `"passed": true`
- [ ] `logs/package-integrity-check.json` has `"mismatchCount": 0`
- [ ] `release-evidence.json` has `"authority": { "mode": "governed" }`
- [ ] `release-evidence.json` has `"authority": { "nonGovernedExecution": false }`
- [ ] `release-evidence.json` has `"authority": { "admissibilityPassed": true }`
- [ ] `release-evidence.json` has `"authority": { "validationPassed": true }`
- [ ] `package-summary.json` has `"packageStatus": "success"` (if execution expected)
- [ ] No `BLOCKED.txt` file exists at package root
- [ ] Operator has reviewed `LIMITATIONS.md` and `operator-quickstart.md`

**If ALL checks pass:** Package is eligible for release council promotion.  
**If ANY check fails:** Package is NOT eligible. Escalate to engineering.

---

## Developer Context: What NOT to Modify

### Never Modify These Files in This Script

1. **Authority determination** — Read from `release-evidence.json`, never infer
2. **Digest calculation** — Read from `release-evidence.json` or `compile-execution-record.json`, never recalculate
3. **Status determination** — Read from `release-evidence.json`, never infer
4. **Determinism handling** — Read from `determinism.json`, never recompute

### Why?

These are **truth creation responsibilities**. They belong upstream in the **compiler** and **scenario orchestrator**. Moving them downstream breaks the single-responsibility boundary that makes governance enforceable.

---

## Architecture Principle

> **Move truth creation to truth owner, not truth format.**

- **Compiler owns:** Authority determination, validation, determinism computation
- **Scenario owns:** Compile orchestration, success validation
- **Assembler owns:** File copying, layout assembly, manifest indexing
- **Verifier owns:** Evidence consistency enforcement (hard gate)
- **Operator owns:** Release decision (external authority)

This assembler script exemplifies the **assembler** role and nothing more.

---

## References

- [generate-first-cut-package.ps1](./generate-first-cut-package.ps1) — The assembler script (see OPERATIONAL ROLE section)
- [verify-package-integrity.ps1](./verify-package-integrity.ps1) — The verifier (hard fail-closed gate)
- [praxis-scenarios/compiler-machine-deployment/](../praxis-scenarios/compiler-machine-deployment/) — Truth production pipeline
- [praxis-compiler/](../praxis-compiler/) — Compiler (owns authority, validation, determinism)
- [LIMITATIONS.md](./LIMITATIONS.md) — Package fidelity boundary

---

**Last Updated:** 2026-05-12  
**Version:** SR-P2-1 (Shim Reduction Phase 2)
