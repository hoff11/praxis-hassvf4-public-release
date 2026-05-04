# Praxis Haas VF4 Public Release Workspace

This folder is the canonical workspace for RC-0 / controlled beta release packaging.

The package authority model is explicit:

1. `release-evidence.json` is the top-level package truth record.
2. `logs/compiler-output-artifact.json` and `logs/compile-execution-record.json` are first-class governed evidence.
3. `logs/operator-summary.json` and `logs/diagnostics-summary.json` are derived summaries.
4. `freecad/` is convenience tooling and is explicitly non-authoritative.

## Fixed paths

- Test inputs: C:/dev/Praxis-HaasVF4-Public-Release/test-inputs
- Test outputs: C:/dev/Praxis-HaasVF4-Public-Release/test-output
- Local run logs: C:/dev/Praxis-HaasVF4-Public-Release/logs

## Baseline test file

- test-inputs/haas-pocket-smoke.apt

## Added machine inputs

- test-inputs/VF-4_STEP_2019-01.STEP
- test-inputs/macros/ (placeholder folder)

Use this folder for release smoke test input/output artifacts and RC collateral assembly.

## Using More APT Inputs (Corpus Mode)

To qualify behavior across multiple inputs, run the corpus driver:

```powershell
Set-Location C:/dev/Praxis-HaasVF4-Public-Release
./scripts/run-apt-corpus.ps1
```

Optional quick subset run:

```powershell
./scripts/run-apt-corpus.ps1 -Limit 3
```

Outputs are written under:

- `test-output/corpus-runs/` (per-input package snapshots)
- `test-output/corpus-runs/corpus-results.csv`
- `test-output/corpus-runs/corpus-results.json`

## Cross-Repo Testing (PRAXIS_TEST_ROOT)

The canonical APT corpus lives in `praxis-scenarios/testing/inputs/haas-vf4/apt-corpus/`. When `PRAXIS_TEST_ROOT` is set, `run-apt-corpus.ps1` automatically resolves the corpus from there instead of the local `test-inputs/apt-corpus/` fallback.

To run the full cross-repo test suite (fixture runner + golden corpus determinism + baseline integrity):

```powershell
# From praxis-scenarios/testing/tools/
.\run-cross-repo-tests.ps1
```

The local `test-inputs/apt-corpus/` copy is retained per D-037 (copy-first, no-removal until scenario CI is green).
