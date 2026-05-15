# Package Assembly Quick Reference

## What Does `generate-first-cut-package.ps1` Do?

```
Input:  Compiler-emitted truth files from praxis-scenarios/compiler-machine-deployment/out/
        ├─ release-evidence.json    (canonical)
        ├─ determinism.json         (canonical)
        ├─ artifact-run2.json        (canonical)
        └─ compile-execution-record.json (canonical)

Process:
    1. Validate all upstream files exist
    2. Copy to package layout (verify byte-for-byte match)
    3. Assemble manifest.json with references to canonical hashes
    4. Generate presentation artifacts (docs, FreeCAD launcher)
    5. INVOKE VERIFIER (hard fail-closed gate)

Output: Praxis-Haas-VF4-package/ 
        └─ PASS (zero mismatches, authority=governed, nonGovernedExecution=false)
           OR
        └─ ERROR thrown (packaging or verification failed)
```

---

## What Does It NOT Do?

| Task | Owner | NOT This Script |
|------|-------|-----------------|
| Determine authority mode | Compiler | ✗ Reads from release-evidence.json |
| Calculate digests | Compiler | ✗ Reads from release-evidence.json |
| Determine package status | Compiler | ✗ Reads from release-evidence.json |
| Infer determinism | Compiler | ✗ Reads from determinism.json |
| Validate compilation logic | Compiler | ✗ Compiler validates, script reads result |
| Orchestrate compile | Scenario | ✗ Scenario orchestrates, script reads output |
| Enforce consistency | Verifier | ✗ Verifier enforces, script invokes it |

---

## Single Responsibility: Assembler

```
This script is the ASSEMBLY LAYER.

┌─────────────────────────────────────────────────────────────┐
│ TRUTH PRODUCTION (Compiler + Scenario)                      │
│ Creates canonical evidence files                             │
└────────────────────┬────────────────────────────────────────┘
                     │ (upstream truth)
                     ↓
┌─────────────────────────────────────────────────────────────┐
│ ASSEMBLY LAYER (generate-first-cut-package.ps1)            │ ← YOU
│ Copies files, assembles layout, invokes verifier            │
│ Does NOT mutate truth                                        │
└────────────────────┬────────────────────────────────────────┘
                     │ (assembled package + verifier result)
                     ↓
┌─────────────────────────────────────────────────────────────┐
│ VERIFICATION GATE (verify-package-integrity.ps1)            │
│ Hard fail-closed: promotion only if zero mismatches         │
└────────────────────┬────────────────────────────────────────┘
                     │ (pass/fail)
                     ↓
┌─────────────────────────────────────────────────────────────┐
│ RELEASE COUNCIL (external authority)                        │
│ Makes final promotion decision                              │
└─────────────────────────────────────────────────────────────┘
```

---

## How to Use (Operator)

```powershell
# 1. Verify upstream compilation completed
Test-Path C:/dev/praxis-scenarios/compiler-machine-deployment/out/release-evidence.json
# Expected: True

# 2. Run assembler
cd C:/dev/Praxis-HaasVF4-Public-Release
.\scripts\generate-first-cut-package.ps1

# 3. Check verifier result
$report = Get-Content -Raw ./test-output/Praxis-Haas-VF4-package/logs/package-integrity-check.json | ConvertFrom-Json
$report.passed  # Must be: True
$report.mismatchCount  # Must be: 0

# 4. Review package
Get-Content ./test-output/Praxis-Haas-VF4-package/manifest.json | ConvertFrom-Json
Get-Content ./test-output/Praxis-Haas-VF4-package/release-evidence.json | ConvertFrom-Json
```

---

## Developer: Do NOT Add

| Feature | Why Not | Where It Belongs |
|---------|---------|------------------|
| Authority inference | Violates single responsibility | Compiler |
| Digest recalculation | Violates single responsibility | Compiler |
| Status determination | Violates single responsibility | Compiler |
| Determinism inference | Violates single responsibility | Compiler |
| Validation logic | Already belongs upstream | Compiler |
| Orchestration | Already belongs upstream | Scenario |

---

## Truth Boundaries

**Canonical (Immutable in This Script):**
- `release-evidence.json` — Authority, status, determinism
- `determinism.json` — Vector hash, request hash
- `compiler-output-artifact.json` — Compile metadata, validation checks
- `compile-execution-record.json` — Deployment compiler ID

**Assembled (References Only):**
- `manifest.json` — Copied hashes from canonical sources (not recalculated)
- `package-summary.json` — Derived view (reads canonical, assembles for operator)

**Generated (Presentation Only):**
- `operator-quickstart.md` — Operator docs
- `launch_freecad_macro.bat` — Visual tooling launcher (NON-AUTHORITATIVE)
- `machine-compile-data.json` — Metadata snapshot (if succeeded)

---

## Failure Modes

| Error | Cause | Action |
|-------|-------|--------|
| "Missing compiler-emitted release evidence" | Upstream didn't complete | Re-run scenario |
| Verifier reports mismatch | Data integrity issue | Escalate to engineering |
| `BLOCKED.txt` exists | Compile failed intentionally | Read failure-report.json |
| Non-zero exit code | Script validation failed | Check PowerShell output |

---

## Key Principle

> **Move truth creation to truth owner, not truth format.**

This assembler owns one thing: **copying files into package layout**.  
It does NOT own authority, digests, status, determinism, or validation.

---

**File:** `Praxis-HaasVF4-Public-Release/scripts/PACKAGE_ASSEMBLY_QUICK_REF.md`  
**Architecture Phase:** SR-P2-1 (Shim Reduction)  
**Version:** 2026-05-12
