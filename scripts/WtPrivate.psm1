Set-StrictMode -Version Latest

$script:WtToolVersion = '0.1.0'

function Throw-WtCliError {
  param([Parameter(Mandatory=$true)][string]$Message, [int]$Code = 2)
  $ex = [System.Exception]::new($Message)
  $ex.Data['WtExitCode'] = $Code
  throw $ex
}

function Get-WtFullPath {
  param([Parameter(Mandatory=$true)][string]$Value, [Parameter(Mandatory=$true)][string]$BaseDir)
  if ([string]::IsNullOrWhiteSpace($Value)) { Throw-WtCliError '路径配置为空' 2 }
  $expanded = [Environment]::ExpandEnvironmentVariables($Value.Trim())
  if (-not [System.IO.Path]::IsPathRooted($expanded)) { $expanded = Join-Path $BaseDir $expanded }
  $full = [System.IO.Path]::GetFullPath($expanded)
  if ($full.Length -gt 3) { $full = $full.TrimEnd('\', '/') }
  return $full
}

function Test-WtSamePath {
  param([string]$Left, [string]$Right)
  return [string]::Equals($Left.TrimEnd('\','/'), $Right.TrimEnd('\','/'), [System.StringComparison]::OrdinalIgnoreCase)
}

function Test-WtPathWithin {
  param([string]$Child, [string]$Parent)
  $c = $Child.TrimEnd('\','/')
  $p = $Parent.TrimEnd('\','/')
  if ([string]::Equals($c, $p, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
  $prefix = $p + [System.IO.Path]::DirectorySeparatorChar
  return $c.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)
}

function Test-WtIsDriveRootPath {
  param([string]$Path)
  $root = [System.IO.Path]::GetPathRoot($Path).TrimEnd('\','/')
  return [string]::Equals($Path.TrimEnd('\','/'), $root, [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-WtConfigRequired {
  param($Table, [string]$Key, [string]$Label)
  if ($null -eq $Table -or $Table -isnot [System.Collections.IDictionary] -or -not $Table.ContainsKey($Key) -or $null -eq $Table[$Key]) {
    Throw-WtCliError "配置缺少字段: $Label.$Key" 2
  }
  return $Table[$Key]
}

function Get-WtContext {
  param([string]$ConfigPath = '', [Nullable[int]]$PortOverride = $null)
  $scriptRoot = $PSScriptRoot
  $repoRoot = Split-Path -Parent $scriptRoot
  if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $configFile = Join-Path $repoRoot 'config\wt-private.json'
  } else {
    $configFile = Get-WtFullPath -Value $ConfigPath -BaseDir (Get-Location).ProviderPath
  }
  if (-not (Test-Path -LiteralPath $configFile -PathType Leaf)) { Throw-WtCliError "配置文件不存在: $configFile" 2 }
  try { $config = Get-Content -LiteralPath $configFile -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable -Depth 20 }
  catch { Throw-WtCliError "配置文件 JSON 解析失败: $($_.Exception.Message)" 2 }
  if (-not $config.ContainsKey('schemaVersion') -or [int]$config['schemaVersion'] -ne 1) { Throw-WtCliError '配置文件 schemaVersion 必须为 1' 2 }
  $p = Get-WtConfigRequired $config 'paths' 'config'
  $paths = @{}
  foreach ($key in @('upstream','patches','stockGame','gameCopy','dataDir','backupsDir','stateDir','logsDir','tmpDir','nativeDir')) {
    $raw = Get-WtConfigRequired $p $key 'paths'
    if ($raw -isnot [string] -or [string]::IsNullOrWhiteSpace($raw)) { Throw-WtCliError "配置字段 paths.$key 必须是非空字符串" 2 }
    $paths[$key] = Get-WtFullPath -Value $raw -BaseDir $repoRoot
  }
  $paths['nodeExecutable'] = [string](Get-WtConfigRequired $p 'nodeExecutable' 'paths')
  $upstreamCfg = Get-WtConfigRequired $config 'upstream' 'config'
  $clientCfg = Get-WtConfigRequired $config 'client' 'config'
  $serverCfg = Get-WtConfigRequired $config 'server' 'config'
  $buildCfg = Get-WtConfigRequired $config 'build' 'config'
  $backupCfg = Get-WtConfigRequired $config 'backup' 'config'
  $hostValue = [string](Get-WtConfigRequired $serverCfg 'host' 'server')
  if ($hostValue -ne '127.0.0.1') { Throw-WtCliError 'server.host 固定为 127.0.0.1；本控制面只允许本机回环监听' 2 }
  $port = if ($null -ne $PortOverride) { [int]$PortOverride } else { [int](Get-WtConfigRequired $serverCfg 'port' 'server') }
  if ($port -lt 1 -or $port -gt 65535) { Throw-WtCliError "端口必须在 1..65535 范围: $port" 2 }
  $startupSeconds = [int](Get-WtConfigRequired $serverCfg 'startupTimeoutSeconds' 'server')
  $stopSeconds = [int](Get-WtConfigRequired $serverCfg 'stopTimeoutSeconds' 'server')
  $healthMs = [int](Get-WtConfigRequired $serverCfg 'healthTimeoutMilliseconds' 'server')
  if ($startupSeconds -lt 1 -or $stopSeconds -lt 1 -or $healthMs -lt 100) { Throw-WtCliError 'server 超时配置无效（至少 1 秒 / 100 毫秒）' 2 }
  $copyMode = [string](Get-WtConfigRequired $buildCfg 'copyMode' 'build')
  if ($copyMode -notin @('hardlink','copy')) { Throw-WtCliError 'build.copyMode 只允许 hardlink 或 copy' 2 }
  $minFreeGiB = [double](Get-WtConfigRequired $buildCfg 'minimumFreeSpaceGiB' 'build')
  $reserveMiB = [int](Get-WtConfigRequired $buildCfg 'copyReserveMiB' 'build')
  if ($minFreeGiB -lt 0 -or $reserveMiB -lt 0) { Throw-WtCliError '磁盘预留配置必须为非负数' 2 }
  $compression = [string](Get-WtConfigRequired $backupCfg 'compression' 'backup')
  if ($compression -notin @('Optimal','Fastest','NoCompression')) { Throw-WtCliError 'backup.compression 只允许 Optimal、Fastest 或 NoCompression' 2 }
  $exclude = @(Get-WtConfigRequired $backupCfg 'exclude' 'backup')
  foreach ($item in $exclude) { if ($item -isnot [string] -or $item -match '[\\/]' -or $item -in @('.','..')) { Throw-WtCliError 'backup.exclude 只能列出数据目录顶层的简单名称' 2 } }
  foreach ($key in @('gameCopy','dataDir','backupsDir','stateDir','logsDir','tmpDir')) {
    if (Test-WtIsDriveRootPath $paths[$key]) { Throw-WtCliError "paths.$key 不得指向磁盘根目录" 2 }
  }
  $stock = $paths['stockGame']; $gameCopy = $paths['gameCopy']; $dataDir = $paths['dataDir']
  if ((Test-WtPathWithin $gameCopy $stock) -or (Test-WtPathWithin $stock $gameCopy)) { Throw-WtCliError 'gameCopy 与原版 stockGame 不得相同或互相包含' 2 }
  if ((Test-WtPathWithin $dataDir $stock) -or (Test-WtPathWithin $stock $dataDir)) { Throw-WtCliError 'dataDir 与原版 stockGame 不得相同或互相包含' 2 }
  if ((Test-WtPathWithin $dataDir $gameCopy) -or (Test-WtPathWithin $gameCopy $dataDir)) { Throw-WtCliError 'dataDir 与 gameCopy 不得相同或互相包含' 2 }
  if ($gameCopy -match '(?i)(^|[\\/])steamapps([\\/]|$)') { Throw-WtCliError 'gameCopy 不得位于 Steam 库 steamapps 内' 2 }
  foreach ($protected in @($repoRoot, $paths['upstream'], $paths['patches'], $stock, $gameCopy)) {
    if (Test-WtPathWithin $protected $dataDir) { Throw-WtCliError "dataDir 不得是仓库、上游、补丁或游戏目录的祖先: $dataDir" 2 }
  }
  foreach ($internalKey in @('backupsDir','stateDir','logsDir','tmpDir')) {
    $internal = $paths[$internalKey]
    if (Test-WtPathWithin $internal $dataDir) { Throw-WtCliError "dataDir 不得包含管理目录 $internalKey（重置会破坏状态/备份）" 2 }
    if ((Test-WtPathWithin $internal $stock) -or (Test-WtPathWithin $internal $gameCopy)) { Throw-WtCliError "$internalKey 不得位于原版或游戏副本目录内" 2 }
  }
  $expectedCounts = @{}
  $ec = $upstreamCfg['expectedPatchCounts']
  if ($ec -is [System.Collections.IDictionary]) { foreach ($k in @('exe','gui','native')) { if ($ec.ContainsKey($k)) { $expectedCounts[$k] = [int]$ec[$k] } } }
  $stateFile = Join-Path $paths['stateDir'] 'server.json'
  $buildStateFile = Join-Path $paths['stateDir'] 'build.json'
  return @{
    ToolVersion = $script:WtToolVersion; RepoRoot = $repoRoot; ConfigPath = $configFile; Config = $config; Paths = $paths;
    EffectivePort = $port; Host = '127.0.0.1'; HealthUrl = "http://127.0.0.1:$port/_wto/health";
    StartupTimeoutSeconds = $startupSeconds; StopTimeoutSeconds = $stopSeconds; HealthTimeoutMilliseconds = $healthMs;
    CopyMode = $copyMode; MinimumFreeSpaceGiB = $minFreeGiB; CopyReserveMiB = $reserveMiB;
    BackupCompression = $compression; BackupExclude = $exclude; ExpectedCounts = $expectedCounts;
    ExpectedCommit = [string]($upstreamCfg['expectedCommit']); MinimumNodeMajor = [int]($upstreamCfg['minimumNodeMajor']);
    ExpectedVersion = [string]($clientCfg['expectedVersion']);
    StateFile = $stateFile; BuildStateFile = $buildStateFile;
    PreflightHelper = (Join-Path $repoRoot 'scripts\wt-preflight.mjs'); CopyHelper = (Join-Path $repoRoot 'scripts\wt-copy-game.mjs'); LaunchHelper = (Join-Path $repoRoot 'scripts\wt-launch-server.mjs')
  }
}

function Invoke-WtProcessCapture {
  param([string]$FilePath, [string[]]$ArgumentList, [string]$WorkingDirectory, [int]$TimeoutMs = 0)
  $psi = [System.Diagnostics.ProcessStartInfo]::new()
  $psi.FileName = $FilePath
  $psi.WorkingDirectory = $WorkingDirectory
  $psi.UseShellExecute = $false
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
  $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
  $psi.CreateNoWindow = $true
  foreach ($arg in $ArgumentList) { [void]$psi.ArgumentList.Add([string]$arg) }
  $proc = [System.Diagnostics.Process]::new()
  $proc.StartInfo = $psi
  try {
    if (-not $proc.Start()) { throw '进程启动失败' }
    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()
    if ($TimeoutMs -gt 0) {
      if (-not $proc.WaitForExit($TimeoutMs)) { try { $proc.Kill($true) } catch {}; Throw-WtCliError "子进程超时（${TimeoutMs} ms）: $FilePath" 1 }
    } else { $proc.WaitForExit() }
    $out = $outTask.GetAwaiter().GetResult()
    $err = $errTask.GetAwaiter().GetResult()
    return @{ ExitCode = $proc.ExitCode; StdOut = $out; StdErr = $err; FilePath = $FilePath }
  } finally { $proc.Dispose() }
}

function Resolve-WtNodeExecutable {
  param([hashtable]$Context)
  $configured = [string]$Context.Paths['nodeExecutable']
  if ([string]::IsNullOrWhiteSpace($configured)) { Throw-WtCliError 'paths.nodeExecutable 为空' 2 }
  if ($configured -match '[\\/]' -or [System.IO.Path]::IsPathRooted($configured) -or $configured -match '\.exe$') {
    $candidate = Get-WtFullPath -Value $configured -BaseDir $Context.RepoRoot
    if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) { Throw-WtCliError "未找到 Node 可执行文件: $candidate" 1 }
    return $candidate
  }
  $cmd = Get-Command -Name $configured -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $cmd) { Throw-WtCliError "PATH 中未找到 Node 可执行文件: $configured" 1 }
  return $cmd.Source
}

function Get-WtNodeInfo {
  param([hashtable]$Context)
  try {
    $node = Resolve-WtNodeExecutable -Context $Context
    $run = Invoke-WtProcessCapture -FilePath $node -ArgumentList @('--version') -WorkingDirectory $Context.RepoRoot -TimeoutMs 15000
    if ($run.ExitCode -ne 0) { return @{ ok = $false; path = $node; version = $null; error = ($run.StdErr + $run.StdOut).Trim() } }
    $version = $run.StdOut.Trim()
    if ($version -notmatch '^v?(\d+)\.(\d+)\.(\d+)') { return @{ ok = $false; path = $node; version = $version; error = '版本号格式异常' } }
    return @{ ok = $true; path = $node; version = $version; major = [int]$Matches[1]; error = $null }
  } catch { return @{ ok = $false; path = $null; version = $null; error = $_.Exception.Message } }
}

function Invoke-WtPreflightInternal {
  param([hashtable]$Context)
  $node = Resolve-WtNodeExecutable -Context $Context
  $run = Invoke-WtProcessCapture -FilePath $node -ArgumentList @($Context.PreflightHelper, '--config', $Context.ConfigPath, '--repo-root', $Context.RepoRoot, '--port', [string]$Context.EffectivePort) -WorkingDirectory $Context.RepoRoot -TimeoutMs 180000
  $raw = $run.StdOut.Trim()
  try { $data = $raw | ConvertFrom-Json -AsHashtable -Depth 30 } catch {
    return @{ parsed = $false; exitCode = $run.ExitCode; raw = $raw; stderr = $run.StdErr.Trim(); error = '预检脚本输出不是有效 JSON' }
  }
  return @{ parsed = $true; exitCode = $run.ExitCode; raw = $raw; stderr = $run.StdErr.Trim(); data = $data }
}

function Get-WtHealthProbe {
  param([hashtable]$Context, [int]$Port = 0)
  if ($Port -le 0) { $Port = [int]$Context.EffectivePort }
  $handler = [System.Net.Http.HttpClientHandler]::new()
  $handler.UseProxy = $false
  $handler.AllowAutoRedirect = $false
  $client = [System.Net.Http.HttpClient]::new($handler, $true)
  $client.Timeout = [TimeSpan]::FromMilliseconds([int]$Context.HealthTimeoutMilliseconds)
  $result = @{ healthy = $false; statusCode = $null; app = $null; pid = $null; error = $null; url = "http://127.0.0.1:$Port/_wto/health" }
  try {
    $resp = $client.GetAsync($result.url).GetAwaiter().GetResult()
    $result.statusCode = [int]$resp.StatusCode
    $body = $resp.Content.ReadAsStringAsync().GetAwaiter().GetResult()
    if ($resp.IsSuccessStatusCode) {
      $obj = $body | ConvertFrom-Json -AsHashtable -ErrorAction Stop
      if ($obj['app'] -eq 'wto-server' -and $null -ne $obj['pid']) {
        $result.app = [string]$obj['app']; $result.pid = [int]$obj['pid']; $result.healthy = $true
      } else { $result.error = '健康响应内容不符合 wto-server 格式' }
    } else { $result.error = "HTTP $($result.statusCode)" }
  } catch {
    $base = $_.Exception.GetBaseException(); $result.error = $base.Message
  } finally { $client.Dispose(); $handler.Dispose() }
  return $result
}

function Get-WtTcpListeners {
  param([int]$Port)
  $rows = @()
  try {
    $found = @(Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction Stop)
    foreach ($item in $found) {
      $procName = $null
      try { $procName = (Get-Process -Id $item.OwningProcess -ErrorAction SilentlyContinue).ProcessName } catch {}
      $rows += @{ Address = [string]$item.LocalAddress; Port = [int]$item.LocalPort; ProcessId = [int]$item.OwningProcess; State = [string]$item.State; ProcessName = $procName }
    }
  } catch {
    $netstat = & netstat.exe -ano -p TCP 2>$null
    foreach ($line in @($netstat)) {
      if ([string]$line -match '^\s*TCP\s+(.+):(\d+)\s+\S+:0\s+\S+\s+(\d+)\s*$') {
        if ([int]$Matches[2] -eq $Port) {
          $addr = $Matches[1].Trim('[',']')
          $procName = $null; try { $procName = (Get-Process -Id ([int]$Matches[3]) -ErrorAction SilentlyContinue).ProcessName } catch {}
          $rows += @{ Address = $addr; Port = $Port; ProcessId = [int]$Matches[3]; State = 'Listen'; ProcessName = $procName }
        }
      }
    }
  }
  return $rows
}

function Test-WtLoopbackAddress {
  param([string]$Address)
  return ($Address -match '^127\.' -or $Address -eq '::1' -or $Address -match '^::ffff:127\.')
}

function Read-WtServerState {
  param([hashtable]$Context)
  $path = $Context.StateFile
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return @{ exists = $false; valid = $false; path = $path; data = $null; error = $null } }
  try {
    $data = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable -Depth 20
    foreach ($key in @('pid','port','dataDir','upstream','gameCopy')) { if (-not $data.ContainsKey($key)) { throw "缺少字段 $key" } }
    return @{ exists = $true; valid = $true; path = $path; data = $data; error = $null }
  } catch { return @{ exists = $true; valid = $false; path = $path; data = $null; error = $_.Exception.Message } }
}

function Write-WtJsonFile {
  param([string]$Path, $Object)
  $dir = Split-Path -Parent $Path
  if (-not (Test-Path -LiteralPath $dir)) { [void][System.IO.Directory]::CreateDirectory($dir) }
  $tmp = "$Path.tmp-$([Guid]::NewGuid().ToString('N'))"
  $json = $Object | ConvertTo-Json -Depth 20
  [System.IO.File]::WriteAllText($tmp, $json + "`n", [System.Text.UTF8Encoding]::new($false))
  [System.IO.File]::Move($tmp, $Path, $true)
}

function Test-WtProcessIdentity {
  param([hashtable]$Context, [hashtable]$State)
  $targetId = [int]$State['pid']
  $proc = Get-Process -Id $targetId -ErrorAction SilentlyContinue
  if (-not $proc) { return @{ exists = $false; matches = $false; reason = 'process-not-running'; process = $null } }
  $startTicks = $proc.StartTime.ToUniversalTime().Ticks.ToString()
  if (-not $State.ContainsKey('processStartTimeUtcTicks') -or [string]$State['processStartTimeUtcTicks'] -ne $startTicks) {
    return @{ exists = $true; matches = $false; reason = 'start-time-mismatch'; process = $proc }
  }
  $wmi = Get-CimInstance Win32_Process -Filter "ProcessId = $targetId" -ErrorAction SilentlyContinue
  $cmd = if ($wmi -and $wmi.CommandLine) { [string]$wmi.CommandLine } else { '' }
  $hasCli = $cmd -match '(?i)apps[\\/]server[\\/]src[\\/]cli\.ts'
  $data = [string]$State['dataDir']
  $hasData = $cmd.IndexOf($data, [System.StringComparison]::OrdinalIgnoreCase) -ge 0
  $hasPort = $cmd -match ('--port\s+' + [regex]::Escape([string]$State['port']) + '(\s|$)')
  return @{ exists = $true; matches = ($hasCli -and $hasData -and $hasPort); reason = if ($hasCli -and $hasData -and $hasPort) { 'ok' } else { 'command-line-mismatch' }; process = $proc; commandLine = $cmd }
}

function Get-WtStatusInternal {
  param([hashtable]$Context)
  $stateInfo = Read-WtServerState -Context $Context
  $listeners = @(Get-WtTcpListeners -Port ([int]$Context.EffectivePort))
  $listenerStrings = @($listeners | ForEach-Object { "$($_['Address']):$($_['Port'])" })
  $health = Get-WtHealthProbe -Context $Context
  $base = [ordered]@{ command = 'status'; ok = $false; exitCode = 1; state = 'unhealthy'; running = $false; healthy = $false; pid = $null; port = [int]$Context.EffectivePort; healthUrl = $Context.HealthUrl; loopbackOnly = $null; listeners = $listenerStrings; stateFile = $Context.StateFile; health = $health; message = '' }
  if (-not $stateInfo.exists) {
    if ($health.healthy) { $base.state = 'unmanaged'; $base.message = "端口 $($Context.EffectivePort) 上有未受本控制面管理的 wto-server (PID $($health.pid))" }
    else { $base.state = 'stopped'; $base.exitCode = 3; $base.message = '服务已停止（无状态文件，健康端点未响应）' }
    return $base
  }
  if (-not $stateInfo.valid) { $base.message = "状态文件损坏: $($stateInfo.error)"; return $base }
  $state = $stateInfo.data
  if ([int]$state['port'] -ne [int]$Context.EffectivePort) { $base.message = "状态端口 $($state['port']) 与当前目标端口 $($Context.EffectivePort) 不一致"; $base.pid = [int]$state['pid']; return $base }
  $identity = Test-WtProcessIdentity -Context $Context -State $state
  if (-not $identity.exists) { $base.message = "状态文件中的进程 PID $($state['pid']) 已不存在（陈旧状态文件可用 stop 清理，或核查日志）"; return $base }
  $base.pid = [int]$state['pid']
  if (-not $identity.matches) { $base.message = "PID $($state['pid']) 存在但身份校验未通过: $($identity.reason)；未执行任何结束操作"; return $base }
  $base.running = $true
  $ownListeners = @($listeners | Where-Object { [int]$_['ProcessId'] -eq $base.pid })
  $allLoopback = ($ownListeners.Count -gt 0) -and (@($ownListeners | Where-Object { -not (Test-WtLoopbackAddress ([string]$_['Address'])) }).Count -eq 0)
  $base.loopbackOnly = $allLoopback
  $pidMatches = $health.healthy -and ([int]$health.pid -eq $base.pid)
  if ($pidMatches -and $allLoopback) {
    $base.state = 'running'; $base.healthy = $true; $base.ok = $true; $base.exitCode = 0; $base.message = "受管服务运行正常，PID $($base.pid)，监听 127.0.0.1:$($Context.EffectivePort)"
  } elseif (-not $health.healthy) { $base.message = "进程存活但健康端点异常: $($health.error)" }
  elseif (-not $pidMatches) { $base.message = "健康端点 PID $($health.pid) 与状态 PID $($base.pid) 不一致" }
  else { $base.message = '监听地址未全部限定为回环地址' }
  return $base
}

. (Join-Path $PSScriptRoot 'WtPrivate.Operations.ps1')
