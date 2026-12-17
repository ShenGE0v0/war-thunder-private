# 本文件由 WtPrivate.psm1 点源加载；包含控制面各命令的实现。

function New-WtCheck {
  param([string]$Id, [string]$Status, [string]$Message, $Details = $null)
  return [ordered]@{ id = $Id; status = $Status; message = $Message; details = $Details }
}

function Get-WtDiskFreeInfo {
  param([string]$Path)
  $root = [System.IO.Path]::GetPathRoot($Path)
  $drive = [System.IO.DriveInfo]::new($root)
  return @{ root = $root; freeBytes = [long]$drive.AvailableFreeSpace; totalBytes = [long]$drive.TotalSize; freeGiB = [Math]::Round([double]$drive.AvailableFreeSpace / 1GB, 2) }
}

function Get-WtGameCopyMarker {
  param([hashtable]$Context)
  $gameCopy = $Context.Paths['gameCopy']
  $markerPath = Join-Path $gameCopy '.wt-private-copy.json'
  $result = @{ exists = $false; valid = $false; path = $markerPath; data = $null; error = $null; gameCopyExists = (Test-Path -LiteralPath $gameCopy -PathType Container) }
  if (-not (Test-Path -LiteralPath $markerPath -PathType Leaf)) { return $result }
  $result.exists = $true
  try {
    $data = Get-Content -LiteralPath $markerPath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable -Depth 20
    $result.data = $data
    $result.valid = ($data['app'] -eq 'wt-private' -and $data['kind'] -eq 'game-copy' -and [int]$data['schemaVersion'] -eq 1 -and $data['sourceStockGame'] -and $data['sourceVersion'])
    if (-not $result.valid) { $result.error = '托管标记字段不符合约定' }
  } catch { $result.error = $_.Exception.Message }
  return $result
}

function Get-WtCopyCfgPort {
  param([string]$GameCopy)
  $cfg = Join-Path $GameCopy 'win64\wto_ws.cfg'
  if (-not (Test-Path -LiteralPath $cfg -PathType Leaf)) { return $null }
  $first = Get-Content -LiteralPath $cfg -Encoding UTF8 -TotalCount 12 -ErrorAction SilentlyContinue | Where-Object { $_ -match '^port=(\d+)\s*$' } | Select-Object -First 1
  if ($first -and $first -match '^port=(\d+)') { return [int]$Matches[1] }
  return $null
}

function Get-WtDoctorInternal {
  param([hashtable]$Context)
  $checks = @()
  $psVersion = $PSVersionTable.PSVersion
  $checks += New-WtCheck 'powershell' $(if ($psVersion.Major -ge 7) { 'ok' } else { 'fail' }) "PowerShell $($psVersion.ToString())" @{ required = '7+'; version = $psVersion.ToString() }
  $checks += New-WtCheck 'os' $(if ($IsWindows -and [Environment]::Is64BitOperatingSystem) { 'ok' } else { 'fail' }) "Windows x64: $([Environment]::OSVersion.VersionString)" @{ isWindows = $IsWindows; is64Bit = [Environment]::Is64BitOperatingSystem }
  $nodeInfo = Get-WtNodeInfo -Context $Context
  if ($nodeInfo.ok) {
    $nodeOk = $nodeInfo.major -ge $Context.MinimumNodeMajor
    $checks += New-WtCheck 'node' $(if ($nodeOk) { 'ok' } else { 'fail' }) "Node $($nodeInfo.version)（最低 v$($Context.MinimumNodeMajor)+）" @{ path = $nodeInfo.path; version = $nodeInfo.version; minimumMajor = $Context.MinimumNodeMajor }
  } else { $checks += New-WtCheck 'node' 'fail' "Node 检查失败: $($nodeInfo.error)" @{ path = $nodeInfo.path } }
  $preflight = $null; $preflightError = $null
  if ($nodeInfo.ok) {
    try {
      $pf = Invoke-WtPreflightInternal -Context $Context
      if ($pf.parsed) { $preflight = $pf.data } else { $preflightError = "预检脚本输出异常: $($pf.error) $($pf.stderr)".Trim() }
    } catch { $preflightError = $_.Exception.Message }
  } else { $preflightError = 'Node 不可用，未运行预检脚本' }
  if ($null -eq $preflight) {
    $preflight = @{ ok = $false; ready = $false; errors = @([ordered]@{ code = 'preflight-failed'; message = $preflightError }); warnings = @(); upstream = @{}; native = @{}; patches = @{}; client = @{}; compatibility = @{ ready = $false; checked = $false; gameVersion = $null; patchTotals = $null; applied = $null; unavailableCount = $null; unavailable = @{}; essentialBlockers = @() } }
  }
  $up = $preflight['upstream']
  $reqOk = $false; $commitOk = $false; $upDeps = $false
  if ($up -is [System.Collections.IDictionary]) {
    $reqOk = ($up['requiredFiles'] -is [System.Collections.IDictionary]) -and (@($up['requiredFiles'].Values | Where-Object { -not $_ }).Count -eq 0) -and @($up['requiredFiles'].Keys).Count -ge 4
    $commitOk = [bool]$up['commitMatches']
    $upDeps = [bool]$up['nodeModulesPresent']
  }
  $checks += New-WtCheck 'upstream' $(if ($commitOk -and $reqOk) { 'ok' } else { 'fail' }) "上游 commit $($up['actualCommit'])（期望 $($Context.ExpectedCommit.Substring(0, [Math]::Min(8, $Context.ExpectedCommit.Length)))…）；脚本文件$(if ($reqOk) { '齐备' } else { '缺失' })" @{ path = $Context.Paths['upstream']; actualCommit = $up['actualCommit']; expectedCommit = $Context.ExpectedCommit; requiredFiles = $up['requiredFiles'] }
  $checks += New-WtCheck 'node-dependencies' $(if ($upDeps) { 'ok' } else { 'fail' }) $(if ($upDeps) { '上游 node_modules 已安装' } else { '上游 node_modules 缺失，需先安装依赖' }) @{ path = (Join-Path $Context.Paths['upstream'] 'node_modules') }
  $nativeInfo = $preflight['native']
  $nativeOk = ($nativeInfo -is [System.Collections.IDictionary]) -and [bool]$nativeInfo['exists'] -and [long]$nativeInfo['bytes'] -gt 0
  $checks += New-WtCheck 'native-hook' $(if ($nativeOk) { 'ok' } else { 'fail' }) $(if ($nativeOk) { "wto_ws.dll 存在（$($nativeInfo['bytes']) 字节）" } else { 'wto_ws.dll 缺失或为空' }) $nativeInfo
  $client = $preflight['client']
  $clientOk = $false; $clientMsg = '客户端预检未执行或数据缺失'
  if ($client -is [System.Collections.IDictionary] -and $client['files'] -is [System.Collections.IDictionary] -and @($client['files'].Keys).Count -gt 0) {
    $allHashOk = @($client['files'].Values | Where-Object { -not $_['matches'] }).Count -eq 0
    $versionOk = [bool]$client['versionMatches']
    $clientOk = $allHashOk -and $versionOk
    $clientMsg = "原版版本 $($client['gameVersion'])；核心文件哈希 $([Math]::Min(@($client['files'].Values | Where-Object { $_['matches'] }).Count, @($client['files'].Keys).Count))/$(@($client['files'].Keys).Count) 匹配"
  }
  $checks += New-WtCheck 'client' $(if ($clientOk) { 'ok' } else { 'fail' }) $clientMsg $client
  $pat = $preflight['patches']
  $patOk = ($pat -is [System.Collections.IDictionary]) -and [bool]$pat['countsMatch'] -and ($null -ne $pat['summary'])
  $patMsg = if ($pat -is [System.Collections.IDictionary] -and $pat['summary']) { "补丁集定义: exe $($pat['summary'].exePatches) / GUI $($pat['summary'].guiPatches) / native $($pat['summary'].nativeModules)；数量匹配=$([bool]$pat['countsMatch'])" } else { '补丁集清单未加载' }
  $checks += New-WtCheck 'patches' $(if ($patOk) { 'ok' } else { 'fail' }) $patMsg $pat
  $compat = $preflight['compatibility']
  $compatOk = ($compat -is [System.Collections.IDictionary]) -and [bool]$compat['checked'] -and [bool]$compat['ready']
  $compatMsg = '兼容性预检未执行'
  if ($compat -is [System.Collections.IDictionary] -and $null -ne $compat['applied'] -and $null -ne $compat['patchTotals']) {
    $a = $compat['applied']; $t = $compat['patchTotals']; $u = [int]$compat['unavailableCount']
    $compatMsg = "exe $($a['exe'])/$($t['exe'])，GUI $($a['gui'])/$($t['gui'])，native $($a['native'])/$($t['native'])，未命中/依赖缺失 $u 项"
    if (-not $compatOk) { $compatMsg += '；当前客户端尚无完整可用适配，build 会被阻止' }
  }
  $checks += New-WtCheck 'compatibility' $(if ($compatOk) { 'ok' } else { 'fail' }) $compatMsg $compat
  $checks += New-WtCheck 'paths' 'ok' '路径配置通过只读与防误删校验' @{ stockGame = $Context.Paths['stockGame']; gameCopy = $Context.Paths['gameCopy']; dataDir = $Context.Paths['dataDir']; patches = $Context.Paths['patches'] }
  $diskDetails = @{}; $diskOk = $true; $minFree = [double]$Context.MinimumFreeSpaceGiB
  foreach ($key in @('gameCopy','dataDir')) {
    try { $di = Get-WtDiskFreeInfo -Path $Context.Paths[$key]; $diskDetails[$key] = $di; if ($di.freeGiB -lt $minFree) { $diskOk = $false } }
    catch { $diskOk = $false; $diskDetails[$key] = @{ error = $_.Exception.Message } }
  }
  $freeText = @($diskDetails.Keys | Sort-Object | ForEach-Object { "$($_): $($diskDetails[$_]['freeGiB']) GiB" }) -join '，'
  $checks += New-WtCheck 'disk' $(if ($diskOk) { 'ok' } else { 'fail' }) "可用空间 $freeText（最低要求 $minFree GiB）" $diskDetails
  $status = Get-WtStatusInternal -Context $Context
  $listenerCount = @($status['listeners']).Count
  if ($listenerCount -eq 0) { $checks += New-WtCheck 'port' 'ok' "端口 $($Context.EffectivePort) 空闲" @{ port = [int]$Context.EffectivePort; listeners = @() } }
  elseif ($status['state'] -eq 'running') { $checks += New-WtCheck 'port' 'ok' "端口 $($Context.EffectivePort) 由受管服务监听" @{ port = [int]$Context.EffectivePort; listeners = @($status['listeners']) } }
  else { $checks += New-WtCheck 'port' 'fail' "端口 $($Context.EffectivePort) 被其他进程占用: $(@($status['listeners']) -join ', ')" @{ port = [int]$Context.EffectivePort; listeners = @($status['listeners']) } }
  $serverStatus = if ($status['state'] -eq 'running') { 'ok' } elseif ($status['state'] -eq 'stopped') { 'info' } else { 'warn' }
  $checks += New-WtCheck 'server' $serverStatus $status['message'] @{ state = $status['state']; pid = $status['pid']; port = $status['port'] }
  $marker = Get-WtGameCopyMarker -Context $Context
  $copyStatus = 'info'; $copyMsg = '尚未构建游戏副本；build 将先通过预检再创建'
  if ($marker.exists -and $marker.valid) {
    $cfgPort = Get-WtCopyCfgPort -GameCopy $Context.Paths['gameCopy']
    if ($null -ne $cfgPort -and $cfgPort -eq $Context.EffectivePort) { $copyStatus = 'ok'; $copyMsg = "受管游戏副本已存在，写入端口 $cfgPort" }
    else { $copyStatus = 'warn'; $copyMsg = "受管游戏副本端口为 $cfgPort，与当前目标 $($Context.EffectivePort) 不一致；需重新 build -Port $($Context.EffectivePort)" }
  } elseif ($marker.gameCopyExists) { $copyStatus = 'warn'; $copyMsg = 'gameCopy 目录已存在但缺少有效托管标记，build 不会覆盖它' }
  $checks += New-WtCheck 'game-copy' $copyStatus $copyMsg @{ path = $Context.Paths['gameCopy']; markerExists = $marker.exists; markerValid = $marker.valid; markerError = $marker.error }
  $updateProcs = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(gjagent|launcher|aces|aces_BE)$' } | Select-Object ProcessName, Id)
  if ($updateProcs.Count -gt 0) { $checks += New-WtCheck 'updater-processes' 'warn' "检测到官方启动器/更新器或游戏进程在运行；构建或启动前建议先正常退出: $(@($updateProcs | ForEach-Object { "$($_.ProcessName)[$($_.Id)]" }) -join ', ')" @{ processes = $updateProcs } }
  else { $checks += New-WtCheck 'updater-processes' 'ok' '未发现 gjagent/launcher/aces 相关进程' @{ processes = @() } }
  $ready = (@($checks | Where-Object { $_['status'] -eq 'fail' }).Count -eq 0)
  return [ordered]@{
    command = 'doctor'; ok = $ready; exitCode = $(if ($ready) { 0 } else { 1 }); timestamp = (Get-Date).ToString('o'); ready = $ready;
    effectivePort = [int]$Context.EffectivePort; host = $Context.Host; healthUrl = $Context.HealthUrl; configPath = $Context.ConfigPath;
    checks = $checks; compatibility = $compat; errors = @($preflight['errors']); warnings = @($preflight['warnings']);
  }
}

