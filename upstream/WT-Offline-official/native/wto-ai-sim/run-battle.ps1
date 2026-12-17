<#
  Runs one simulated ground battle from a scenario file (das\sim\sim_scenario.das) and saves its
  trace where the AI lab lists simulator runs (build\sim-runs, apps\ai-lab "simDir").

    powershell -NoProfile -ExecutionPolicy Bypass -File native\wto-ai-sim\run-battle.ps1 -Scenario <file.json>

  The AI lab's "模拟一局" panel writes scenarios (build\sim-runs\*.scenario.json) and runs them
  itself; this script reruns one, e.g. after changing the AI scripts. Needs build\daslang from
  native\wto-ai-sim\build.ps1 and the tuning constants from `node scripts/build-sim-config.ts`.
  daslang runs inside build\ because it writes its module cache (.cache\daslang) into the current
  folder.
#>
param([Parameter(Mandatory = $true)][string]$Scenario)
$ErrorActionPreference = 'Stop'

$repo = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$build = Join-Path $repo 'build'
$daslang = Join-Path $build 'daslang\bin\daslang.exe'
if (-not (Test-Path $daslang)) { throw "daslang not found: run native\wto-ai-sim\build.ps1 first" }
if (-not (Test-Path (Join-Path $build 'wto-ai-sim\wto_ai_config_common.das'))) {
  throw 'tuning constants not found: run node scripts/build-sim-config.ts first'
}
$scenarioPath = (Resolve-Path $Scenario).Path

$runs = Join-Path $build 'sim-runs'
New-Item -ItemType Directory -Force $runs | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$name = [IO.Path]::GetFileNameWithoutExtension($scenarioPath) -replace '\.scenario$', ''
$out = Join-Path $runs "$stamp-rerun-$name.simlog"
$project = Join-Path $PSScriptRoot 'das\sim.das_project'
$script = Join-Path $PSScriptRoot 'das\run_battle.das'

Push-Location $build
try {
  & $daslang -v1syntax -project $project $script -- --scenario $scenarioPath | Out-File -Encoding utf8 $out
  if ($LASTEXITCODE -ne 0) { throw "daslang failed with $LASTEXITCODE" }
} finally {
  Pop-Location
}
Select-String -Path $out -Pattern 'WTO_SIM\|(END|FAILED)' | ForEach-Object { $_.Line }
Write-Output $out
