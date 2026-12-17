#!/usr/bin/env pwsh
<#
.SYNOPSIS
  Independent end-to-end verification for the local War Thunder offline deployment (task-4).
.DESCRIPTION
  Drives scripts/wt.ps1 through an isolated verification configuration and work root.
  Does not edit scripts/, config/, compat/, upstream/, runtime/, or the stock game directory.
  Evidence is written under reports/verify-artifacts/.
#>
[CmdletBinding()]
param(
  [string]$RepoRoot = '',
  [string]$GameDir = 'E:\WarThunder',
  [string]$WorkRoot = '',
  [int]$BasePort = 0,
  [string]$BaseConfig = '',
  [string]$UpstreamDir = '',
  [string]$PatchSetDir = '',
  [string]$ExpectedCommit = '',
  [string]$ArtifactsDir = '',
  [switch]$KeepWorkRoot
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not $RepoRoot) { $RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path }
$RepoRoot = (Resolve-Path -LiteralPath $RepoRoot).Path
$GameDir = [IO.Path]::GetFullPath($GameDir)
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
if (-not $ArtifactsDir) { $ArtifactsDir = Join-Path $RepoRoot 'reports\verify-artifacts' }
$ArtifactsDir = [IO.Path]::GetFullPath($ArtifactsDir)
New-Item -ItemType Directory -Force -Path $ArtifactsDir | Out-Null

$ControlScript = Join-Path $RepoRoot 'scripts\wt.ps1'
if (-not $BaseConfig) { $BaseConfig = Join-Path $RepoRoot 'config\wt-private.json' }
$BaseConfig = [IO.Path]::GetFullPath($BaseConfig)
$BaseCfgPreview = $null
if (Test-Path -LiteralPath $BaseConfig) {
  try { $BaseCfgPreview = Get-Content -Raw -Encoding UTF8 $BaseConfig | ConvertFrom-Json -AsHashtable -Depth 30 } catch { $BaseCfgPreview = $null }
}
function Resolve-VerifyRepoPath {
  param([string]$Value, [string]$Fallback)
  if ([string]::IsNullOrWhiteSpace($Value)) { return $Fallback }
  $expanded = [Environment]::ExpandEnvironmentVariables($Value)
  if ([IO.Path]::IsPathRooted($expanded)) { return [IO.Path]::GetFullPath($expanded) }
  return [IO.Path]::GetFullPath((Join-Path $RepoRoot $expanded))
}
$previewPaths = if ($BaseCfgPreview -and $BaseCfgPreview.ContainsKey('paths')) { $BaseCfgPreview['paths'] } else { @{} }
$previewUpstreamCfg = if ($BaseCfgPreview -and $BaseCfgPreview.ContainsKey('upstream')) { $BaseCfgPreview['upstream'] } else { @{} }
$previewClientCfg = if ($BaseCfgPreview -and $BaseCfgPreview.ContainsKey('client')) { $BaseCfgPreview['client'] } else { @{} }
$Upstream = if ($UpstreamDir) { [IO.Path]::GetFullPath($UpstreamDir) } else { Resolve-VerifyRepoPath ([string]$previewPaths['upstream']) (Join-Path $RepoRoot 'upstream\WT-Offline-official') }
$PatchSet = if ($PatchSetDir) { [IO.Path]::GetFullPath($PatchSetDir) } else { Resolve-VerifyRepoPath ([string]$previewPaths['patches']) (Join-Path $RepoRoot 'compat\patches-263') }
$ExpectedUpstreamCommit = if ($ExpectedCommit) { $ExpectedCommit } elseif ($previewUpstreamCfg -and $previewUpstreamCfg['expectedCommit']) { [string]$previewUpstreamCfg['expectedCommit'] } else { '755f9844f44ca561da462b5686e417d11bcf597f' }
$ExpectedGameVersion = if ($previewClientCfg -and $previewClientCfg['expectedVersion']) { [string]$previewClientCfg['expectedVersion'] } else { '2.63.0.13' }
$VenvPython = Join-Path $RepoRoot '.venv\Scripts\python.exe'
$SqExe = Join-Path $RepoRoot 'build\quirrel-cli\bin\Release\sq.exe'
$PwshExe = Join-Path $PSHOME 'pwsh.exe'

if (-not $WorkRoot) {
  $drive = [IO.Path]::GetPathRoot($RepoRoot)
  $WorkRoot = Join-Path $drive ("wt-verifier-e2e-" + $stamp)
}
$WorkRoot = [IO.Path]::GetFullPath($WorkRoot)
if (Test-Path -LiteralPath $WorkRoot) { throw "WorkRoot already exists; choose a fresh path: $WorkRoot" }

$TestConfig = Join-Path $WorkRoot 'verify-config.json'
$TestGameCopy = Join-Path $WorkRoot 'game-copy'
$TestDataDir = Join-Path $WorkRoot 'data'
$TestBackups = Join-Path $WorkRoot 'backups'
$TestState = Join-Path $WorkRoot 'state'
$TestLogs = Join-Path $WorkRoot 'logs'
$TestTmp = Join-Path $WorkRoot 'tmp'
$BackupZip = Join-Path $WorkRoot 'verify-backup.zip'
$StockCoreFiles = @('win64\aces.exe', 'gui.vromfs.bin', 'aces.vromfs.bin', 'char.vromfs.bin')

$script:Results = [System.Collections.Generic.List[object]]::new()
$script:Transcript = [System.Collections.Generic.List[string]]::new()
$script:Fatal = $null
$script:ServiceRunning = $false
$overridePort = 0
$configPort = 27015
$zipEntries = @()

function Add-Log {
  param([string]$Text)
  $line = (Get-Date -Format 'HH:mm:ss') + ' ' + $Text
  $script:Transcript.Add($line) | Out-Null
  Write-Host $line
}

function Add-Check {
  param([string]$Id, [string]$Name, [bool]$Passed, [string]$Evidence)
  $status = if ($Passed) { 'PASS' } else { 'FAIL' }
  $script:Results.Add([pscustomobject]@{ id = $Id; name = $Name; passed = $Passed; status = $status; evidence = $Evidence }) | Out-Null
  Write-Host ("[{0}] {1} {2} :: {3}" -f $status, $Id, $Name, $Evidence)
}

function Write-Artifact {
  param([string]$Name, [string]$Text)
  $path = Join-Path $ArtifactsDir $Name
  Set-Content -LiteralPath $path -Value $Text -Encoding UTF8
  return $path
}

function Get-FreeTcpPort {
  $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
  $listener.Start()
  try { return ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port } finally { $listener.Stop() }
}

function Get-CoreHashes {
  param([string]$Root)
  $table = [ordered]@{}
  foreach ($rel in $StockCoreFiles) {
    $p = Join-Path $Root $rel
    if (Test-Path -LiteralPath $p) { $table[$rel] = (Get-FileHash -Algorithm SHA256 -LiteralPath $p).Hash } else { $table[$rel] = $null }
  }
  return $table
}

