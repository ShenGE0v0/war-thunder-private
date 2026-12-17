#requires -Version 7.0
<#
.SYNOPSIS
  战争雷霆本机离线控制面（WTOffline）入口脚本。
.DESCRIPTION
  只读原版 E:\WarThunder，通过官方脚本与独立补丁集构建私有机副本；服务只监听 127.0.0.1。
  命令: doctor|check, build, start, stop, status, backup, restore, reset。
  退出码: 0 成功/健康；1 检查或操作失败；2 用法/配置错误；3 预检/前置阻塞或服务未运行。
#>
[CmdletBinding()]
param(
  [Parameter(Position = 0)][string]$Command = '',
  [string]$ConfigPath = '',
  [Nullable[int]]$Port = $null,
  [switch]$Json,
  [string]$BackupPath = '',
  [switch]$Force,
  [Parameter(ValueFromRemainingArguments = $true)][string[]]$RemainingArguments
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'WtPrivate.psm1') -Force -DisableNameChecking

function Show-WtUsage {
  @(
    '战争雷霆本机离线控制面（WTOffline）',
    '',
    '用法: pwsh -NoProfile -File .\scripts\wt.ps1 <command> [options]',
    '',
    '命令:',
    '  doctor | check  只读自检：运行时、上游、原版版本/哈希、补丁全量预检、端口、磁盘',
    '  build           预检通过后准备独立游戏副本并调用官方 build-game-copy.ts',
    '  start           启动受管本地服务并轮询健康检查（仅 127.0.0.1）',
    '  stop            验证进程身份后停止受管服务并清理状态',
    '  status          查看状态；0=运行健康，3=已停止，1=异常/未受管',
    '  backup          服务停止时备份数据目录为带 manifest 的 zip',
    '  restore         从 zip 恢复数据；必须提供 -BackupPath 与 -Force',
    '  reset           清空数据目录并自动做重置前备份；必须提供 -Force',
    '',
    '全局选项:',
    '  -ConfigPath <json>  配置文件，默认 config\wt-private.json',
    '  -Port <1..65535>    覆盖配置端口（默认 27015）',
    '  -Json               仅输出单个 JSON 结果对象',
    '  -BackupPath <zip>   backup 目标或 restore 来源',
    '  -Force              restore / reset 必需的确认开关'
  ) | ForEach-Object { Write-Host $_ }
}

$exitCode = 1
try {
  if ([string]::IsNullOrWhiteSpace($Command)) { Show-WtUsage; exit 2 }
  if ($null -ne $RemainingArguments -and $RemainingArguments.Count -gt 0) { Throw-WtCliError "无法识别额外参数: $($RemainingArguments -join ' ')" 2 }
  $cmd = $Command.Trim().ToLowerInvariant()
  $validCommands = @('doctor','check','build','start','stop','status','backup','restore','reset')
  if ($cmd -notin $validCommands) { Throw-WtCliError "未知命令: $Command（可用: $($validCommands -join ', ')）" 2 }
  $ctx = Get-WtContext -ConfigPath $ConfigPath -PortOverride $Port
  $jsonMode = [bool]$Json
  switch ($cmd) {
    'doctor'  { $result = Invoke-WtDoctor  -Context $ctx -Json $jsonMode }
    'check'   { $result = Invoke-WtDoctor  -Context $ctx -Json $jsonMode }
    'build'   { $result = Invoke-WtBuild   -Context $ctx -Json $jsonMode }
    'start'   { $result = Invoke-WtStart   -Context $ctx -Json $jsonMode }
    'stop'    { $result = Invoke-WtStop    -Context $ctx -Json $jsonMode }
    'status'  { $result = Invoke-WtStatus  -Context $ctx -Json $jsonMode }
    'backup'  { $result = Invoke-WtBackup  -Context $ctx -BackupPath $BackupPath -Json $jsonMode }
    'restore' { $result = Invoke-WtRestore -Context $ctx -BackupPath $BackupPath -Force ([bool]$Force) -Json $jsonMode }
    'reset'   { $result = Invoke-WtReset   -Context $ctx -Force ([bool]$Force) -Json $jsonMode }
  }
  if ($null -eq $result -or $result -isnot [System.Collections.IDictionary] -or -not $result.Contains('exitCode')) { Throw-WtCliError '内部控制错误：命令未返回带 exitCode 的结果对象' 1 }
  $exitCode = [int]$result['exitCode']
  if ($jsonMode) { $result | ConvertTo-Json -Depth 30 }
  exit $exitCode
} catch {
  $ex = $_.Exception
  $code = if ($ex.Data -and $ex.Data.Contains('WtExitCode')) { [int]$ex.Data['WtExitCode'] } else { 1 }
  if ([bool]$Json) {
    $err = [ordered]@{ command = $Command; ok = $false; exitCode = $code; message = $ex.Message; error = $ex.Message } | ConvertTo-Json -Depth 10
    Write-Output $err
  } else {
    [Console]::Error.WriteLine("错误: $($ex.Message)")
  }
  exit $code
}