function Invoke-WtDoctor {
  param([hashtable]$Context, [bool]$Json = $false)
  $result = Get-WtDoctorInternal -Context $Context
  if (-not $Json) {
    Write-Host ''; Write-Host '=== War Thunder 本机离线控制面 · doctor ===' -ForegroundColor Cyan
    Write-Host "配置: $($Context.ConfigPath)"; Write-Host "目标: $($Context.Host):$($Context.EffectivePort)  健康端点: $($Context.HealthUrl)"; Write-Host ''
    foreach ($c in $result.checks) {
      $tag = switch ($c['status']) { 'ok' { '[ OK ]' } 'fail' { '[FAIL]' } 'warn' { '[WARN]' } default { '[INFO]' } }
      Write-Host ("{0} {1,-20} {2}" -f $tag, $c['id'], $c['message'])
    }
    $compat = $result.compatibility
    if ($compat -is [System.Collections.IDictionary] -and -not [bool]$compat['ready'] -and $compat['unavailable'] -is [System.Collections.IDictionary] -and $compat['unavailable'].Count -gt 0) {
      Write-Host ''; Write-Host '未命中/依赖缺失明细:' -ForegroundColor Yellow
      foreach ($id in @($compat['unavailable'].Keys | Sort-Object)) { Write-Host "  - $id : $($compat['unavailable'][$id])" }
    }
    Write-Host ''; Write-Host $(if ($result.ready) { '结论: 全部检查通过。' } else { '结论: 存在未通过项，请按上方 [FAIL] 处理；build 当前会被预检阻止。' }) -ForegroundColor $(if ($result.ready) { 'Green' } else { 'Yellow' })
    if ($result.ready -and -not $result.checks.Where({ $_.id -eq 'game-copy' -and $_.status -eq 'ok' }).Count) { Write-Host '提示: 环境已就绪，可执行 build。' }
  }
  return $result
}

function Get-WtBuildBlockingState {
  param([hashtable]$Context)
  $marker = Get-WtGameCopyMarker -Context $Context
  if ($marker.exists -and $marker.valid) {
    $sameSource = Test-WtSamePath ([string]$marker.data['sourceStockGame']) $Context.Paths['stockGame']
    $sameVersion = ([string]$marker.data['sourceVersion'] -eq $Context.ExpectedVersion)
    if (-not ($sameSource -and $sameVersion)) { return @{ blocked = $true; message = "已有受管 gameCopy 来源或版本不匹配（记录: $($marker.data['sourceStockGame']) / $($marker.data['sourceVersion'])），请改用新的 gameCopy 路径或人工迁移"; marker = $marker } }
  } elseif ($marker.gameCopyExists) {
    $entries = @(Get-ChildItem -LiteralPath $Context.Paths['gameCopy'] -Force -ErrorAction SilentlyContinue)
    if ($entries.Count -gt 0) { return @{ blocked = $true; message = "目标 gameCopy 已存在且缺少有效托管标记，已阻止覆盖: $($Context.Paths['gameCopy'])"; marker = $marker } }
  }
  return @{ blocked = $false; message = $null; marker = $marker }
}