function Invoke-ProcessCaptured {
  param([string]$FilePath, [string[]]$Arguments, [int]$TimeoutSeconds = 300, [string]$WorkingDirectory = $RepoRoot)
  $psi = [System.Diagnostics.ProcessStartInfo]::new()
  $psi.FileName = $FilePath
  foreach ($a in $Arguments) { [void]$psi.ArgumentList.Add([string]$a) }
  $psi.WorkingDirectory = $WorkingDirectory
  $psi.UseShellExecute = $false
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.CreateNoWindow = $true
  $p = [System.Diagnostics.Process]::new()
  $p.StartInfo = $psi
  [void]$p.Start()
  $outTask = $p.StandardOutput.ReadToEndAsync()
  $errTask = $p.StandardError.ReadToEndAsync()
  $finished = $p.WaitForExit($TimeoutSeconds * 1000)
  if (-not $finished) {
    try { $p.Kill($true) } catch {}
    $out = $outTask.GetAwaiter().GetResult()
    $err = $errTask.GetAwaiter().GetResult()
    return [pscustomobject]@{ ExitCode = -999; Stdout = $out; Stderr = $err; TimedOut = $true }
  }
  $p.WaitForExit()
  return [pscustomobject]@{ ExitCode = $p.ExitCode; Stdout = $outTask.GetAwaiter().GetResult(); Stderr = $errTask.GetAwaiter().GetResult(); TimedOut = $false }
}

function Invoke-Control {
  param([string[]]$CommandArgs, [int]$TimeoutSeconds = 300)
  $all = @('-NoProfile', '-File', $ControlScript) + $CommandArgs
  return Invoke-ProcessCaptured -FilePath $PwshExe -Arguments $all -TimeoutSeconds $TimeoutSeconds -WorkingDirectory $RepoRoot
}

function Save-ControlEvidence {
  param([string]$Stage, $Result, [bool]$Show = $false)
  [void](Write-Artifact ("e2e-" + $Stage + ".stdout.txt") $Result.Stdout)
  [void](Write-Artifact ("e2e-" + $Stage + ".stderr.txt") $Result.Stderr)
  if ($Show) {
    if ($Result.Stdout.Trim()) { Add-Log ("[" + $Stage + " stdout] " + $Result.Stdout.Trim()) }
    if ($Result.Stderr.Trim()) { Add-Log ("[" + $Stage + " stderr] " + $Result.Stderr.Trim()) }
  }
}

function ConvertFrom-ControlJson {
  param($Result)
  try { return ($Result.Stdout | ConvertFrom-Json -ErrorAction Stop) } catch { return $null }
}

function Invoke-LocalHttp {
  param([string]$Method, [string]$Url, [hashtable]$Headers = @{}, [string]$ContentType = '', [string]$Body = '')
  $params = @{ Uri = $Url; Method = $Method; NoProxy = $true; SkipHttpErrorCheck = $true; TimeoutSec = 10 }
  if ($Headers.Count -gt 0) { $params.Headers = $Headers }
  if ($ContentType) { $params.ContentType = $ContentType }
  if ($null -ne $Body -and $Body -ne '') { $params.Body = $Body }
  return Invoke-WebRequest @params
}

function Get-ListenerRows {
  param([int]$Port)
  return @(Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue)
}

function Wait-NoListener {
  param([int]$Port, [int]$Seconds = 15)
  $deadline = (Get-Date).AddSeconds($Seconds)
  while ((Get-Date) -lt $deadline) {
    if (@(Get-ListenerRows -Port $Port).Count -eq 0) { return $true }
    Start-Sleep -Milliseconds 300
  }
  return (@(Get-ListenerRows -Port $Port).Count -eq 0)
}

function Invoke-LoginAttempt {
  param([int]$Port, [string]$Login, [string]$Password)
  $body = 'login=' + [uri]::EscapeDataString($Login) + '&password=' + [uri]::EscapeDataString($Password) + '&v=2'
  $resp = Invoke-LocalHttp -Method POST -Url ('http://127.0.0.1:' + $Port + '/login.php') -ContentType 'application/x-www-form-urlencoded' -Body $body
  $json = $null
  try { $json = $resp.Content | ConvertFrom-Json -AsHashtable } catch {}
  return [pscustomobject]@{ StatusCode = $resp.StatusCode; Json = $json; Raw = $resp.Content }
}

function Test-StockUnchanged {
  param([string]$Stage)
  $after = Get-CoreHashes -Root $GameDir
  $same = $true
  foreach ($k in $StockBefore.Keys) { if ($StockBefore[$k] -ne $after[$k]) { $same = $false } }
  Add-Check 'P0-1b' ("原版核心文件哈希未变化 (" + $Stage + ")") $same ("aces=" + $after['win64\aces.exe'] + "; gui=" + $after['gui.vromfs.bin'])
  return $same
}

Add-Log ("Independent verification started. Repo=" + $RepoRoot + " Game=" + $GameDir + " WorkRoot=" + $WorkRoot)
$StockBefore = Get-CoreHashes -Root $GameDir
$exitCode = 1

