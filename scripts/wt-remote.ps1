<#
.SYNOPSIS
  Manage the Windows SSH local port-forwarding tunnel and remote systemd service for WTOffline on <REMOTE_HOST>.

.EXAMPLE
  pwsh -NoProfile -File .\scripts\wt-remote.ps1 connect
  pwsh -NoProfile -File .\scripts\wt-remote.ps1 status
  pwsh -NoProfile -File .\scripts\wt-remote.ps1 disconnect
  pwsh -NoProfile -File .\scripts\wt-remote.ps1 remote-logs
#>
[CmdletBinding()]
param(
  [Parameter(Position = 0)]
  [ValidateSet('connect', 'disconnect', 'status', 'remote-status', 'remote-restart', 'remote-logs')]
  [string]$Command = 'status',

  [string]$RemoteHost = '<LAN_HOST>',
  [string]$RemoteUser = '<REMOTE_USER>',
  [int]$SshPort = 22,
  [int]$Port = 27015,
  [string]$IdentityFile = (Join-Path $env:USERPROFILE '.ssh\wt_remote_ed25519'),
  [string]$ServiceName = 'wt-offline.service',
  [int]$ConnectTimeoutSeconds = 10,
  [int]$LogLines = 50,
  [switch]$Json
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$StateDir = Join-Path $RepoRoot 'runtime\state'
$StateFile = Join-Path $StateDir 'remote-tunnel.json'
$HealthUrl = "http://127.0.0.1:$Port/_wto/health"

function Write-Result {
  param([System.Collections.IDictionary]$Obj)
  if ($Json) {
    $Obj | ConvertTo-Json -Depth 10 -Compress | Write-Output
  } else {
    Write-Output $Obj['message']
  }
}

function ConvertTo-QuotedArg {
  param([string]$Value)
  if ($null -eq $Value -or $Value.Length -eq 0) { return '""' }
  if ($Value -notmatch '[\s"]') { return $Value }
  $escaped = $Value -replace '(\\*)"', '$1$1\"'
  $escaped = $escaped -replace '(\\+)$', '$1$1'
  return "`"$escaped`""
}

function Read-TunnelState {
  if (-not (Test-Path -LiteralPath $StateFile -PathType Leaf)) {
    return @{ exists = $false; valid = $false; data = $null; error = $null }
  }
  try {
    $raw = Get-Content -LiteralPath $StateFile -Raw -Encoding UTF8
    $data = $raw | ConvertFrom-Json -AsHashtable -Depth 10
    $valid = ($data -is [System.Collections.IDictionary]) -and $data.ContainsKey('pid') -and $data.ContainsKey('processStartTimeUtcTicks') -and $data.ContainsKey('port')
    return @{ exists = $true; valid = $valid; data = $data; error = $(if ($valid) { $null } else { 'missing required fields' }) }
  } catch {
    return @{ exists = $true; valid = $false; data = $null; error = $_.Exception.Message }
  }
}

function Write-TunnelState {
  param([System.Collections.IDictionary]$Data)
  [void][System.IO.Directory]::CreateDirectory($StateDir)
  $tmp = "$StateFile.tmp"
  $Data | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $tmp -Encoding UTF8
  Move-Item -LiteralPath $tmp -Destination $StateFile -Force
}

function Test-TunnelProcess {
  param([hashtable]$State)
  if ($null -eq $State) { return @{ alive = $false; match = $false; process = $null; reason = 'no-state' } }
  $pidVal = [int]$State['pid']
  $proc = Get-Process -Id $pidVal -ErrorAction SilentlyContinue
  if ($null -eq $proc) { return @{ alive = $false; match = $false; process = $null; reason = 'exited' } }
  if ($proc.ProcessName -notmatch '^ssh(\.exe)?$') {
    return @{ alive = $true; match = $false; process = $proc; reason = "unexpected-process:$($proc.ProcessName)" }
  }
  try {
    $ticks = $proc.StartTime.ToUniversalTime().Ticks.ToString()
    if ($ticks -ne [string]$State['processStartTimeUtcTicks']) {
      return @{ alive = $true; match = $false; process = $proc; reason = 'start-time-mismatch' }
    }
  } catch {
    return @{ alive = $true; match = $false; process = $proc; reason = "start-time-unavailable:$($_.Exception.Message)" }
  }
  return @{ alive = $true; match = $true; process = $proc; reason = 'ok' }
}

function Get-LocalPortListeners {
  param([int]$ListenPort)
  $items = @()
  try {
    $conns = Get-NetTCPConnection -LocalPort $ListenPort -State Listen -ErrorAction SilentlyContinue
    foreach ($c in $conns) {
      $p = Get-Process -Id $c.OwningProcess -ErrorAction SilentlyContinue
      $items += [ordered]@{
        address = [string]$c.LocalAddress
        port = [int]$c.LocalPort
        pid = [int]$c.OwningProcess
        processName = $(if ($p) { $p.ProcessName } else { 'unknown' })
      }
    }
  } catch {
    # Fallback to netstat if CIM/NetTCPIP is unavailable
    $lines = netstat -ano -p TCP 2>$null | Select-String -Pattern ":$ListenPort\s+.*LISTENING\s+(\d+)$"
    foreach ($m in $lines) {
      $txt = $m.Line.Trim() -split '\s+'
      $addrPort = $txt[1]
      $lastColon = $addrPort.LastIndexOf(':')
      $addr = if ($lastColon -gt 0) { $addrPort.Substring(0, $lastColon) } else { $addrPort }
      $ownerPid = [int]$txt[-1]
      $p = Get-Process -Id $ownerPid -ErrorAction SilentlyContinue
      $items += [ordered]@{
        address = $addr
        port = $ListenPort
        pid = $ownerPid
        processName = $(if ($p) { $p.ProcessName } else { 'unknown' })
      }
    }
  }
  return ,$items
}

function Test-LocalHealth {
  param([int]$TimeoutMs = 1500)
  try {
    $resp = Invoke-WebRequest -Uri $HealthUrl -Method Get -TimeoutSec ([Math]::Max(1, [Math]::Ceiling($TimeoutMs / 1000.0))) -UseBasicParsing -ErrorAction Stop
    $body = $resp.Content | ConvertFrom-Json -AsHashtable -Depth 5
    $ok = ($resp.StatusCode -eq 200) -and ($body['app'] -eq 'wto-server') -and ($null -ne $body['pid'])
    return [ordered]@{
      healthy = $ok
      statusCode = [int]$resp.StatusCode
      app = $(if ($body) { [string]$body['app'] } else { $null })
      pid = $(if ($body -and $null -ne $body['pid']) { [int]$body['pid'] } else { $null })
      error = $null
    }
  } catch {
    return [ordered]@{
      healthy = $false
      statusCode = $null
      app = $null
      pid = $null
      error = $_.Exception.Message
    }
  }
}

function Get-SshBaseArgs {
  if (-not (Test-Path -LiteralPath $IdentityFile -PathType Leaf)) {
    throw "SSH identity file not found: $IdentityFile"
  }
  return @(
    '-i', $IdentityFile,
    '-p', [string]$SshPort,
    '-o', 'BatchMode=yes',
    '-o', 'ConnectTimeout=5',
    '-o', 'StrictHostKeyChecking=accept-new'
  )
}

function Invoke-RemoteShell {
  param([string]$RemoteCommand)
  $sshArgs = (Get-SshBaseArgs) + @("$RemoteUser@$RemoteHost", $RemoteCommand)
  $out = & ssh.exe @sshArgs 2>&1
  $exitCode = $LASTEXITCODE
  return @{ exitCode = $exitCode; output = (($out | Out-String).TrimEnd()) }
}

function Get-RemoteServiceState {
  try {
    $r = Invoke-RemoteShell "systemctl --user is-active $ServiceName 2>/dev/null || true"
    if ($r.exitCode -ne 0) { return 'unreachable' }
    $val = ($r.output -split "`r?`n" | Select-Object -Last 1).Trim()
    if ([string]::IsNullOrEmpty($val)) { return 'unknown' }
    return $val
  } catch {
    return 'unreachable'
  }
}

if ($Port -lt 1 -or $Port -gt 65535) {
  Write-Result ([ordered]@{ command = $Command; ok = $false; exitCode = 2; message = "Invalid port: $Port" })
  exit 2
}
if ($SshPort -lt 1 -or $SshPort -gt 65535) {
  Write-Result ([ordered]@{ command = $Command; ok = $false; exitCode = 2; message = "Invalid SSH port: $SshPort" })
  exit 2
}

switch ($Command) {
  'connect' {
    $stateInfo = Read-TunnelState
    if ($stateInfo.exists -and $stateInfo.valid) {
      $check = Test-TunnelProcess -State $stateInfo.data
      if ($check.match -and [int]$stateInfo.data['port'] -eq $Port) {
        $health = Test-LocalHealth -TimeoutMs 2000
        if ($health['healthy']) {
          $res = [ordered]@{
            command = 'connect'
            ok = $true
            exitCode = 0
            alreadyConnected = $true
            pid = [int]$stateInfo.data['pid']
            port = $Port
            remoteHost = [string]$stateInfo.data['remoteHost']
            remotePid = $health['pid']
            healthUrl = $HealthUrl
            message = "Tunnel already connected (local PID $($stateInfo.data['pid']), 127.0.0.1:$Port -> ${RemoteHost}:$Port, remote PID $($health['pid']))"
          }
          Write-Result $res
          exit 0
        }
        Stop-Process -Id ([int]$stateInfo.data['pid']) -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 300
      }
      Remove-Item -LiteralPath $StateFile -Force -ErrorAction SilentlyContinue
    } elseif ($stateInfo.exists) {
      Remove-Item -LiteralPath $StateFile -Force -ErrorAction SilentlyContinue
    }

    $listeners = Get-LocalPortListeners -ListenPort $Port
    if ($listeners.Count -gt 0) {
      $desc = ($listeners | ForEach-Object { "$($_['address']):$($_['port'])/$($_['processName'])[$($_['pid'])]" }) -join ', '
      $msg = "Port $Port is already in use ($desc). Stop the local server first (e.g. pwsh -NoProfile -File .\scripts\wt.ps1 stop) before connecting the remote tunnel."
      Write-Result ([ordered]@{ command = 'connect'; ok = $false; exitCode = 3; port = $Port; listeners = $listeners; message = $msg })
      exit 3
    }

    if (-not (Test-Path -LiteralPath $IdentityFile -PathType Leaf)) {
      $msg = "SSH identity file not found: $IdentityFile"
      Write-Result ([ordered]@{ command = 'connect'; ok = $false; exitCode = 2; message = $msg })
      exit 2
    }

    $sshArgs = @(
      '-n', '-N', '-T',
      '-i', $IdentityFile,
      '-o', 'BatchMode=yes',
      '-o', 'ExitOnForwardFailure=yes',
      '-o', 'ServerAliveInterval=15',
      '-o', 'ServerAliveCountMax=3',
      '-o', 'ConnectTimeout=5',
      '-o', 'StrictHostKeyChecking=accept-new',
      '-L', "127.0.0.1:${Port}:127.0.0.1:${Port}",
      '-p', [string]$SshPort,
      "$RemoteUser@$RemoteHost"
    )
    $sshExe = (Get-Command 'ssh.exe' -ErrorAction Stop).Source
    $argString = ($sshArgs | ForEach-Object { ConvertTo-QuotedArg $_ }) -join ' '
    $cmdLine = "$(ConvertTo-QuotedArg $sshExe) $argString"
    $startup = New-CimInstance -ClassName Win32_ProcessStartup -Property @{ ShowWindow = [uint16]0 } -ClientOnly
    $created = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{
      CommandLine = $cmdLine
      ProcessStartupInformation = $startup
    }
    if ($created.ReturnValue -ne 0 -or -not $created.ProcessId) {
      throw "Win32_Process.Create failed with code $($created.ReturnValue)"
    }
    $procId = [int]$created.ProcessId
    $proc = Get-Process -Id $procId -ErrorAction Stop

    $deadline = [DateTime]::UtcNow.AddSeconds($ConnectTimeoutSeconds)
    $health = $null
    while ([DateTime]::UtcNow -lt $deadline) {
      $alive = Get-Process -Id $procId -ErrorAction SilentlyContinue
      if ($null -eq $alive) { break }
      $health = Test-LocalHealth -TimeoutMs 1500
      if ($health['healthy']) { break }
      Start-Sleep -Milliseconds 250
    }

    $stillAlive = Get-Process -Id $procId -ErrorAction SilentlyContinue
    if ($null -eq $stillAlive -or $null -eq $health -or -not $health['healthy']) {
      if ($null -ne $stillAlive) {
        Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue
      }
      $errDetail = if ($null -eq $stillAlive) { 'ssh exited early' } elseif ($health -and $health['error']) { $health['error'] } else { 'health check timed out' }
      $msg = "Failed to establish tunnel to $RemoteUser@${RemoteHost}:$Port ($errDetail)"
      Write-Result ([ordered]@{ command = 'connect'; ok = $false; exitCode = 1; port = $Port; remoteHost = $RemoteHost; health = $health; message = $msg })
      exit 1
    }

    $stateObj = [ordered]@{
      schemaVersion = 1
      pid = $procId
      processStartTimeUtcTicks = $stillAlive.StartTime.ToUniversalTime().Ticks.ToString()
      startedAt = (Get-Date).ToString('o')
      remoteHost = $RemoteHost
      remoteUser = $RemoteUser
      sshPort = $SshPort
      port = $Port
      identityFile = $IdentityFile
      remotePid = $health['pid']
      serviceName = $ServiceName
    }
    Write-TunnelState -Data $stateObj

    $res = [ordered]@{
      command = 'connect'
      ok = $true
      exitCode = 0
      alreadyConnected = $false
      pid = $procId
      port = $Port
      remoteHost = $RemoteHost
      remoteUser = $RemoteUser
      remotePid = $health['pid']
      healthUrl = $HealthUrl
      stateFile = $StateFile
      message = "Connected tunnel (local PID $procId, 127.0.0.1:$Port -> $RemoteUser@${RemoteHost}:$Port, remote PID $($health['pid']))"
    }
    Write-Result $res
    exit 0
  }

  'disconnect' {
    $stateInfo = Read-TunnelState
    if (-not $stateInfo.exists) {
      Write-Result ([ordered]@{ command = 'disconnect'; ok = $true; exitCode = 0; alreadyDisconnected = $true; port = $Port; message = 'No managed remote tunnel state found (already disconnected).' })
      exit 0
    }
    if (-not $stateInfo.valid) {
      Remove-Item -LiteralPath $StateFile -Force -ErrorAction SilentlyContinue
      Write-Result ([ordered]@{ command = 'disconnect'; ok = $true; exitCode = 0; alreadyDisconnected = $true; port = $Port; message = "Removed invalid tunnel state file ($($stateInfo.error))." })
      exit 0
    }
    $check = Test-TunnelProcess -State $stateInfo.data
    $stoppedPid = $null
    if ($check.match) {
      $stoppedPid = [int]$stateInfo.data['pid']
      Stop-Process -Id $stoppedPid -Force -ErrorAction SilentlyContinue
      $waitUntil = [DateTime]::UtcNow.AddSeconds(5)
      while ((Get-Process -Id $stoppedPid -ErrorAction SilentlyContinue) -and [DateTime]::UtcNow -lt $waitUntil) {
        Start-Sleep -Milliseconds 100
      }
    } elseif ($check.alive) {
      $msg = "Refusing to kill PID $($stateInfo.data['pid']) because identity check failed ($($check.reason))."
      Write-Result ([ordered]@{ command = 'disconnect'; ok = $false; exitCode = 1; pid = [int]$stateInfo.data['pid']; message = $msg })
      exit 1
    }
    Remove-Item -LiteralPath $StateFile -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 200
    $listeners = Get-LocalPortListeners -ListenPort ([int]$stateInfo.data['port'])
    if ($listeners.Count -gt 0) {
      $desc = ($listeners | ForEach-Object { "$($_['address']):$($_['port'])/$($_['processName'])[$($_['pid'])]" }) -join ', '
      $msg = "Tunnel stopped, but port $($stateInfo.data['port']) is still listening: $desc"
      Write-Result ([ordered]@{ command = 'disconnect'; ok = $false; exitCode = 1; stoppedPid = $stoppedPid; listeners = $listeners; message = $msg })
      exit 1
    }
    $msg = if ($null -ne $stoppedPid) { "Disconnected managed tunnel (PID $stoppedPid); port $($stateInfo.data['port']) is released." } else { "Cleaned stale tunnel state (PID $($stateInfo.data['pid']) already exited)." }
    Write-Result ([ordered]@{ command = 'disconnect'; ok = $true; exitCode = 0; stoppedPid = $stoppedPid; port = [int]$stateInfo.data['port']; message = $msg })
    exit 0
  }

  'status' {
    $stateInfo = Read-TunnelState
    $procCheck = if ($stateInfo.exists -and $stateInfo.valid) { Test-TunnelProcess -State $stateInfo.data } else { @{ alive = $false; match = $false; reason = 'no-state' } }
    $listeners = Get-LocalPortListeners -ListenPort $Port
    $health = Test-LocalHealth -TimeoutMs 1500
    $remoteState = Get-RemoteServiceState
    $connected = $procCheck.match -and $health['healthy']
    $stateLabel = if ($connected) { 'connected' } elseif ($listeners.Count -gt 0) { 'port-occupied-or-unhealthy' } elseif ($procCheck.match) { 'tunnel-up-unhealthy' } else { 'disconnected' }
    $ok = $connected
    $exitCode = if ($connected) { 0 } elseif ($stateLabel -eq 'disconnected') { 3 } else { 1 }
    $msg = "Tunnel: $stateLabel | Local PID: $(if ($procCheck.match) { $stateInfo.data['pid'] } else { '-' }) | Health: $(if ($health['healthy']) { "ok (remote PID $($health['pid']))" } else { 'unavailable' }) | Remote service ($ServiceName): $remoteState"
    $res = [ordered]@{
      command = 'status'
      ok = $ok
      exitCode = $exitCode
      state = $stateLabel
      port = $Port
      localPid = $(if ($procCheck.match) { [int]$stateInfo.data['pid'] } else { $null })
      remoteHost = $RemoteHost
      remoteServiceState = $remoteState
      listeners = $listeners
      health = $health
      healthUrl = $HealthUrl
      stateFile = $StateFile
      message = $msg
    }
    Write-Result $res
    exit $exitCode
  }

  'remote-status' {
    $r = Invoke-RemoteShell "systemctl --user status $ServiceName --no-pager"
    if ($Json) {
      Write-Result ([ordered]@{ command = 'remote-status'; ok = ($r.exitCode -eq 0); exitCode = $r.exitCode; remoteHost = $RemoteHost; service = $ServiceName; output = $r.output; message = $r.output })
    } else {
      Write-Output $r.output
    }
    exit $r.exitCode
  }

  'remote-restart' {
    $r = Invoke-RemoteShell "systemctl --user restart $ServiceName && systemctl --user is-active $ServiceName"
    if ($Json) {
      Write-Result ([ordered]@{ command = 'remote-restart'; ok = ($r.exitCode -eq 0); exitCode = $r.exitCode; remoteHost = $RemoteHost; service = $ServiceName; output = $r.output; message = "Restart $ServiceName -> $($r.output)" })
    } else {
      Write-Output $r.output
    }
    exit $r.exitCode
  }

  'remote-logs' {
    $r = Invoke-RemoteShell "journalctl --user -u $ServiceName -n $LogLines --no-pager"
    if ($Json) {
      Write-Result ([ordered]@{ command = 'remote-logs'; ok = ($r.exitCode -eq 0); exitCode = $r.exitCode; remoteHost = $RemoteHost; service = $ServiceName; output = $r.output; message = $r.output })
    } else {
      Write-Output $r.output
    }
    exit $r.exitCode
  }
}