function Invoke-WtBuild {
  param([hashtable]$Context, [bool]$Json = $false)
  $nodeInfo = Get-WtNodeInfo -Context $Context
  $blockers = @()
  $preflight = $null
  if (-not $nodeInfo.ok) { $blockers += "node: $($nodeInfo.error)" }
  else {
    try {
      $pf = Invoke-WtPreflightInternal -Context $Context
      if ($pf.parsed) { $preflight = $pf.data; foreach ($e in @($preflight['errors'])) { $blockers += "$($e['code']): $($e['message'])" } }
      else { $blockers += "preflight: $($pf.error) $($pf.stderr)".Trim() }
    } catch { $blockers += "preflight: $($_.Exception.Message)" }
  }
  $listeners = @(Get-WtTcpListeners -Port ([int]$Context.EffectivePort))
  if ($listeners.Count -gt 0) { $blockers += "port: 端口 $($Context.EffectivePort) 已被占用（$(@($listeners | ForEach-Object { "$($_['Address']):$($_['Port'])/$($_['ProcessName'])[$($_['ProcessId'])]" }) -join ', ')）；请停止该进程或使用 -Port 更换端口" }
  $copyState = Get-WtBuildBlockingState -Context $Context
  if ($copyState.blocked) { $blockers += "gameCopy: $($copyState.message)" }
  $diskDetails = @{}
  foreach ($key in @('gameCopy','dataDir')) {
    try { $di = Get-WtDiskFreeInfo -Path $Context.Paths[$key]; $diskDetails[$key] = $di; if ($di.freeGiB -lt $Context.MinimumFreeSpaceGiB) { $blockers += "disk: $key 所在卷剩余 $($di.freeGiB) GiB，低于配置最低 $($Context.MinimumFreeSpaceGiB) GiB" } }
    catch { $blockers += "disk: 无法读取 $key 所在卷空间: $($_.Exception.Message)" }
  }
  if ($blockers.Count -gt 0) {
    $result = [ordered]@{ command = 'build'; ok = $false; blocked = $true; exitCode = 3; timestamp = (Get-Date).ToString('o'); effectivePort = [int]$Context.EffectivePort; gameCopy = $Context.Paths['gameCopy']; dataDir = $Context.Paths['dataDir']; blockers = @($blockers); errors = $(if ($preflight) { @($preflight['errors']) } else { @() }); compatibility = $(if ($preflight) { $preflight['compatibility'] } else { $null }); message = '构建预检未通过，未写入任何游戏副本文件' }
    if (-not $Json) {
      Write-Host ''; Write-Host '=== build 预检未通过，已阻止构建 ===' -ForegroundColor Yellow
      Write-Host "共 $($blockers.Count) 项阻塞，未创建/修改游戏副本，未写入数据目录。"; Write-Host ''
      $compat = $result.compatibility
      if ($compat -is [System.Collections.IDictionary] -and $null -ne $compat['applied'] -and $null -ne $compat['patchTotals']) {
        $a = $compat['applied']; $t = $compat['patchTotals']
        Write-Host "补丁命中: exe $($a['exe'])/$($t['exe'])，GUI $($a['gui'])/$($t['gui'])，native $($a['native'])/$($t['native'])，未命中/依赖缺失 $($compat['unavailableCount']) 项"
        if (@($compat['essentialBlockers']).Count -gt 0) { Write-Host "关键阻塞项: $(@($compat['essentialBlockers'] | ForEach-Object { $_['id'] }) -join ', ')" -ForegroundColor Yellow }
      }
      Write-Host ''; foreach ($b in $blockers) { Write-Host "  - $b" }
      Write-Host ''; Write-Host '提示: 兼容性适配完成且上述阻塞清零后重新运行 build；当前状态不代表服务可构建/可玩。' -ForegroundColor Yellow
    }
    return $result
  }
  # 通过预检，开始准备副本并调用官方构建脚本。
  foreach ($dirKey in @('dataDir','logsDir','stateDir','tmpDir')) { [void][System.IO.Directory]::CreateDirectory($Context.Paths[$dirKey]) }
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
  $buildLog = Join-Path $Context.Paths['logsDir'] "build-$stamp.log"
  $gameCopy = $Context.Paths['gameCopy']; $stock = $Context.Paths['stockGame']; $dataDir = $Context.Paths['dataDir']; $upstream = $Context.Paths['upstream']
  $existingMarker = Get-WtGameCopyMarker -Context $Context
  $newStaging = $null; $buildOut = $null; $copyResult = $null; $createdAt = (Get-Date).ToString('o');
  $copyLog = @()
  try {
    if ($existingMarker.valid) { $buildOut = $gameCopy; $copyLog += "复用受管游戏副本: $gameCopy" }
    else {
      $parent = Split-Path -Parent $gameCopy; [void][System.IO.Directory]::CreateDirectory($parent)
      $leaf = Split-Path -Leaf $gameCopy
      $newStaging = Join-Path $parent "$leaf.staging-$stamp"
      if (Test-Path -LiteralPath $newStaging) { $newStaging = "$newStaging-$([Guid]::NewGuid().ToString('N').Substring(0,6))" }
      $buildOut = $newStaging
      if (-not $Json) { Write-Host "预检通过，正在准备独立游戏副本（模式: $($Context.CopyMode)）: $gameCopy" -ForegroundColor Cyan; Write-Host "已存在源文件只读，不执行任何针对原版的写入。" }
      $copyRun = Invoke-WtProcessCapture -FilePath $nodeInfo.path -ArgumentList @($Context.CopyHelper, '--source', $stock, '--out', $newStaging, '--mode', $Context.CopyMode, '--upstream', $upstream, '--reserve-mib', [string]$Context.CopyReserveMiB) -WorkingDirectory $Context.RepoRoot -TimeoutMs 0
      $copyLog += $copyRun.StdOut; $copyLog += $copyRun.StdErr
      $copyParsed = $null
      try { $copyParsed = $copyRun.StdOut | ConvertFrom-Json -AsHashtable -Depth 10 } catch {}
      if ($copyRun.ExitCode -ne 0 -or -not $copyParsed -or -not $copyParsed['ok']) {
        $msg = if ($copyParsed -and $copyParsed['error']) { [string]$copyParsed['error'] } else { ($copyRun.StdErr + $copyRun.StdOut).Trim() }
        if (Test-Path -LiteralPath $newStaging) { Remove-Item -LiteralPath $newStaging -Recurse -Force -ErrorAction SilentlyContinue }
        [System.IO.File]::WriteAllText($buildLog, ($copyLog -join "`n") + "`n", [System.Text.UTF8Encoding]::new($false))
        if (-not $Json) { Write-Host "准备游戏副本失败: $msg" -ForegroundColor Red; Write-Host "日志: $buildLog" }
        return [ordered]@{ command = 'build'; ok = $false; blocked = $false; exitCode = 1; message = "准备游戏副本失败: $msg"; buildLog = $buildLog; gameCopy = $gameCopy }
      }
      $copyResult = $copyParsed
      if (-not $Json) { Write-Host "副本文件准备完成: 总计 $($copyResult['totalFiles']) 个文件，硬链接 $($copyResult['linkedFiles']) 个（$([Math]::Round([double]$copyResult['linkedBytes']/1GB,2)) GiB），实际复制 $($copyResult['copiedFiles']) 个（$([Math]::Round([double]$copyResult['copiedBytes']/1GB,2)) GiB）。" }
    }
    if (-not $Json) { Write-Host "正在调用上游官方构建脚本（端口 $($Context.EffectivePort)，补丁集 $($Context.Paths['patches'])）..." -ForegroundColor Cyan }
    $upstreamBuildScript = Join-Path $upstream 'scripts\build-game-copy.ts'
    $buildArgs = @($upstreamBuildScript, '--game', $stock, '--out', $buildOut, '--data', $dataDir, '--port', [string]$Context.EffectivePort, '--patches', $Context.Paths['patches'], '--native', $Context.Paths['nativeDir'], '--verbose')
    $buildRun = Invoke-WtProcessCapture -FilePath $nodeInfo.path -ArgumentList $buildArgs -WorkingDirectory $upstream -TimeoutMs 1800000
    $logParts = @("# wt-private build log", "startedAt=$((Get-Date).ToString('o'))", "port=$($Context.EffectivePort)", "gameCopy=$gameCopy", "buildOut=$buildOut", '', '## copy helper', ($copyLog -join "`n"), '', '## upstream build stdout', $buildRun.StdOut, '', '## upstream build stderr', $buildRun.StdErr, '', "exitCode=$($buildRun.ExitCode)")
    [System.IO.File]::WriteAllText($buildLog, ($logParts -join "`n") + "`n", [System.Text.UTF8Encoding]::new($false))
    if (-not $Json) {
      if ($buildRun.StdOut.Trim()) { foreach ($line in ($buildRun.StdOut.TrimEnd() -split "`r?`n")) { Write-Host "  $line" } }
      if ($buildRun.StdErr.Trim()) { Write-Host $buildRun.StdErr.TrimEnd() -ForegroundColor Yellow }
    }
    if ($buildRun.ExitCode -ne 0) {
      if ($newStaging -and (Test-Path -LiteralPath $newStaging)) { Remove-Item -LiteralPath $newStaging -Recurse -Force -ErrorAction SilentlyContinue }
      if (-not $Json) { Write-Host "官方构建脚本失败（退出码 $($buildRun.ExitCode)），已清理本次暂存副本；日志: $buildLog" -ForegroundColor Red }
      return [ordered]@{ command = 'build'; ok = $false; blocked = $false; exitCode = 1; message = "官方构建脚本失败，退出码 $($buildRun.ExitCode)"; buildLog = $buildLog; gameCopy = $gameCopy }
    }
    $hashRun = Invoke-WtProcessCapture -FilePath $nodeInfo.path -ArgumentList @($Context.PreflightHelper, '--config', $Context.ConfigPath, '--repo-root', $Context.RepoRoot, '--hashes-only') -WorkingDirectory $Context.RepoRoot -TimeoutMs 120000
    $hashData = $null; try { $hashData = $hashRun.StdOut | ConvertFrom-Json -AsHashtable -Depth 15 } catch {}
    $hashMismatch = @(); if ($hashData -and $hashData['client'] -and $hashData['client']['files']) { foreach ($k in $hashData['client']['files'].Keys) { if (-not $hashData['client']['files'][$k]['matches']) { $hashMismatch += $k } } } else { $hashMismatch += 'hash-check-failed' }
    if ($hashMismatch.Count -gt 0) {
      if ($newStaging -and (Test-Path -LiteralPath $newStaging)) { Remove-Item -LiteralPath $newStaging -Recurse -Force -ErrorAction SilentlyContinue }
      $msg = "构建后原版核心文件完整性校验失败: $($hashMismatch -join ', ')（原版可能被外部更新或修改）"
      if (-not $Json) { Write-Host $msg -ForegroundColor Red; Write-Host "日志: $buildLog" }
      return [ordered]@{ command = 'build'; ok = $false; blocked = $false; exitCode = 1; message = $msg; buildLog = $buildLog; gameCopy = $gameCopy }
    }
    $cfgPath = Join-Path $buildOut 'win64\wto_ws.cfg'
    $cfgPort = if (Test-Path -LiteralPath $cfgPath) { Get-WtCopyCfgPort -GameCopy $buildOut } else { $null }
    if ($null -eq $cfgPort -or $cfgPort -ne [int]$Context.EffectivePort) {
      if ($newStaging -and (Test-Path -LiteralPath $newStaging)) { Remove-Item -LiteralPath $newStaging -Recurse -Force -ErrorAction SilentlyContinue }
      $msg = "构建产物缺少约定的 wto_ws.cfg 端口或端口不匹配（期望 $($Context.EffectivePort)，实际 $cfgPort）"
      if (-not $Json) { Write-Host $msg -ForegroundColor Red; Write-Host "日志: $buildLog" }
      return [ordered]@{ command = 'build'; ok = $false; blocked = $false; exitCode = 1; message = $msg; buildLog = $buildLog; gameCopy = $gameCopy }
    }
    $builtAt = (Get-Date).ToString('o')
    $markerObj = [ordered]@{ app = 'wt-private'; kind = 'game-copy'; schemaVersion = 1; sourceStockGame = $stock; sourceVersion = $Context.ExpectedVersion; copyMode = $Context.CopyMode; createdAt = $(if ($existingMarker.valid) { $existingMarker.data['createdAt'] } else { $createdAt }); updatedAt = $builtAt; lastBuild = [ordered]@{ builtAt = $builtAt; port = [int]$Context.EffectivePort; upstreamCommit = [string]$preflight['upstream']['actualCommit']; upstreamDir = $upstream; patchesDir = $Context.Paths['patches']; nativeDllSha256 = [string]$preflight['native']['sha256']; patchTotals = $preflight['compatibility']['patchTotals']; applied = $preflight['compatibility']['applied'] } }
    Write-WtJsonFile -Path (Join-Path $buildOut '.wt-private-copy.json') -Object $markerObj
    if ($newStaging) {
      if (Test-Path -LiteralPath $gameCopy) { $entries = @(Get-ChildItem -LiteralPath $gameCopy -Force -ErrorAction SilentlyContinue); if ($entries.Count -eq 0) { Remove-Item -LiteralPath $gameCopy -Force } else { throw "目标目录在构建期间出现内容，未覆盖: $gameCopy" } }
      Move-Item -LiteralPath $newStaging -Destination $gameCopy
      $newStaging = $null
    }
    $sourceHashes = @{}; foreach ($k in $hashData['client']['files'].Keys) { $sourceHashes[$k] = [string]$hashData['client']['files'][$k]['actualSha256'] }
    $stateObj = [ordered]@{ schemaVersion = 1; builtAt = $builtAt; gameCopy = $gameCopy; dataDir = $dataDir; port = [int]$Context.EffectivePort; sourceVersion = $Context.ExpectedVersion; sourceStockGame = $stock; sourceHashes = $sourceHashes; upstreamCommit = [string]$preflight['upstream']['actualCommit']; patchesDir = $Context.Paths['patches']; patchTotals = $preflight['compatibility']['patchTotals']; applied = $preflight['compatibility']['applied']; nativeDllSha256 = [string]$preflight['native']['sha256']; copy = $copyResult; reusedCopy = [bool]$existingMarker.valid; buildLog = $buildLog; markerPath = (Join-Path $gameCopy '.wt-private-copy.json') }
    Write-WtJsonFile -Path $Context.BuildStateFile -Object $stateObj
    $result = [ordered]@{ command = 'build'; ok = $true; blocked = $false; exitCode = 0; timestamp = (Get-Date).ToString('o'); message = "构建完成，原版核心哈希保持不变"; gameCopy = $gameCopy; dataDir = $dataDir; port = [int]$Context.EffectivePort; copyMode = $Context.CopyMode; reusedCopy = [bool]$existingMarker.valid; copy = $copyResult; sourceHashes = $sourceHashes; buildLog = $buildLog; buildState = $Context.BuildStateFile; markerPath = $stateObj.markerPath; upstreamCommit = $stateObj.upstreamCommit; applied = $preflight['compatibility']['applied']; patchTotals = $preflight['compatibility']['patchTotals'] }
    if (-not $Json) {
      Write-Host ''; Write-Host '构建完成。' -ForegroundColor Green
      Write-Host "游戏副本: $gameCopy"; Write-Host "数据目录: $dataDir（当前未启动服务）"; Write-Host "端口: $($Context.EffectivePort)"; Write-Host "构建日志: $buildLog"; Write-Host "下一步: pwsh -NoProfile -File .\scripts\wt.ps1 start"
    }
    return $result
  } catch {
    if ($newStaging -and (Test-Path -LiteralPath $newStaging)) { Remove-Item -LiteralPath $newStaging -Recurse -Force -ErrorAction SilentlyContinue }
    if (-not $Json) { Write-Host "构建过程中断: $($_.Exception.Message)" -ForegroundColor Red; if (Test-Path -LiteralPath $buildLog) { Write-Host "日志: $buildLog" } }
    return [ordered]@{ command = 'build'; ok = $false; blocked = $false; exitCode = 1; message = "构建过程中断: $($_.Exception.Message)"; buildLog = $buildLog; gameCopy = $gameCopy }
  }
}