try {
  New-Item -ItemType Directory -Force -Path $WorkRoot | Out-Null

  # ---------- P0: static prerequisites ----------
  $baseFiles = @($ControlScript, (Join-Path $RepoRoot 'scripts\WtPrivate.psm1'), $BaseConfig, $SqExe, $VenvPython, (Join-Path $Upstream 'packages\patcher\src\index.ts'))
  $missingBase = @($baseFiles | Where-Object { -not (Test-Path -LiteralPath $_) })
  Add-Check 'P0-0' '控制面与验证工具文件存在' ($missingBase.Count -eq 0) ("missing=" + ($missingBase -join ', '))
  if ($missingBase.Count -gt 0) { throw 'Required control-plane files are missing: ' + ($missingBase -join ', ') }

  $docsPresent = (Test-Path -LiteralPath (Join-Path $RepoRoot 'README.md')) -and (Test-Path -LiteralPath (Join-Path $RepoRoot 'docs'))
  Add-Check 'P0-7' 'README.md 与 docs/ 存在' $docsPresent ("README=" + (Test-Path -LiteralPath (Join-Path $RepoRoot 'README.md')) + "; docs=" + (Test-Path -LiteralPath (Join-Path $RepoRoot 'docs')))

  $upstreamLock = Get-Content -Raw -Encoding UTF8 (Join-Path $Upstream '.upstream-source.json') | ConvertFrom-Json
  $lockPropNames = @($upstreamLock.PSObject.Properties.Name)
  $lockInfo = if ($lockPropNames -contains 'commit_date') { [string]$upstreamLock.commit_date } elseif ($lockPropNames -contains 'note') { [string]$upstreamLock.note } else { '' }
  Add-Check 'P0-1' '官方上游锁' ($upstreamLock.commit -eq $ExpectedUpstreamCommit -and (Test-Path (Join-Path $Upstream 'LICENSE'))) ("commit=" + $upstreamLock.commit + "; expected=" + $ExpectedUpstreamCommit + "; info=" + $lockInfo + "; source=" + $upstreamLock.source)

  $exeDefs = @(Get-ChildItem -Path (Join-Path $PatchSet 'exe') -Recurse -File -Filter 'patch.jsonc').Count
  $guiDefs = @(Get-ChildItem -Path (Join-Path $PatchSet 'gui') -Recurse -File -Filter 'patch.jsonc').Count
  $nativeDefs = @(Get-ChildItem -Path (Join-Path $PatchSet 'native') -File -Filter '*.jsonc').Count
  $recordFile = Join-Path $PatchSet ('versions\' + $ExpectedGameVersion + '.jsonc')
  $recordPresent = Test-Path -LiteralPath $recordFile
  $expectedCounts = if ($previewUpstreamCfg -and $previewUpstreamCfg['expectedPatchCounts']) { $previewUpstreamCfg['expectedPatchCounts'] } else { @{ exe = 14; gui = 50; native = 23 } }
  $expectedExe = [int]$expectedCounts['exe']; $expectedGui = [int]$expectedCounts['gui']; $expectedNative = [int]$expectedCounts['native']
  Add-Check 'P0-4' ('补丁集结构与 ' + $ExpectedGameVersion + ' 版本记录存在') ($exeDefs -eq $expectedExe -and $guiDefs -eq $expectedGui -and $nativeDefs -eq $expectedNative -and $recordPresent) ("exe=" + $exeDefs + "/" + $expectedExe + "; gui=" + $guiDefs + "/" + $expectedGui + "; native=" + $nativeDefs + "/" + $expectedNative + "; record=" + $recordPresent + "; patchSet=" + $PatchSet)

  $cfg = Get-Content -Raw -Encoding UTF8 $BaseConfig | ConvertFrom-Json -AsHashtable
  if (-not $cfg.ContainsKey('paths') -or -not ($cfg['paths'] -is [System.Collections.IDictionary])) { throw 'config paths object missing' }
  if (-not $cfg.ContainsKey('server') -or -not ($cfg['server'] -is [System.Collections.IDictionary])) { throw 'config server object missing' }
  $configPort = [int]$cfg['server']['port']
  $cfg['paths']['upstream'] = $Upstream
  $cfg['paths']['stockGame'] = $GameDir
  $cfg['paths']['gameCopy'] = $TestGameCopy
  $cfg['paths']['dataDir'] = $TestDataDir
  $cfg['paths']['backupsDir'] = $TestBackups
  $cfg['paths']['stateDir'] = $TestState
  $cfg['paths']['logsDir'] = $TestLogs
  $cfg['paths']['tmpDir'] = $TestTmp
  $cfg['paths']['patches'] = $PatchSet
  $cfg['paths']['nativeDir'] = Join-Path $Upstream 'build\native'
  $configPort = Get-FreeTcpPort
  if ($BasePort -gt 0) { $overridePort = $BasePort } else { $overridePort = Get-FreeTcpPort }
  while ($overridePort -eq $configPort) { $overridePort = Get-FreeTcpPort }
  while ($configPort -eq $overridePort) { $configPort = Get-FreeTcpPort }
  $cfg['server']['port'] = $configPort
  $cfg | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $TestConfig -Encoding UTF8
  Add-Log ("Wrote isolated verification config: " + $TestConfig + " configuredPort=" + $configPort)
  Add-Log ("Ports: configDefault=" + $configPort + " override=" + $overridePort)

  # ---------- P1: patch readiness ----------
  $nodePatchJson = Join-Path $ArtifactsDir 'e2e-patchset.json'
  $pyPatchJson = Join-Path $ArtifactsDir 'e2e-exe-gui.json'
  $nodeCheck = Invoke-ProcessCaptured -FilePath 'node' -Arguments @('tools/verify/check-patchset.mjs', '--repo', $RepoRoot, '--game', $GameDir, '--patches', $PatchSet, '--expect-version', $ExpectedGameVersion, '--require-record', '--json-out', $nodePatchJson) -TimeoutSeconds 180
  [void](Write-Artifact 'e2e-patchset.stdout.txt' $nodeCheck.Stdout)
  [void](Write-Artifact 'e2e-patchset.stderr.txt' $nodeCheck.Stderr)
  $nodeInfo = $null
  if (Test-Path -LiteralPath $nodePatchJson) { $nodeInfo = Get-Content -Raw -Encoding UTF8 $nodePatchJson | ConvertFrom-Json }
  $nodePass = ($nodeCheck.ExitCode -eq 0 -and $null -ne $nodeInfo -and $nodeInfo.ok -eq $true)
  $nodeEvidence = if ($nodeInfo) { "version=$($nodeInfo.gameVersion); exe=$($nodeInfo.counts.exe.ready)/$($nodeInfo.counts.exe.total); gui=$($nodeInfo.counts.gui.ready)/$($nodeInfo.counts.gui.total); native=$($nodeInfo.counts.native.ready)/$($nodeInfo.counts.native.total); unavailable=$($nodeInfo.unavailableCount); recordMatches=$($nodeInfo.record.matches)" } else { 'no JSON output' }
  Add-Check 'P1-1' '官方 Node checkGameBuild 全量命中且记录一致' $nodePass ("exit=" + $nodeCheck.ExitCode + "; " + $nodeEvidence)

  $pyCheck = Invoke-ProcessCaptured -FilePath $VenvPython -Arguments @('tools/verify/check-wt-exe-gui.py', '--repo', $RepoRoot, '--game', $GameDir, '--patches', $PatchSet, '--sq', $SqExe, '--json-out', $pyPatchJson) -TimeoutSeconds 300
  [void](Write-Artifact 'e2e-exe-gui.stdout.txt' $pyCheck.Stdout)
  [void](Write-Artifact 'e2e-exe-gui.stderr.txt' $pyCheck.Stderr)
  $pyInfo = $null
  if (Test-Path -LiteralPath $pyPatchJson) { $pyInfo = Get-Content -Raw -Encoding UTF8 $pyPatchJson | ConvertFrom-Json }
  $pyPass = ($pyCheck.ExitCode -eq 0 -and $null -ne $pyInfo -and $pyInfo.ok -eq $true)
  $pyEvidence = if ($pyInfo) { "exe=$($pyInfo.exe.ready)/$($pyInfo.exe.definitions); guiFiles=$($pyInfo.gui.filesChecked); guiErrors=$($pyInfo.gui.errors.Count); sourceProblems=$($pyInfo.exe.sourceProblems.Count)" } else { 'no JSON output' }
  Add-Check 'P1-2/3' 'Python wtotools 独立 EXE/GUI 复核' $pyPass ("exit=" + $pyCheck.ExitCode + "; " + $pyEvidence)

  if (-not $nodePass) {
    $doctorBlocked = Invoke-Control -CommandArgs @('doctor', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 180
    Save-ControlEvidence -Stage 'doctor-blocked' -Result $doctorBlocked -Show $false
    $blockedInfo = ConvertFrom-ControlJson -Result $doctorBlocked
    $blockedReady = if ($blockedInfo) { $blockedInfo.ready } else { 'null' }
    Add-Check 'GATE' '适配未完成时 doctor 阻断且不构建' ($doctorBlocked.ExitCode -eq 1 -and $null -ne $blockedInfo -and $blockedInfo.ready -eq $false) ("exit=" + $doctorBlocked.ExitCode + "; ready=" + $blockedReady)
    throw 'Patch readiness checks failed; full end-to-end stages did not run.'
  }

  Test-StockUnchanged -Stage 'after patch checks' | Out-Null

  $doctor = Invoke-Control -CommandArgs @('doctor', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 180
  Save-ControlEvidence -Stage 'doctor' -Result $doctor -Show $false
  $doctorInfo = ConvertFrom-ControlJson -Result $doctor
  $doctorVersion = if ($doctorInfo) { $doctorInfo.compatibility.gameVersion } else { 'null' }
  $doctorUnavailable = if ($doctorInfo) { $doctorInfo.compatibility.unavailableCount } else { 'null' }
  $doctorReady = if ($doctorInfo) { $doctorInfo.ready } else { 'null' }
  $doctorPass = ($doctor.ExitCode -eq 0 -and $null -ne $doctorInfo -and $doctorInfo.ready -eq $true -and $doctorInfo.effectivePort -eq $overridePort -and $doctorInfo.compatibility.ready -eq $true -and $doctorInfo.compatibility.unavailableCount -eq 0 -and $doctorInfo.compatibility.gameVersion -eq $ExpectedGameVersion)
  Add-Check 'P1-4' '控制面 doctor 预检就绪并识别 2.63.0.13' $doctorPass ("exit=" + $doctor.ExitCode + "; ready=" + $doctorReady + "; version=" + $doctorVersion + "; unavailable=" + $doctorUnavailable)
  if (-not $doctorPass) { throw 'doctor preflight failed' }

  # ---------- P2: build into isolated copy ----------
  $build = Invoke-Control -CommandArgs @('build', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 1200
  Save-ControlEvidence -Stage 'build' -Result $build -Show $false
  $buildInfo = ConvertFrom-ControlJson -Result $build
  $builtFiles = @(
    (Join-Path $TestGameCopy 'char.vromfs.bin'), (Join-Path $TestGameCopy 'aces.vromfs.bin'), (Join-Path $TestGameCopy 'gui.vromfs.bin'),
    (Join-Path $TestGameCopy 'win64\aces.exe'), (Join-Path $TestGameCopy 'win64\wto_ws.dll'), (Join-Path $TestGameCopy 'win64\wto_ws.cfg')
  )
  $builtOk = @($builtFiles | Where-Object { -not (Test-Path -LiteralPath $_) -or (Get-Item -LiteralPath $_).Length -eq 0 }).Count -eq 0
  $buildOkFlag = if ($buildInfo) { $buildInfo.ok } else { 'null' }
  $buildPass = ($build.ExitCode -eq 0 -and $null -ne $buildInfo -and $buildInfo.ok -eq $true -and $builtOk -and -not (Test-Path -LiteralPath (Join-Path $GameDir 'wto_ws.cfg')))
  Add-Check 'P2-1/2' '控制面隔离构建成功且产物完整' $buildPass ("exit=" + $build.ExitCode + "; ok=" + $buildOkFlag + "; outputFiles=" + $builtOk + "; stderrLen=" + $build.Stderr.Length)
  if (-not $buildPass) { throw 'build stage failed' }
  Test-StockUnchanged -Stage 'after build' | Out-Null
  $copyExeHash = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $TestGameCopy 'win64\aces.exe')).Hash
  Add-Check 'P2-4' '副本 aces.exe 已打补丁（与原件哈希不同）' ($copyExeHash -ne $StockBefore['win64\aces.exe']) ("copyAces=" + $copyExeHash)

  # Add a tuning override to exercise configuration loading before starting the server.
  New-Item -ItemType Directory -Force -Path (Join-Path $TestDataDir 'tuning') | Out-Null
  $tuningOverride = @{ silverLions = 424242; goldenEagles = 777; gjn = 0 } | ConvertTo-Json
  Set-Content -LiteralPath (Join-Path $TestDataDir 'tuning\new-profile.jsonc') -Encoding UTF8 -Value $tuningOverride
  $tuningRead = Invoke-ProcessCaptured -FilePath 'node' -Arguments @('tools/verify/read-tuning.mjs', '--data', $TestDataDir, '--upstream', $Upstream) -TimeoutSeconds 60
  $tuningInfo = $null
  try { $tuningInfo = $tuningRead.Stdout | ConvertFrom-Json } catch {}
  $tuningPass = ($tuningRead.ExitCode -eq 0 -and $null -ne $tuningInfo -and $tuningInfo.ok -eq $true -and $tuningInfo.newProfile.startingBalance.silverLions -eq 424242 -and $tuningInfo.newProfile.startingBalance.goldenEagles -eq 777)
  $silverSeen = if ($tuningInfo -and $tuningInfo.ok) { $tuningInfo.newProfile.startingBalance.silverLions } else { 'n/a' }
  Add-Check 'P5-2' 'tuning/new-profile.jsonc 覆盖被官方加载器接受' $tuningPass ("exit=" + $tuningRead.ExitCode + "; silverLions=" + $silverSeen)
  [void](Write-Artifact 'e2e-tuning-valid.json' $tuningRead.Stdout)

  # ---------- P3: start, health, loopback only ----------
  $start = Invoke-Control -CommandArgs @('start', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 180
  Save-ControlEvidence -Stage 'start' -Result $start -Show $false
  $startInfo = ConvertFrom-ControlJson -Result $start
  $startPass = ($start.ExitCode -eq 0 -and $null -ne $startInfo)
  $startEvidence = if ($startInfo) { ($startInfo | ConvertTo-Json -Compress -Depth 6) } else { $start.Stdout.Trim() + ' ' + $start.Stderr.Trim() }
  Add-Check 'P3-1' '控制面启动成功' $startPass ("exit=" + $start.ExitCode + "; " + $startEvidence)
  if (-not $startPass) { throw 'start stage failed' }
  $script:ServiceRunning = $true

  $status = Invoke-Control -CommandArgs @('status', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 60
  Save-ControlEvidence -Stage 'status-running' -Result $status -Show $false
  $statusInfo = ConvertFrom-ControlJson -Result $status
  $listeners = @(Get-ListenerRows -Port $overridePort)
  $nonLoopback = @($listeners | Where-Object { $_.LocalAddress -ne '127.0.0.1' })
  $pidsFromListeners = @($listeners | Select-Object -ExpandProperty OwningProcess -Unique)
  $loopOnly = ($listeners.Count -gt 0 -and $nonLoopback.Count -eq 0 -and $pidsFromListeners.Count -eq 1)
  $statusState = if ($statusInfo) { $statusInfo.state } else { 'null' }
  $statusHealthy = if ($statusInfo) { $statusInfo.healthy } else { 'null' }
  $statusPort = if ($statusInfo) { $statusInfo.port } else { 'null' }
  $statusPass = ($status.ExitCode -eq 0 -and $null -ne $statusInfo -and $statusInfo.state -eq 'running' -and $statusInfo.running -eq $true -and $statusInfo.healthy -eq $true -and $statusInfo.loopbackOnly -eq $true -and $statusInfo.port -eq $overridePort)
  Add-Check 'P3-2a' '控制面 status 为 running/healthy' $statusPass ("exit=" + $status.ExitCode + "; state=" + $statusState + "; healthy=" + $statusHealthy + "; port=" + $statusPort)
  Add-Check 'P3-2b' '独立 TCP 表确认仅 127.0.0.1 监听且单一 PID' $loopOnly ("listeners=" + (($listeners | ForEach-Object { $_.LocalAddress + ':' + $_.LocalPort + '/pid=' + $_.OwningProcess }) -join ';'))

  $healthUrl = 'http://127.0.0.1:' + $overridePort + '/_wto/health'
  $health1 = Invoke-LocalHttp -Method GET -Url $healthUrl
  Start-Sleep -Seconds 1
  $health2 = Invoke-LocalHttp -Method GET -Url $healthUrl
  $h1 = $null; $h2 = $null
  try { $h1 = $health1.Content | ConvertFrom-Json } catch {}
  try { $h2 = $health2.Content | ConvertFrom-Json } catch {}
  $healthPass = ($health1.StatusCode -eq 200 -and $health2.StatusCode -eq 200 -and $null -ne $h1 -and $null -ne $h2 -and $h1.app -eq 'wto-server' -and $h2.app -eq 'wto-server' -and $h1.pid -eq $h2.pid -and $pidsFromListeners -contains $h1.pid)
  Add-Check 'P3-3' '两次 /_wto/health 均 200 且 pid 对齐监听进程' $healthPass ("status1=" + $health1.StatusCode + "; status2=" + $health2.StatusCode + "; body=" + $health1.Content + "; listenerPid=" + ($pidsFromListeners -join ','))

  $stateFile = Join-Path $TestState 'server.json'
  $stateInfo = $null
  if (Test-Path -LiteralPath $stateFile) { $stateInfo = Get-Content -Raw -Encoding UTF8 $stateFile | ConvertFrom-Json }
  $stateDataMatch = $false
  $stateCopyMatch = $false
  if ($stateInfo) {
    $stateDataMatch = ([IO.Path]::GetFullPath([string]$stateInfo.dataDir) -eq [IO.Path]::GetFullPath($TestDataDir))
    $stateCopyMatch = ([IO.Path]::GetFullPath([string]$stateInfo.gameCopy) -eq [IO.Path]::GetFullPath($TestGameCopy))
  }
  $statePass = ($null -ne $stateInfo -and $stateInfo.port -eq $overridePort -and $stateDataMatch -and $stateCopyMatch)
  $stateEvidence = if ($stateInfo) { "pid=$($stateInfo.pid); port=$($stateInfo.port); dataDir=$($stateInfo.dataDir); gameCopy=$($stateInfo.gameCopy)" } else { 'missing' }
  Add-Check 'P5-1' '自定义配置生效：端口覆盖、数据目录与副本路径' $statePass ("stateFile=" + $stateFile + "; " + $stateEvidence + "; configDefaultPort=" + $configPort + "; override=" + $overridePort)
  if (-not ($statusPass -and $loopOnly -and $healthPass -and $statePass)) { throw 'service did not reach expected healthy state' }

  $startAgain = Invoke-Control -CommandArgs @('start', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 60
  $healthAfterAgain = Invoke-LocalHttp -Method GET -Url $healthUrl
  $hAfterAgain = $null
  try { $hAfterAgain = $healthAfterAgain.Content | ConvertFrom-Json } catch {}
  $pidAfterAgain = if ($hAfterAgain) { $hAfterAgain.pid } else { 'null' }
  $idempotentPass = ($startAgain.ExitCode -eq 0 -and $healthAfterAgain.StatusCode -eq 200 -and $null -ne $hAfterAgain -and $hAfterAgain.pid -eq $h1.pid)
  Add-Check 'P3-5' '已运行时再次 start 幂等且 PID 不变' $idempotentPass ("exit=" + $startAgain.ExitCode + "; pidBefore=" + $h1.pid + "; pidAfter=" + $pidAfterAgain)

  # ---------- P4: registration / login APIs ----------
  $origin = 'http://127.0.0.1:' + $overridePort
  $tokenSuffix = [Guid]::NewGuid().ToString('N').Substring(0, 8)
  $loginA = 'vfy' + $tokenSuffix.Substring(0, 6)
  $passA = 'Vf!' + $tokenSuffix + '9'
  $nickA = 'Verifier'
  $regUrl = 'http://127.0.0.1:' + $overridePort + '/_wto/register'

  $regPayloadA = @{ login = $loginA; password = $passA; nick = $nickA } | ConvertTo-Json -Compress
  $badOrigin = Invoke-LocalHttp -Method POST -Url $regUrl -Headers @{ Origin = 'http://evil.example' } -ContentType 'application/json' -Body $regPayloadA
  Add-Check 'P4-2a' '注册拒绝非法 Origin (403)' ($badOrigin.StatusCode -eq 403) ("status=" + $badOrigin.StatusCode + "; body=" + $badOrigin.Content)

  $badType = Invoke-LocalHttp -Method POST -Url $regUrl -Headers @{ Origin = $origin } -ContentType 'text/plain' -Body 'x'
  Add-Check 'P4-2b' '注册拒绝错误 Content-Type (400)' ($badType.StatusCode -eq 400) ("status=" + $badType.StatusCode + "; body=" + $badType.Content)

  $badField = Invoke-LocalHttp -Method POST -Url $regUrl -Headers @{ Origin = $origin } -ContentType 'application/json' -Body '{"login":"only"}'
  Add-Check 'P4-2c' '注册拒绝缺字段 (400)' ($badField.StatusCode -eq 400) ("status=" + $badField.StatusCode + "; body=" + $badField.Content)

  $regA = Invoke-LocalHttp -Method POST -Url $regUrl -Headers @{ Origin = $origin } -ContentType 'application/json' -Body $regPayloadA
  $regAJson = $null
  try { $regAJson = $regA.Content | ConvertFrom-Json -AsHashtable } catch {}
  $regPass = ($regA.StatusCode -eq 201 -and $null -ne $regAJson -and ([string]$regAJson['userId']) -match '^[0-9]+$' -and $regAJson['nick'] -eq $nickA)
  Add-Check 'P4-1' '本地注册成功 (201)' $regPass ("status=" + $regA.StatusCode + "; body=" + $regA.Content)
  if (-not $regPass) { throw 'registration failed' }
  $userIdA = [string]$regAJson['userId']

  $dup = Invoke-LocalHttp -Method POST -Url $regUrl -Headers @{ Origin = $origin } -ContentType 'application/json' -Body $regPayloadA
  Add-Check 'P4-2d' '重复注册被拒绝 (409)' ($dup.StatusCode -eq 409) ("status=" + $dup.StatusCode + "; body=" + $dup.Content)

  $loginOk = Invoke-LoginAttempt -Port $overridePort -Login $loginA -Password $passA
  $jwtParts = 0
  if ($loginOk.Json -and $loginOk.Json['jwt']) { $jwtParts = @(([string]$loginOk.Json['jwt']) -split '\.').Count }
  $loginExpires = 0
  $expiresRaw = $null
  if ($loginOk.Json) {
    if ($loginOk.Json.ContainsKey('token_exp')) { $expiresRaw = $loginOk.Json['token_exp'] } elseif ($loginOk.Json.ContainsKey('expires')) { $expiresRaw = $loginOk.Json['expires'] }
  }
  if ($null -ne $expiresRaw -and [string]$expiresRaw -match '^[0-9]+$') { $loginExpires = [long]$expiresRaw }
  $loginPass = ($loginOk.StatusCode -eq 200 -and $loginOk.Json -and $loginOk.Json['status'] -eq 'OK' -and [string]$loginOk.Json['user_id'] -eq $userIdA -and ([string]$loginOk.Json['token']) -match '^[0-9a-fA-F]{32}$' -and $jwtParts -eq 3 -and $loginExpires -gt [DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
  Add-Check 'P4-3' '登录成功返回 OK/token/jwt/user_id' $loginPass ("status=" + $loginOk.StatusCode + "; bodyStatus=" + $(if ($loginOk.Json) { $loginOk.Json['status'] } else { 'null' }) + "; user_id=" + $(if ($loginOk.Json) { $loginOk.Json['user_id'] } else { 'null' }) + "; tokenLen=" + $(if ($loginOk.Json -and $loginOk.Json['token']) { ([string]$loginOk.Json['token']).Length } else { 0 }) + "; jwtParts=" + $jwtParts)
  if (-not $loginPass) { throw 'login success check failed' }

  $wrongPass = Invoke-LoginAttempt -Port $overridePort -Login $loginA -Password ($passA + '_wrong')
  $unknown = Invoke-LoginAttempt -Port $overridePort -Login ('no_such_' + $tokenSuffix) -Password $passA
  $emptyLogin = Invoke-LoginAttempt -Port $overridePort -Login '' -Password $passA
  $wrongStatus = if ($wrongPass.Json) { $wrongPass.Json['status'] } else { 'null' }
  $unknownStatus = if ($unknown.Json) { $unknown.Json['status'] } else { 'null' }
  $emptyStatus = if ($emptyLogin.Json) { $emptyLogin.Json['status'] } else { 'null' }
  $wrongHasToken = ($wrongPass.Json -and $wrongPass.Json.ContainsKey('token') -and $wrongPass.Json['token'])
  $loginFailPass = ($wrongPass.StatusCode -eq 200 -and $wrongPass.Json -and $wrongPass.Json['status'] -eq 'LOGINERROR' -and -not $wrongHasToken -and $unknown.Json -and $unknown.Json['status'] -eq 'LOGINERROR' -and $emptyLogin.Json -and $emptyLogin.Json['status'] -eq 'LOGINERROR')
  Add-Check 'P4-4' '错误口令/未知账号/空登录均返回 LOGINERROR 且无 token' $loginFailPass ("wrong=" + $wrongStatus + "; unknown=" + $unknownStatus + "; empty=" + $emptyStatus)

  $accountsFile = Join-Path $TestDataDir 'accounts.json'
  $accountsRaw = if (Test-Path -LiteralPath $accountsFile) { Get-Content -Raw -Encoding UTF8 $accountsFile } else { '' }
  $accountsJson = $null
  try { $accountsJson = $accountsRaw | ConvertFrom-Json } catch {}
  $accEntry = $null
  if ($accountsJson) { $accEntry = @($accountsJson.accounts | Where-Object { $_.login -eq $loginA }) | Select-Object -First 1 }
  $hasHash = ($null -ne $accEntry -and [bool]$accEntry.passwordHash)
  $accPass = ($accountsRaw.Length -gt 0 -and -not $accountsRaw.Contains($passA) -and $null -ne $accEntry -and $accEntry.userId -eq $userIdA -and $accEntry.passwordHash -and $accEntry.passwordHash -ne $passA)
  Add-Check 'P4-5' 'accounts.json 已持久化且不含明文口令' $accPass ("file=" + $accountsFile + "; plaintextPresent=" + ($accountsRaw.Contains($passA)) + "; entryFound=" + ($null -ne $accEntry) + "; hashPresent=" + $hasHash)

  # ---------- P6: stop before backup (backup requires a stopped service) ----------
  $stop = Invoke-Control -CommandArgs @('stop', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 60
  Save-ControlEvidence -Stage 'stop' -Result $stop -Show $false
  $noListener = Wait-NoListener -Port $overridePort -Seconds 15
  $pidGone = -not (Get-Process -Id $h1.pid -ErrorAction SilentlyContinue)
  $stopPass = ($stop.ExitCode -eq 0 -and $noListener -and $pidGone)
  Add-Check 'P6-1' '停止成功、端口释放、服务进程退出' $stopPass ("exit=" + $stop.ExitCode + "; listenerGone=" + $noListener + "; pidGone=" + $pidGone + "; pid=" + $h1.pid)
  $script:ServiceRunning = $false
  if (-not $stopPass) { throw 'stop stage failed' }

  $stopAgain = Invoke-Control -CommandArgs @('stop', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 60
  Add-Check 'P6-1b' '已停止时再次 stop 幂等返回 0' ($stopAgain.ExitCode -eq 0) ("exit=" + $stopAgain.ExitCode)

  # ---------- P7-1: backup while stopped, then restart for a state change ----------
  $backup = Invoke-Control -CommandArgs @('backup', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-BackupPath', $BackupZip, '-Json') -TimeoutSeconds 180
  Save-ControlEvidence -Stage 'backup' -Result $backup -Show $false
  if (Test-Path -LiteralPath $BackupZip) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($BackupZip)
    try { $zipEntries = @($zip.Entries | ForEach-Object { $_.FullName }) } finally { $zip.Dispose() }
  }
  $zipNames = ($zipEntries -join ';')
  $backupPass = ($backup.ExitCode -eq 0 -and (Test-Path -LiteralPath $BackupZip) -and ($zipNames -match 'manifest\.json') -and ($zipNames -match 'accounts\.json'))
  Add-Check 'P7-1' '备份命令成功并生成含 manifest.json 与 accounts.json 的 zip' $backupPass ("exit=" + $backup.ExitCode + "; entries=" + $zipEntries.Count + "; names=" + ($zipEntries -join ', '))
  if (-not $backupPass) { throw 'backup stage failed' }

  $startForC = Invoke-Control -CommandArgs @('start', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 180
  Save-ControlEvidence -Stage 'start-after-backup' -Result $startForC -Show $false
  $startForCInfo = ConvertFrom-ControlJson -Result $startForC
  $startForCPass = ($startForC.ExitCode -eq 0 -and $null -ne $startForCInfo)
  Add-Check 'P7-1b' '备份后重启服务以写入状态变更' $startForCPass ("exit=" + $startForC.ExitCode)
  if (-not $startForCPass) { throw 'restart after backup failed' }
  $script:ServiceRunning = $true

  $loginC = 'vfy' + [Guid]::NewGuid().ToString('N').Substring(0, 6)
  $passC = 'Vf!' + [Guid]::NewGuid().ToString('N').Substring(0, 8) + '7'
  $regCBody = @{ login = $loginC; password = $passC; nick = 'VerifierC' } | ConvertTo-Json -Compress
  $regC = Invoke-LocalHttp -Method POST -Url $regUrl -Headers @{ Origin = $origin } -ContentType 'application/json' -Body $regCBody
  Add-Check 'P4-5b' '备份后新增账号 C 成功 (201)' ($regC.StatusCode -eq 201) ("status=" + $regC.StatusCode + "; body=" + $regC.Content)

  $stopForC = Invoke-Control -CommandArgs @('stop', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 60
  Save-ControlEvidence -Stage 'stop-after-account-c' -Result $stopForC -Show $false
  $stoppedForC = ($stopForC.ExitCode -eq 0 -and (Wait-NoListener -Port $overridePort -Seconds 15))
  $script:ServiceRunning = -not $stoppedForC
  Add-Check 'P7-1c' '写入 C 后停止服务以便 restore' $stoppedForC ("exit=" + $stopForC.ExitCode)
  if (-not $stoppedForC) { throw 'service did not stop before restore' }

  # ---------- P7-2: restore backup, verify C removed and A survives ----------
  $restore = Invoke-Control -CommandArgs @('restore', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-BackupPath', $BackupZip, '-Force', '-Json') -TimeoutSeconds 180
  Save-ControlEvidence -Stage 'restore' -Result $restore -Show $false
  Add-Check 'P7-2a' 'restore -Force 成功' ($restore.ExitCode -eq 0) ("exit=" + $restore.ExitCode + "; stdout=" + $restore.Stdout.Trim())

  $start2 = Invoke-Control -CommandArgs @('start', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 180
  Save-ControlEvidence -Stage 'start-after-restore' -Result $start2 -Show $false
  $script:ServiceRunning = ($start2.ExitCode -eq 0)
  $healthAfterRestore = Invoke-LocalHttp -Method GET -Url $healthUrl
  $loginAAfterRestore = Invoke-LoginAttempt -Port $overridePort -Login $loginA -Password $passA
  $loginCAfterRestore = Invoke-LoginAttempt -Port $overridePort -Login $loginC -Password $passC
  $aStatusRestore = if ($loginAAfterRestore.Json) { $loginAAfterRestore.Json['status'] } else { 'null' }
  $cStatusRestore = if ($loginCAfterRestore.Json) { $loginCAfterRestore.Json['status'] } else { 'null' }
  $restoreStatePass = ($start2.ExitCode -eq 0 -and $healthAfterRestore.StatusCode -eq 200 -and $loginAAfterRestore.Json -and $loginAAfterRestore.Json['status'] -eq 'OK' -and $loginCAfterRestore.Json -and $loginCAfterRestore.Json['status'] -eq 'LOGINERROR')
  Add-Check 'P7-2b' '恢复后健康、A 可登录、备份后新增的 C 已被移除' $restoreStatePass ("startExit=" + $start2.ExitCode + "; health=" + $healthAfterRestore.StatusCode + "; A=" + $aStatusRestore + "; C=" + $cStatusRestore)
  if (-not $restoreStatePass) { throw 'restore verification failed' }

  Add-Check 'P6-2' '停止→重启后原账号 A 仍可登录' ($loginAAfterRestore.Json -and $loginAAfterRestore.Json['status'] -eq 'OK') ("A=" + $aStatusRestore)

  $stop2 = Invoke-Control -CommandArgs @('stop', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 60
  Save-ControlEvidence -Stage 'stop-before-reset' -Result $stop2 -Show $false
  if ($stop2.ExitCode -ne 0 -or -not (Wait-NoListener -Port $overridePort -Seconds 15)) { throw 'service did not stop before reset test' }
  $script:ServiceRunning = $false

  # ---------- P7-3: reset protections and execution ----------
  $resetNoForce = Invoke-Control -CommandArgs @('reset', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 60
  Save-ControlEvidence -Stage 'reset-no-force' -Result $resetNoForce -Show $false
  Add-Check 'P7-3a' 'reset 缺少 -Force 被拒绝 (exit 2)' ($resetNoForce.ExitCode -eq 2) ("exit=" + $resetNoForce.ExitCode + "; stdout=" + $resetNoForce.Stdout.Trim())

  $reset = Invoke-Control -CommandArgs @('reset', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Force', '-Json') -TimeoutSeconds 180
  Save-ControlEvidence -Stage 'reset' -Result $reset -Show $false
  $accountsExistsAfterReset = Test-Path -LiteralPath $accountsFile
  Add-Check 'P7-3b' 'reset -Force 成功清理数据目录' ($reset.ExitCode -eq 0 -and -not $accountsExistsAfterReset) ("exit=" + $reset.ExitCode + "; accountsExists=" + $accountsExistsAfterReset)

  $startAfterReset = Invoke-Control -CommandArgs @('start', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 180
  Save-ControlEvidence -Stage 'start-after-reset' -Result $startAfterReset -Show $false
  $script:ServiceRunning = ($startAfterReset.ExitCode -eq 0)
  $healthAfterReset = Invoke-LocalHttp -Method GET -Url $healthUrl
  $loginAAfterReset = Invoke-LoginAttempt -Port $overridePort -Login $loginA -Password $passA
  $aStatusReset = if ($loginAAfterReset.Json) { $loginAAfterReset.Json['status'] } else { 'null' }
  Add-Check 'P7-3c' 'reset 后服务可启动，原账号 A 不再存在' ($startAfterReset.ExitCode -eq 0 -and $healthAfterReset.StatusCode -eq 200 -and $loginAAfterReset.Json -and $loginAAfterReset.Json['status'] -eq 'LOGINERROR') ("startExit=" + $startAfterReset.ExitCode + "; health=" + $healthAfterReset.StatusCode + "; A=" + $aStatusReset)

  $stop3 = Invoke-Control -CommandArgs @('stop', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 60
  Save-ControlEvidence -Stage 'stop-after-reset' -Result $stop3 -Show $false
  if ($stop3.ExitCode -ne 0) { throw 'stop after reset failed' }
  $script:ServiceRunning = $false

  # ---------- P7-4: rollback to pre-reset backup via restore ----------
  $rollback = Invoke-Control -CommandArgs @('restore', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-BackupPath', $BackupZip, '-Force', '-Json') -TimeoutSeconds 180
  Save-ControlEvidence -Stage 'rollback-restore' -Result $rollback -Show $false
  $startAfterRollback = Invoke-Control -CommandArgs @('start', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 180
  Save-ControlEvidence -Stage 'start-after-rollback' -Result $startAfterRollback -Show $false
  $script:ServiceRunning = ($startAfterRollback.ExitCode -eq 0)
  $healthAfterRollback = Invoke-LocalHttp -Method GET -Url $healthUrl
  $loginAAfterRollback = Invoke-LoginAttempt -Port $overridePort -Login $loginA -Password $passA
  $aStatusRollback = if ($loginAAfterRollback.Json) { $loginAAfterRollback.Json['status'] } else { 'null' }
  $rollbackPass = ($rollback.ExitCode -eq 0 -and $startAfterRollback.ExitCode -eq 0 -and $healthAfterRollback.StatusCode -eq 200 -and $loginAAfterRollback.Json -and $loginAAfterRollback.Json['status'] -eq 'OK')
  Add-Check 'P7-4' '回滚（reset 前备份 restore）后服务健康且 A 可再次登录' $rollbackPass ("restoreExit=" + $rollback.ExitCode + "; startExit=" + $startAfterRollback.ExitCode + "; health=" + $healthAfterRollback.StatusCode + "; A=" + $aStatusRollback)

  $autoBackups = @(Get-ChildItem -LiteralPath $TestBackups -File -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name)
  Add-Check 'P7-5' 'restore/reset 自动安全备份存在' ($autoBackups.Count -ge 2) ("backups=" + ($autoBackups -join ', '))

  # ---------- P5-3: invalid config / tuning rejection ----------
  $badPortConfig = Join-Path $WorkRoot 'verify-bad-port-config.json'
  $badCfg = Get-Content -Raw -Encoding UTF8 $TestConfig | ConvertFrom-Json -AsHashtable
  $badCfg['server']['port'] = 70000
  $badCfg | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $badPortConfig -Encoding UTF8
  $badPort = Invoke-Control -CommandArgs @('status', '-ConfigPath', $badPortConfig, '-Json') -TimeoutSeconds 60
  Save-ControlEvidence -Stage 'bad-port-config' -Result $badPort -Show $false
  Add-Check 'P5-3a' '非法端口配置快速失败 (exit 2)' ($badPort.ExitCode -eq 2) ("exit=" + $badPort.ExitCode + "; stdout=" + $badPort.Stdout.Trim())

  $badTuningDir = Join-Path $WorkRoot 'bad-tuning'
  New-Item -ItemType Directory -Force -Path (Join-Path $badTuningDir 'tuning') | Out-Null
  Set-Content -LiteralPath (Join-Path $badTuningDir 'tuning\new-profile.jsonc') -Encoding UTF8 -Value '{ "silverLions": -1, "goldenEagles": "oops", "gjn": 0 }'
  $badTuning = Invoke-ProcessCaptured -FilePath 'node' -Arguments @('tools/verify/read-tuning.mjs', '--data', $badTuningDir, '--upstream', $Upstream) -TimeoutSeconds 60
  [void](Write-Artifact 'e2e-tuning-invalid.stderr.txt' $badTuning.Stderr)
  Add-Check 'P5-3b' '官方 tuning 校验拒绝非法字段' ($badTuning.ExitCode -ne 0) ("exit=" + $badTuning.ExitCode + "; stderr=" + $badTuning.Stderr.Trim())

  # ---------- Final checks ----------
  if ($script:ServiceRunning) {
    $stopFinal = Invoke-Control -CommandArgs @('stop', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 60
    Save-ControlEvidence -Stage 'stop-final' -Result $stopFinal -Show $false
    $script:ServiceRunning = ($stopFinal.ExitCode -ne 0)
    Add-Check 'P6-FINAL' '最终停止成功且无残留进程' ($stopFinal.ExitCode -eq 0 -and (Wait-NoListener -Port $overridePort -Seconds 15)) ("exit=" + $stopFinal.ExitCode)
  }
  Test-StockUnchanged -Stage 'after full run' | Out-Null

  $hardFailures = @($script:Results | Where-Object { -not $_.passed })
  $exitCode = if ($hardFailures.Count -eq 0) { 0 } else { 1 }
}
catch {
  $script:Fatal = ($_ | Out-String).Trim()
  Add-Log ("FATAL: " + $script:Fatal)
  $exitCode = 1
}
finally {
  if ($script:ServiceRunning) {
    try { $stopCleanup = Invoke-Control -CommandArgs @('stop', '-ConfigPath', $TestConfig, '-Port', $overridePort, '-Json') -TimeoutSeconds 60; Save-ControlEvidence -Stage 'stop-cleanup' -Result $stopCleanup -Show $false } catch {}
  }

  foreach ($pair in @(@($TestLogs, 'server-logs'), @($TestState, 'server-state'))) {
    if (Test-Path -LiteralPath $pair[0]) {
      $dest = Join-Path $ArtifactsDir $pair[1]
      if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
      try { Copy-Item -LiteralPath $pair[0] -Destination $dest -Recurse -Force } catch { Add-Log ("Could not copy evidence " + $pair[0] + ": " + $_.Exception.Message) }
    }
  }

  $stockAfter = Get-CoreHashes -Root $GameDir
  $failed = @($script:Results | Where-Object { -not $_.passed })
  $summary = [ordered]@{
    generatedAt = (Get-Date).ToString('o')
    repoRoot = $RepoRoot
    gameDir = $GameDir
    workRoot = $WorkRoot
    controlScript = $ControlScript
    baseConfig = $BaseConfig
    testConfig = $TestConfig
    overridePort = $overridePort
    configDefaultPort = $configPort
    exitCode = $exitCode
    ok = ($exitCode -eq 0 -and -not $script:Fatal)
    fatal = $script:Fatal
    failedCount = $failed.Count
    checkCount = $script:Results.Count
    checks = $script:Results
    stockBefore = $StockBefore
    stockAfter = $stockAfter
    backup = @{ path = $BackupZip; sha256 = $(if (Test-Path -LiteralPath $BackupZip) { (Get-FileHash -Algorithm SHA256 -LiteralPath $BackupZip).Hash } else { $null }); entries = $zipEntries }
  }
  $summary | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath (Join-Path $ArtifactsDir 'e2e-summary.json') -Encoding UTF8
  $script:Transcript | Set-Content -LiteralPath (Join-Path $ArtifactsDir 'e2e-transcript.log') -Encoding UTF8

  if (Test-Path -LiteralPath $WorkRoot) {
    $leaf = Split-Path -Leaf $WorkRoot
    $rootOfDrive = [IO.Path]::GetPathRoot($WorkRoot)
    if (-not $KeepWorkRoot -and -not $script:Fatal -and $leaf -like 'wt-verifier-*' -and $WorkRoot -eq (Join-Path $rootOfDrive $leaf)) {
      try { Remove-Item -LiteralPath $WorkRoot -Recurse -Force; Add-Log ("Removed verification work root " + $WorkRoot) } catch { Add-Log ("Cleanup of work root left files: " + $_.Exception.Message) }
    } else { Add-Log ("Verification work root kept: " + $WorkRoot) }
  }

  Write-Host ''
  Write-Host ("RESULT: " + $(if ($exitCode -eq 0 -and -not $script:Fatal) { 'PASS' } else { 'FAIL' }) + "; checks=" + $script:Results.Count + "; failed=" + $failed.Count + "; artifacts=" + $ArtifactsDir)
  if ($script:Fatal) { Write-Host ("FATAL: " + $script:Fatal) }
}
exit $exitCode
