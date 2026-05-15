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

## Current APT samples

- `test-inputs/haas-pocket-smoke.apt` - minimal current-model smoke input.
- `test-inputs/haas-extended-positive-z.apt` - richer multi-tool/current positive-Z success input.
- `test-inputs/haas-work-offset-negative-z.apt` - normal CNC program-space negative-Z input. In Praxis v1 this is expected to compile, while release evidence must state that setup-aware coordinate envelope proof was not performed.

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

## Cross-Repo Testing

The canonical Haas VF-4 APT corpus lives in:

```text
praxis-scenarios/haas-vf4-input-corpus/
```

The corpus manifest defines expected behavior for basic, boundary, complex, and failure cases. Current v1 compatibility scope is explicit: APT is treated as engineering intent, and setup-aware coordinate envelope proof is not performed unless future frozen job setup/tool offset context is supplied.

To run the full cross-repo test suite (fixture runner + golden corpus determinism + baseline integrity):

```powershell
# From praxis-scenarios/testing/tools/
.\run-cross-repo-tests.ps1
```

The local `test-inputs/` files are release-facing smoke samples. The scenario corpus is the shared regression corpus.