function ConvertTo-WtQuotedArgument {
  param([string]$Value)
  if ($null -eq $Value -or $Value.Length -eq 0) { return '""' }
  if ($Value -notmatch '[\s"]') { return $Value }
  $sb = [System.Text.StringBuilder]::new()
  [void]$sb.Append('"')
  $backslashes = 0
  foreach ($ch in $Value.ToCharArray()) {
    if ($ch -eq '\') { $backslashes++; [void]$sb.Append('\') }
    elseif ($ch -eq '"') { [void]$sb.Append('\', $backslashes + 1); [void]$sb.Append('"'); $backslashes = 0 }
    else { $backslashes = 0; [void]$sb.Append($ch) }
  }
  if ($backslashes -gt 0) { [void]$sb.Append('\', $backslashes) }
  [void]$sb.Append('"')
  return $sb.ToString()
}

function Get-WtLogTail {
  param([string]$Path, [int]$Lines = 12)
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
  try { return (@(Get-Content -LiteralPath $Path -Tail $Lines -Encoding UTF8 -ErrorAction SilentlyContinue) -join "`n").Trim() } catch { return '' }
}

function Invoke-WtStatus {
  param([hashtable]$Context, [bool]$Json = $false)
  $status = Get-WtStatusInternal -Context $Context
  if (-not $Json) {
    $label = switch ($status['state']) { 'running' { '运行中且健康' } 'stopped' { '已停止' } 'unmanaged' { '未受管服务占用端口' } default { '异常/不一致' } }
    Write-Host "服务状态: $($status['state'])（$label）"
    Write-Host "地址: $($Context.Host):$($Context.EffectivePort)  PID: $(if ($null -ne $status['pid']) { $status['pid'] } else { '-' })  loopbackOnly: $(if ($null -ne $status['loopbackOnly']) { $status['loopbackOnly'] } else { '-' })"
    Write-Host "健康端点: $($Context.HealthUrl) -> $(if ($status['healthy']) { 'healthy' } else { 'unhealthy' })"
    if (@($status['listeners']).Count -gt 0) { Write-Host "监听: $(@($status['listeners']) -join ', ')" }
    Write-Host "状态文件: $($Context.StateFile)"; Write-Host $status['message']
  }
  return $status
}

function Invoke-WtStart {
  param([hashtable]$Context, [bool]$Json = $false)
  $status = Get-WtStatusInternal -Context $Context
  if ($status['state'] -eq 'running') {
    $r = [ordered]@{ command = 'start'; ok = $true; exitCode = 0; alreadyRunning = $true; state = 'running'; healthy = $true; pid = $status['pid']; port = [int]$Context.EffectivePort; healthUrl = $Context.HealthUrl; message = $status['message'] };
    if (-not $Json) { Write-Host $r.message -ForegroundColor Green }
    return $r
  }
  $stateInfo = Read-WtServerState -Context $Context
  if ($stateInfo.exists -and -not $stateInfo.valid) {
    $msg = "状态文件损坏，先检查或人工清理: $($stateInfo.path)（$($stateInfo.error)）"
    if (-not $Json) { Write-Host $msg -ForegroundColor Red }
    return [ordered]@{ command = 'start'; ok = $false; exitCode = 1; state = 'unhealthy'; message = $msg; stateFile = $stateInfo.path }
  }
  if ($stateInfo.exists -and $stateInfo.valid) {
    $identity = Test-WtProcessIdentity -Context $Context -State $stateInfo.data
    if ($identity.exists) {
      $msg = "状态文件指向的 PID $($stateInfo.data['pid']) 仍存在但当前不健康/身份校验未通过（$($identity.reason)）；未重复启动，请先查看 status/log 或执行 stop"
      if (-not $Json) { Write-Host $msg -ForegroundColor Red }
      return [ordered]@{ command = 'start'; ok = $false; exitCode = 1; state = 'unhealthy'; pid = [int]$stateInfo.data['pid']; message = $msg }
    }
    Remove-Item -LiteralPath $stateInfo.path -Force -ErrorAction SilentlyContinue
  }
  $blockers = @()
  $marker = Get-WtGameCopyMarker -Context $Context
  if (-not ($marker.exists -and $marker.valid)) {
    $why = if (-not $marker.gameCopyExists) { "游戏副本尚未构建: $($Context.Paths['gameCopy'])" } elseif ($marker.exists) { "游戏副本托管标记无效: $($marker.error)" } else { "gameCopy 存在但缺少受管构建标记: $($Context.Paths['gameCopy'])" }
    $blockers += $why
  } else {
    if (-not (Test-WtSamePath ([string]$marker.data['sourceStockGame']) $Context.Paths['stockGame']) -or [string]$marker.data['sourceVersion'] -ne $Context.ExpectedVersion) { $blockers += '游戏副本记录的来源/版本与当前配置不一致，请重新 build' }
    foreach ($rel in @('win64\aces.exe','win64\wto_ws.dll','win64\wto_ws.cfg','char.vromfs.bin','aces.vromfs.bin','gui.vromfs.bin')) { if (-not (Test-Path -LiteralPath (Join-Path $Context.Paths['gameCopy'] $rel) -PathType Leaf)) { $blockers += "构建产物缺失: $rel" } }
    $cfgPort = Get-WtCopyCfgPort -GameCopy $Context.Paths['gameCopy']
    if ($null -eq $cfgPort) { $blockers += '无法从 win64\wto_ws.cfg 读取构建端口，请重新 build' } elseif ($cfgPort -ne [int]$Context.EffectivePort) { $blockers += "副本构建端口为 $cfgPort，与当前启动端口 $($Context.EffectivePort) 不一致；请先 build -Port $($Context.EffectivePort)" }
  }
  $listeners = @(Get-WtTcpListeners -Port ([int]$Context.EffectivePort))
  if ($listeners.Count -gt 0) { $blockers += "端口 $($Context.EffectivePort) 已被占用: $(@($listeners | ForEach-Object { "$($_['Address']):$($_['Port'])/$($_['ProcessName'])[$($_['ProcessId'])]" }) -join ', ')" }
  $nodeInfo = Get-WtNodeInfo -Context $Context
  if (-not $nodeInfo.ok) { $blockers += "Node 不可用: $($nodeInfo.error)" } elseif ($nodeInfo.major -lt $Context.MinimumNodeMajor) { $blockers += "Node 版本 $($nodeInfo.version) 低于最低要求 v$($Context.MinimumNodeMajor)" }
  $serverScript = Join-Path $Context.Paths['upstream'] 'apps\server\src\cli.ts'
  if (-not (Test-Path -LiteralPath $serverScript -PathType Leaf)) { $blockers += "上游服务入口缺失: $serverScript" }
  if ($blockers.Count -gt 0) {
    $msg = "启动前置条件未满足，未启动服务: $($blockers -join '；')"
    if (-not $Json) { Write-Host $msg -ForegroundColor Yellow }
    return [ordered]@{ command = 'start'; ok = $false; exitCode = 3; blocked = $true; state = 'stopped'; blockers = @($blockers); message = $msg }
  }
  foreach ($dirKey in @('dataDir','logsDir','stateDir','tmpDir')) { [void][System.IO.Directory]::CreateDirectory($Context.Paths[$dirKey]) }
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
  $stdoutLog = Join-Path $Context.Paths['logsDir'] "server-$stamp.out.log"
  $stderrLog = Join-Path $Context.Paths['logsDir'] "server-$stamp.err.log"
  $argsArray = @($serverScript, '--game', $Context.Paths['gameCopy'], '--data', $Context.Paths['dataDir'], '--port', [string]$Context.EffectivePort)
  if (-not $Json) { Write-Host "正在启动本地服务（首次数据集提取约需 15–20 秒，最长等待 $($Context.StartupTimeoutSeconds) 秒）..." -ForegroundColor Cyan }
  $serverProcessId = $null
  $startedAt = (Get-Date).ToString('o')
  try {
    $resultFile = Join-Path $Context.Paths['tmpDir'] "launch-$stamp.json"
    if (Test-Path -LiteralPath $resultFile) { Remove-Item -LiteralPath $resultFile -Force -ErrorAction SilentlyContinue }
    $launchArgs = @($Context.LaunchHelper, '--node', $nodeInfo.path, '--cwd', $Context.Paths['upstream'], '--stdout', $stdoutLog, '--stderr', $stderrLog, '--result', $resultFile, '--') + $argsArray
    $launchArgString = (@($launchArgs | ForEach-Object { ConvertTo-WtQuotedArgument ([string]$_) }) -join ' ')
    [void](Start-Process -FilePath $nodeInfo.path -ArgumentList $launchArgString -WorkingDirectory $Context.RepoRoot -WindowStyle Hidden -PassThru -ErrorAction Stop)
    $waitForResult = [DateTime]::UtcNow.AddSeconds(20)
    while (-not (Test-Path -LiteralPath $resultFile -PathType Leaf) -and [DateTime]::UtcNow -lt $waitForResult) { Start-Sleep -Milliseconds 100 }
    if (-not (Test-Path -LiteralPath $resultFile -PathType Leaf)) { throw '后台启动助手在 20 秒内未返回结果（详见启动日志）' }
    $launchInfo = $null
    try { $launchInfo = Get-Content -LiteralPath $resultFile -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable -Depth 6 } catch {}
    Remove-Item -LiteralPath $resultFile -Force -ErrorAction SilentlyContinue
    if (-not $launchInfo -or -not $launchInfo['ok']) {
      $why = if ($launchInfo -and $launchInfo['error']) { [string]$launchInfo['error'] } else { '启动助手结果无法解析' }
      throw "后台启动助手失败: $why"
    }
    $serverProcessId = [int]$launchInfo['pid']
    $managedProcess = Get-Process -Id $serverProcessId -ErrorAction Stop
    $startTicks = $managedProcess.StartTime.ToUniversalTime().Ticks.ToString()
    $stateObj = [ordered]@{ schemaVersion = 1; pid = $serverProcessId; processStartTimeUtcTicks = $startTicks; startedAt = $startedAt; port = [int]$Context.EffectivePort; host = '127.0.0.1'; healthUrl = $Context.HealthUrl; gameCopy = $Context.Paths['gameCopy']; dataDir = $Context.Paths['dataDir']; upstream = $Context.Paths['upstream']; cliScript = $serverScript; nodeExecutable = $nodeInfo.path; stdoutLog = $stdoutLog; stderrLog = $stderrLog; configPath = $Context.ConfigPath }
    Write-WtJsonFile -Path $Context.StateFile -Object $stateObj
  } catch {
    if ($serverProcessId) { $p = Get-Process -Id $serverProcessId -ErrorAction SilentlyContinue; if ($p) { try { Stop-Process -Id $serverProcessId -Force -ErrorAction SilentlyContinue } catch {} } }
    $msg = "启动进程失败: $($_.Exception.Message)"
    if (-not $Json) { Write-Host $msg -ForegroundColor Red }
    return [ordered]@{ command = 'start'; ok = $false; exitCode = 1; state = 'failed'; message = $msg; stdoutLog = $stdoutLog; stderrLog = $stderrLog }
  }
  $deadline = [DateTime]::UtcNow.AddSeconds([int]$Context.StartupTimeoutSeconds)
  $healthy = $false; $lastHealth = $null; $ownListeners = @()
  while ([DateTime]::UtcNow -lt $deadline) {
    if (-not (Get-Process -Id $serverProcessId -ErrorAction SilentlyContinue)) { break }
    $lastHealth = Get-WtHealthProbe -Context $Context
    if ($lastHealth.healthy -and [int]$lastHealth.pid -eq $serverProcessId) {
      $ownListeners = @(Get-WtTcpListeners -Port ([int]$Context.EffectivePort) | Where-Object { [int]$_['ProcessId'] -eq $serverProcessId })
      if ($ownListeners.Count -gt 0 -and @($ownListeners | Where-Object { -not (Test-WtLoopbackAddress ([string]$_['Address'])) }).Count -eq 0) { $healthy = $true; break }
    }
    Start-Sleep -Milliseconds 300
  }
  if (-not $healthy) {
    $exited = -not [bool](Get-Process -Id $serverProcessId -ErrorAction SilentlyContinue)
    if (-not $exited) { try { Stop-Process -Id $serverProcessId -Force -ErrorAction Stop } catch {} }
    $stopDeadline = [DateTime]::UtcNow.AddSeconds(5); while ([DateTime]::UtcNow -lt $stopDeadline -and (Get-Process -Id $serverProcessId -ErrorAction SilentlyContinue)) { Start-Sleep -Milliseconds 150 }
    Remove-Item -LiteralPath $Context.StateFile -Force -ErrorAction SilentlyContinue
    $errTail = Get-WtLogTail -Path $stderrLog -Lines 15; $outTail = Get-WtLogTail -Path $stdoutLog -Lines 15
    $reason = if ($exited) { '服务进程提前退出（详见日志）' } else { "等待 $($Context.StartupTimeoutSeconds) 秒后健康检查仍未通过" }
    $detail = if ($lastHealth -and $lastHealth.error) { "；最后健康探测: $($lastHealth.error)" } else { '' }
    if (-not $Json) { Write-Host "$reason$detail" -ForegroundColor Red; if ($outTail) { Write-Host '--- stdout 尾部 ---'; Write-Host $outTail }; if ($errTail) { Write-Host '--- stderr 尾部 ---' -ForegroundColor Yellow; Write-Host $errTail }; Write-Host "日志: $stdoutLog 、 $stderrLog" }
    return [ordered]@{ command = 'start'; ok = $false; exitCode = 1; state = 'failed'; message = "$reason$detail"; stdoutLog = $stdoutLog; stderrLog = $stderrLog; stdoutTail = $outTail; stderrTail = $errTail }
  }
  $result = [ordered]@{ command = 'start'; ok = $true; exitCode = 0; alreadyRunning = $false; state = 'running'; healthy = $true; pid = $serverProcessId; port = [int]$Context.EffectivePort; healthUrl = $Context.HealthUrl; health = $lastHealth; listeners = @($ownListeners | ForEach-Object { "$($_['Address']):$($_['Port'])" }); loopbackOnly = $true; stdoutLog = $stdoutLog; stderrLog = $stderrLog; stateFile = $Context.StateFile; message = "受管本地服务已启动并通过健康检查，PID $serverProcessId" }
  if (-not $Json) { Write-Host ''; Write-Host $result.message -ForegroundColor Green; Write-Host "健康端点: $($Context.HealthUrl) -> {app:$($lastHealth.app), pid:$($lastHealth.pid)}"; Write-Host "监听: $(@($result.listeners) -join ', ')"; Write-Host "日志: $stdoutLog / $stderrLog" }
  return $result
}

function Invoke-WtStop {
  param([hashtable]$Context, [bool]$Json = $false)
  $stateInfo = Read-WtServerState -Context $Context
  if (-not $stateInfo.exists) {
    $health = Get-WtHealthProbe -Context $Context
    $unmanaged = [bool]$health.healthy
    if ($unmanaged) {
      $msg = "未发现受管服务状态文件；当前配置端口 $($Context.EffectivePort) 上有未受管 wto-server (PID $($health.pid))，未执行任何结束操作。受管服务视为已停止。"
      if (-not $Json) { Write-Host $msg -ForegroundColor Yellow }
    } else {
      $msg = '服务已处于停止状态（无状态文件，健康端点未响应）。'
      if (-not $Json) { Write-Host $msg -ForegroundColor Green }
    }
    return [ordered]@{ command = 'stop'; ok = $true; exitCode = 0; stopped = $false; alreadyStopped = $true; unmanagedDetected = $unmanaged; message = $msg }
  }
  if (-not $stateInfo.valid) {
    $msg = "状态文件损坏，未结束任何进程: $($stateInfo.path)（$($stateInfo.error)）"
    if (-not $Json) { Write-Host $msg -ForegroundColor Red }
    return [ordered]@{ command = 'stop'; ok = $false; exitCode = 1; stopped = $false; message = $msg }
  }
  $state = $stateInfo.data; $targetId = [int]$state['pid']
  $managedPort = if ($state.ContainsKey('port') -and $null -ne $state['port']) { [int]$state['port'] } else { [int]$Context.EffectivePort }
  $identity = Test-WtProcessIdentity -Context $Context -State $state
  if (-not $identity.exists) {
    $health = Get-WtHealthProbe -Context $Context -Port $managedPort
    if ($health.healthy) { $msg = "状态 PID $targetId 已退出，但端口上仍有 wto-server PID $($health.pid)，未清理状态文件，请人工核查" } else { $msg = "状态 PID $targetId 已退出，清理陈旧状态文件"; Remove-Item -LiteralPath $stateInfo.path -Force -ErrorAction SilentlyContinue }
    if (-not $Json) { Write-Host $msg -ForegroundColor $(if ($health.healthy) { 'Yellow' } else { 'Green' }) }
    return [ordered]@{ command = 'stop'; ok = (-not $health.healthy); exitCode = $(if ($health.healthy) { 1 } else { 0 }); stopped = $false; cleanedStaleState = (-not $health.healthy); message = $msg }
  }
  if (-not $identity.matches) {
    $msg = "PID $targetId 存在但身份校验未通过（$($identity.reason)），未结束该进程；请人工确认: $($identity.commandLine)"
    if (-not $Json) { Write-Host $msg -ForegroundColor Red }
    return [ordered]@{ command = 'stop'; ok = $false; exitCode = 1; stopped = $false; pid = $targetId; message = $msg }
  }
  if (-not $Json) { Write-Host "正在停止受管本地服务 PID $targetId ..." -ForegroundColor Cyan }
  try { Stop-Process -Id $targetId -Force -ErrorAction Stop } catch {
    $msg = "结束进程失败: $($_.Exception.Message)"
    if (-not $Json) { Write-Host $msg -ForegroundColor Red }
    return [ordered]@{ command = 'stop'; ok = $false; exitCode = 1; stopped = $false; pid = $targetId; message = $msg }
  }
  $deadline = [DateTime]::UtcNow.AddSeconds([int]$Context.StopTimeoutSeconds); $gone = $false
  while ([DateTime]::UtcNow -lt $deadline) { if (-not (Get-Process -Id $targetId -ErrorAction SilentlyContinue)) { $gone = $true; break }; Start-Sleep -Milliseconds 200 }
  if (-not $gone) {
    $msg = "进程 PID $targetId 在 $($Context.StopTimeoutSeconds) 秒内仍未退出"
    if (-not $Json) { Write-Host $msg -ForegroundColor Red }
    return [ordered]@{ command = 'stop'; ok = $false; exitCode = 1; stopped = $false; pid = $targetId; message = $msg }
  }
  Remove-Item -LiteralPath $stateInfo.path -Force -ErrorAction SilentlyContinue
  $health = Get-WtHealthProbe -Context $Context -Port $managedPort
  $listeners = @(Get-WtTcpListeners -Port $managedPort)
  if ($health.healthy -or $listeners.Count -gt 0) {
    $msg = "受管进程 PID $targetId 已退出，但端口 $managedPort 上仍有监听/健康响应: $(@($listeners | ForEach-Object { "$($_['Address']):$($_['Port'])/$($_['ProcessName'])[$($_['ProcessId'])]" }) -join ', ')"
    if (-not $Json) { Write-Host $msg -ForegroundColor Yellow }
    return [ordered]@{ command = 'stop'; ok = $false; exitCode = 1; stopped = $true; pid = $targetId; port = $managedPort; message = $msg }
  }
  $msg = "受管本地服务已停止，PID $targetId 已退出，端口 $managedPort 已释放，状态文件已清理。"
  if (-not $Json) { Write-Host $msg -ForegroundColor Green }
  return [ordered]@{ command = 'stop'; ok = $true; exitCode = 0; stopped = $true; alreadyStopped = $false; pid = $targetId; port = $managedPort; stateFileRemoved = $true; message = $msg }
}

function Test-WtMaintenanceActive {
  param([hashtable]$Context)
  # 只阻止由本控制面受管状态文件确认仍在运行的进程；未受管端口由用户自行确认其归属，
  # 避免配置默认端口上的其它 wto-server 干扰以 -Port 启动的受管服务备份/恢复。
  $stateInfo = Read-WtServerState -Context $Context
  if ($stateInfo.exists -and -not $stateInfo.valid) { return @{ active = $true; pid = $null; message = '状态文件损坏，无法确认受管服务是否仍在运行；先人工检查再执行维护操作' } }
  if ($stateInfo.exists -and $stateInfo.valid) {
    $identity = Test-WtProcessIdentity -Context $Context -State $stateInfo.data
    if ($identity.exists) { return @{ active = $true; pid = [int]$stateInfo.data['pid']; message = "受管服务进程 PID $($stateInfo.data['pid']) 仍在运行；请先执行 stop" } }
  }
  return @{ active = $false; pid = $null; message = $null }
}

function Resolve-WtBackupDestination {
  param([hashtable]$Context, [string]$BackupPath = '')
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
  $defaultName = "wt-data-$stamp.zip"
  if ([string]::IsNullOrWhiteSpace($BackupPath)) {
    $dir = $Context.Paths['backupsDir']; $dest = Join-Path $dir $defaultName
  } else {
    $resolved = Get-WtFullPath -Value $BackupPath -BaseDir (Get-Location).ProviderPath
    if (Test-Path -LiteralPath $resolved -PathType Container) { $dest = Join-Path $resolved $defaultName }
    elseif ($BackupPath.EndsWith('\') -or $BackupPath.EndsWith('/')) { $dest = Join-Path $resolved $defaultName }
    else { $dest = $resolved }
  }
  $dataDir = $Context.Paths['dataDir']; $stock = $Context.Paths['stockGame']; $gameCopy = $Context.Paths['gameCopy']
  foreach ($forbidden in @($dataDir, $stock, $gameCopy)) { if ((Test-WtSamePath $dest $forbidden) -or (Test-WtPathWithin $dest $forbidden)) { Throw-WtCliError "备份目标不得位于受保护目录内: $dest" 2 } }
  return $dest
}

function New-WtDataBackupInternal {
  param([hashtable]$Context, [Parameter(Mandatory=$true)][string]$DestinationZip)
  $dataDir = $Context.Paths['dataDir']; $tmpRoot = $Context.Paths['tmpDir']; $backupsDir = Split-Path -Parent $DestinationZip
  if (-not (Test-Path -LiteralPath $dataDir -PathType Container)) { throw "数据目录不存在: $dataDir" }
  if (Test-Path -LiteralPath $DestinationZip) { throw "备份目标已存在，不覆盖: $DestinationZip" }
  [void][System.IO.Directory]::CreateDirectory($tmpRoot); [void][System.IO.Directory]::CreateDirectory($backupsDir)
  $guid = [Guid]::NewGuid().ToString('N')
  $stage = Join-Path $tmpRoot "backup-$guid"
  [void][System.IO.Directory]::CreateDirectory($stage)
  $included = @(); $excluded = @(); $copied = 0
  try {
    $excludeSet = @($Context.BackupExclude | ForEach-Object { ([string]$_).ToLowerInvariant() })
    foreach ($item in @(Get-ChildItem -LiteralPath $dataDir -Force -ErrorAction Stop)) {
      $lower = $item.Name.ToLowerInvariant()
      if ($excludeSet -contains $lower) { $excluded += $item.Name; continue }
      Copy-Item -LiteralPath $item.FullName -Destination (Join-Path $stage $item.Name) -Recurse -Force -ErrorAction Stop
      $included += $item.Name; $copied += 1
    }
    if ($included.Count -eq 0) { throw "数据目录没有可备份内容（全部被排除或为空）: $dataDir" }
    $createdAt = (Get-Date).ToString('o')
    $stagedFiles = @(Get-ChildItem -LiteralPath $stage -Recurse -File -Force -ErrorAction Stop)
    $sourceBytes = [long](($stagedFiles | Measure-Object -Property Length -Sum).Sum)
    $manifest = [ordered]@{ app = 'wt-private'; kind = 'data-backup'; schemaVersion = 1; createdAt = $createdAt; sourceDataDir = $dataDir; toolVersion = $Context.ToolVersion; includedRoots = @($included); excludedRoots = @($excluded); fileCount = $stagedFiles.Count; sourceBytes = $sourceBytes }
    Write-WtJsonFile -Path (Join-Path $stage 'manifest.json') -Object $manifest
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    $level = [System.Enum]::Parse([System.IO.Compression.CompressionLevel], $Context.BackupCompression)
    [System.IO.Compression.ZipFile]::CreateFromDirectory($stage, $DestinationZip, $level, $false)
    $zipBytes = (Get-Item -LiteralPath $DestinationZip).Length
    return @{ ok = $true; backupPath = $DestinationZip; bytes = [long]$zipBytes; sourceBytes = $sourceBytes; fileCount = [int]$stagedFiles.Count; includedRoots = @($included); excludedRoots = @($excluded); createdAt = $createdAt; manifest = $manifest }
  } catch {
    if (Test-Path -LiteralPath $DestinationZip -PathType Leaf) { try { Remove-Item -LiteralPath $DestinationZip -Force -ErrorAction SilentlyContinue } catch {} }
    throw
  } finally {
    if (Test-Path -LiteralPath $stage) { try { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue } catch {} }
  }
}

function Invoke-WtBackup {
  param([hashtable]$Context, [string]$BackupPath = '', [bool]$Json = $false)
  try {
    $active = Test-WtMaintenanceActive -Context $Context
    if ($active.active) {
      $msg = "备份前检查失败: $($active.message)"
      if (-not $Json) { Write-Host $msg -ForegroundColor Yellow }
      return [ordered]@{ command = 'backup'; ok = $false; exitCode = 1; message = $msg }
    }
    if (-not (Test-Path -LiteralPath $Context.Paths['dataDir'] -PathType Container)) {
      $msg = "数据目录不存在，无可备份内容: $($Context.Paths['dataDir'])"
      if (-not $Json) { Write-Host $msg -ForegroundColor Yellow }
      return [ordered]@{ command = 'backup'; ok = $false; exitCode = 1; message = $msg }
    }
    $dest = Resolve-WtBackupDestination -Context $Context -BackupPath $BackupPath
    $b = New-WtDataBackupInternal -Context $Context -DestinationZip $dest
    $result = [ordered]@{ command = 'backup'; ok = $true; exitCode = 0; backupPath = $b.backupPath; bytes = $b.bytes; sourceBytes = $b.sourceBytes; fileCount = $b.fileCount; includedRoots = $b.includedRoots; excludedRoots = $b.excludedRoots; createdAt = $b.createdAt; message = '数据备份完成' }
    if (-not $Json) { Write-Host "数据备份完成: $($b.backupPath)（$([Math]::Round([double]$b.bytes/1MB,2)) MiB，$($b.fileCount) 个文件；排除: $(@($b.excludedRoots) -join ', ')）" -ForegroundColor Green }
    return $result
  } catch {
    $code = if ($_.Exception.Data.Contains('WtExitCode')) { [int]$_.Exception.Data['WtExitCode'] } else { 1 }
    $msg = "备份失败: $($_.Exception.Message)"
    if (-not $Json) { Write-Host $msg -ForegroundColor Red }
    if ($code -eq 2) { throw }
    return [ordered]@{ command = 'backup'; ok = $false; exitCode = 1; message = $msg }
  }
}

function Expand-WtBackupToStaging {
  param([hashtable]$Context, [string]$SourceZip, [string]$StagingDir)
  Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
  $zip = [System.IO.Compression.ZipFile]::OpenRead($SourceZip)
  $count = 0
  try {
    $manifestEntry = $null
    foreach ($entry in $zip.Entries) { if (($entry.FullName -replace '\\','/') -eq 'manifest.json') { $manifestEntry = $entry; break } }
    if (-not $manifestEntry) { throw '备份缺少 manifest.json，已拒绝恢复' }
    $reader = [System.IO.StreamReader]::new($manifestEntry.Open(), [System.Text.Encoding]::UTF8)
    try { $manifestText = $reader.ReadToEnd() } finally { $reader.Dispose() }
    try { $manifest = $manifestText | ConvertFrom-Json -AsHashtable -Depth 20 } catch { throw '备份 manifest.json 不是有效 JSON' }
    if ($manifest['app'] -ne 'wt-private' -or $manifest['kind'] -ne 'data-backup' -or [int]$manifest['schemaVersion'] -ne 1) { throw '备份 manifest 类型或版本不受支持' }
    $stagingFull = [System.IO.Path]::GetFullPath($StagingDir)
    foreach ($entry in $zip.Entries) {
      $norm = ($entry.FullName -replace '\\','/')
      if ([string]::IsNullOrWhiteSpace($norm)) { continue }
      if ($norm.StartsWith('/') -or $norm -match '^[A-Za-z]:' -or @($norm -split '/' | Where-Object { $_ -eq '..' }).Count -gt 0) { throw "备份包含非法路径: $norm" }
      if ($norm.EndsWith('/')) { [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::Combine($stagingFull, ($norm.TrimEnd('/') -replace '/', '\'))); continue }
      $relative = $norm -replace '/', '\'
      $target = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($stagingFull, $relative))
      if (-not (Test-WtPathWithin $target $stagingFull) -or (Test-WtSamePath $target $stagingFull)) { throw "备份条目逃逸目标目录: $norm" }
      if ($norm -eq 'manifest.json') { continue }
      $parent = Split-Path -Parent $target; [void][System.IO.Directory]::CreateDirectory($parent)
      [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $target, $false)
      $count += 1
    }
    return @{ manifest = $manifest; fileCount = $count }
  } finally { $zip.Dispose() }
}

function Invoke-WtRestore {
  param([hashtable]$Context, [string]$BackupPath = '', [bool]$Force = $false, [bool]$Json = $false)
  if (-not $Force) { Throw-WtCliError 'restore 是破坏性操作，必须显式提供 -Force' 2 }
  if ([string]::IsNullOrWhiteSpace($BackupPath)) { Throw-WtCliError 'restore 必须提供 -BackupPath <备份zip>' 2 }
  $sourceZip = Get-WtFullPath -Value $BackupPath -BaseDir (Get-Location).ProviderPath
  if (-not (Test-Path -LiteralPath $sourceZip -PathType Leaf)) { Throw-WtCliError "备份文件不存在: $sourceZip" 2 }
  $staging = $null; $oldDir = $null
  try {
    $active = Test-WtMaintenanceActive -Context $Context
    if ($active.active) {
      $msg = "恢复前检查失败: $($active.message)"
      if (-not $Json) { Write-Host $msg -ForegroundColor Yellow }
      return [ordered]@{ command = 'restore'; ok = $false; exitCode = 1; message = $msg }
    }
    $dataDir = $Context.Paths['dataDir']; $parent = Split-Path -Parent $dataDir; $leaf = Split-Path -Leaf $dataDir
    [void][System.IO.Directory]::CreateDirectory($parent); [void][System.IO.Directory]::CreateDirectory($Context.Paths['backupsDir'])
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'; $guid = [Guid]::NewGuid().ToString('N').Substring(0,8)
    $staging = Join-Path $parent "$leaf.restore-$stamp-$guid"
    [void][System.IO.Directory]::CreateDirectory($staging)
    $extracted = Expand-WtBackupToStaging -Context $Context -SourceZip $sourceZip -StagingDir $staging
    $safetyPath = $null; $safetyInfo = $null
    if (Test-Path -LiteralPath $dataDir -PathType Container) {
      $current = @(Get-ChildItem -LiteralPath $dataDir -Force -ErrorAction SilentlyContinue)
      $excludeLower = @($Context.BackupExclude | ForEach-Object { ([string]$_).ToLowerInvariant() })
      $backupable = @($current | Where-Object { $excludeLower -notcontains $_.Name.ToLowerInvariant() })
      if ($backupable.Count -gt 0) {
        $safetyPath = Join-Path $Context.Paths['backupsDir'] "pre-restore-$stamp.zip"
        if (Test-Path -LiteralPath $safetyPath) { $safetyPath = Join-Path $Context.Paths['backupsDir'] "pre-restore-$stamp-$guid.zip" }
        $safetyInfo = New-WtDataBackupInternal -Context $Context -DestinationZip $safetyPath
      }
    }
    if (Test-Path -LiteralPath $dataDir) { $oldDir = "$dataDir.pre-restore-$stamp-$guid"; Move-Item -LiteralPath $dataDir -Destination $oldDir -ErrorAction Stop }
    try { Move-Item -LiteralPath $staging -Destination $dataDir -ErrorAction Stop }
    catch { if ($oldDir -and (Test-Path -LiteralPath $oldDir)) { Move-Item -LiteralPath $oldDir -Destination $dataDir -ErrorAction SilentlyContinue; $oldDir = $null }; throw }
    $staging = $null
    if ($oldDir -and (Test-Path -LiteralPath $oldDir)) { Remove-Item -LiteralPath $oldDir -Recurse -Force -ErrorAction SilentlyContinue }
    $result = [ordered]@{ command = 'restore'; ok = $true; exitCode = 0; backupPath = $sourceZip; dataDir = $dataDir; restoredFileCount = $extracted.fileCount; safetyBackupPath = $safetyPath; restoredAt = (Get-Date).ToString('o'); message = '数据恢复完成，原数据已替换并保留安全备份' }
    if (-not $Json) { Write-Host "数据恢复完成: $sourceZip -> $dataDir（$($extracted.fileCount) 个文件）" -ForegroundColor Green; if ($safetyPath) { Write-Host "恢复前安全备份: $safetyPath" } }
    return $result
  } catch {
    if ($staging -and (Test-Path -LiteralPath $staging)) { Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue }
    $code = if ($_.Exception.Data.Contains('WtExitCode')) { [int]$_.Exception.Data['WtExitCode'] } else { 1 }
    $msg = "恢复失败: $($_.Exception.Message)"
    if ($code -eq 2) { throw }
    if (-not $Json) { Write-Host $msg -ForegroundColor Red }
    return [ordered]@{ command = 'restore'; ok = $false; exitCode = 1; message = $msg }
  }
}

function Invoke-WtReset {
  param([hashtable]$Context, [bool]$Force = $false, [bool]$Json = $false)
  if (-not $Force) { Throw-WtCliError 'reset 会清空数据目录，必须显式提供 -Force' 2 }
  $dataDir = $Context.Paths['dataDir']
  try {
    $active = Test-WtMaintenanceActive -Context $Context
    if ($active.active) {
      $msg = "重置前检查失败: $($active.message)"
      if (-not $Json) { Write-Host $msg -ForegroundColor Yellow }
      return [ordered]@{ command = 'reset'; ok = $false; exitCode = 1; message = $msg }
    }
    [void][System.IO.Directory]::CreateDirectory($Context.Paths['backupsDir'])
    $safetyPath = $null
    if (Test-Path -LiteralPath $dataDir -PathType Container) {
      $current = @(Get-ChildItem -LiteralPath $dataDir -Force -ErrorAction SilentlyContinue)
      if ($current.Count -gt 0) {
        $excludeLower = @($Context.BackupExclude | ForEach-Object { ([string]$_).ToLowerInvariant() })
        $backupable = @($current | Where-Object { $excludeLower -notcontains $_.Name.ToLowerInvariant() })
        if ($backupable.Count -gt 0) {
          $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'; $guid = [Guid]::NewGuid().ToString('N').Substring(0,8)
          $safetyPath = Join-Path $Context.Paths['backupsDir'] "pre-reset-$stamp.zip"
          if (Test-Path -LiteralPath $safetyPath) { $safetyPath = Join-Path $Context.Paths['backupsDir'] "pre-reset-$stamp-$guid.zip" }
          $null = New-WtDataBackupInternal -Context $Context -DestinationZip $safetyPath
        }
        Remove-Item -LiteralPath $dataDir -Recurse -Force -ErrorAction Stop
      }
    }
    [void][System.IO.Directory]::CreateDirectory($dataDir)
    $result = [ordered]@{ command = 'reset'; ok = $true; exitCode = 0; dataDir = $dataDir; preResetBackupPath = $safetyPath; resetAt = (Get-Date).ToString('o'); message = '数据目录已重置为空，后续 start 时重新初始化本地数据' }
    if (-not $Json) { Write-Host "数据目录已重置为空: $dataDir" -ForegroundColor Green; if ($safetyPath) { Write-Host "重置前自动备份: $safetyPath" } }
    return $result
  } catch {
    $code = if ($_.Exception.Data.Contains('WtExitCode')) { [int]$_.Exception.Data['WtExitCode'] } else { 1 }
    $msg = "重置失败: $($_.Exception.Message)"
    if ($code -eq 2) { throw }
    if (-not $Json) { Write-Host $msg -ForegroundColor Red }
    return [ordered]@{ command = 'reset'; ok = $false; exitCode = 1; message = $msg }
  }
}

