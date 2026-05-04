param(
  [string]$Root = 'C:/dev/Praxis-HaasVF4-Public-Release',
  [string]$CorpusDir = '',
  [int]$Limit = 0,
  [string]$Pattern = '*.apt'
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($CorpusDir)) {
  # If PRAXIS_TEST_ROOT is set (canonical shared testing area), prefer the shared
  # haas-vf4 input corpus at $PRAXIS_TEST_ROOT/inputs/haas-vf4.
  # Falls back to the bundled corpus inside this repo.
  if ($env:PRAXIS_TEST_ROOT -and (Test-Path "$env:PRAXIS_TEST_ROOT/inputs/haas-vf4")) {
    $CorpusDir = "$env:PRAXIS_TEST_ROOT/inputs/haas-vf4"
  } else {
    $CorpusDir = "$Root/test-inputs/apt-corpus"
  }
}

function Convert-ToWslPath([string]$winPath) {
  $normalized = $winPath -replace '\\', '/'
  if ($normalized -match '^([A-Za-z]):/(.*)$') {
    $drive = $matches[1].ToLower()
    $rest = $matches[2]
    return "/mnt/$drive/$rest"
  }
  return $normalized
}

if (-not (Test-Path $CorpusDir)) {
  throw "Corpus directory not found: $CorpusDir"
}

$aptFiles = Get-ChildItem -Path $CorpusDir -Filter $Pattern -Recurse | Sort-Object FullName
if ($Limit -gt 0) {
  $aptFiles = $aptFiles | Select-Object -First $Limit
}

if (-not $aptFiles -or $aptFiles.Count -eq 0) {
  throw "No APT files found in corpus path: $CorpusDir"
}

$scenarioDirWsl = '/mnt/c/dev/praxis-scenarios/haas-vf4-machine-release'
$resultsDir = "$Root/test-output/corpus-runs"
New-Item -ItemType Directory -Path $resultsDir -Force | Out-Null

$rows = @()

foreach ($apt in $aptFiles) {
  $name = [System.IO.Path]::GetFileNameWithoutExtension($apt.Name)
  $stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ')
  $runId = "$stamp-$name"
  $snapshotDir = "$resultsDir/$runId"
  New-Item -ItemType Directory -Path $snapshotDir -Force | Out-Null

  Write-Host "[corpus] Running scenario for $($apt.FullName)"
  $aptWsl = Convert-ToWslPath $apt.FullName
  $scenarioCmd = "cd $scenarioDirWsl && HAAS_H6_APT_FILE='$aptWsl' ./run.sh"
  & wsl bash -lc $scenarioCmd
  $scenarioExit = $LASTEXITCODE

  if ($scenarioExit -eq 0) {
    Write-Host "[corpus] Building package for $($apt.FullName)"
    & "$Root/scripts/generate-first-cut-package.ps1" -Root $Root -AptFile $apt.FullName
    $packageExit = $LASTEXITCODE
  } else {
    $packageExit = -1
  }

  $status = if ($scenarioExit -eq 0 -and $packageExit -eq 0) { 'success' } else { 'failed' }
  if ($status -eq 'success') {
    Copy-Item -Recurse -Force "$Root/test-output/Praxis-Haas-VF4-package/*" $snapshotDir
  }

  $releaseEvidencePath = "$snapshotDir/release-evidence.json"
  $executionRequestHash = ''
  $authorityMode = ''
  if (Test-Path $releaseEvidencePath) {
    $re = Get-Content -Raw $releaseEvidencePath | ConvertFrom-Json
    $executionRequestHash = [string]$re.executionRequestHash
    $authorityMode = [string]$re.authority.mode
  }

  $rows += [pscustomobject]@{
    runId = $runId
    aptFile = $apt.FullName
    status = $status
    scenarioExitCode = $scenarioExit
    packageExitCode = $packageExit
    snapshotDir = $snapshotDir
    executionRequestHash = $executionRequestHash
    authorityMode = $authorityMode
  }
}

$csvPath = "$resultsDir/corpus-results.csv"
$jsonPath = "$resultsDir/corpus-results.json"

$rows | Export-Csv -NoTypeInformation -Path $csvPath -Encoding UTF8
$rows | ConvertTo-Json -Depth 6 | Set-Content -Path $jsonPath -Encoding UTF8

Write-Host "[corpus] Completed $($rows.Count) runs"
Write-Host "[corpus] Results CSV: $csvPath"
Write-Host "[corpus] Results JSON: $jsonPath"