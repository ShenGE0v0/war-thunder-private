<#
  Build tools/navgen/bake/wto_navgen_bake.exe using MSVC x64 C++ (Visual Studio).
  Links vendored upstream Recast + Detour (zlib license) from native/third_party/recastnavigation.
#>
param([string]$Out = (Join-Path $PSScriptRoot '..\..\..\build\navgen'))
$ErrorActionPreference = 'Stop'

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vs) { throw 'Visual Studio with x64 C++ tools was not found' }
$vcvars = Join-Path $vs 'VC\Auxiliary\Build\vcvars64.bat'

$root = Resolve-Path (Join-Path $PSScriptRoot '..\..\..')
$rc = Join-Path $root 'native\third_party\recastnavigation\Recast'
$dt = Join-Path $root 'native\third_party\recastnavigation\Detour'
$navInc = Join-Path $root 'native\wto-nav'
New-Item -ItemType Directory -Force $Out | Out-Null
$obj = Join-Path $Out 'obj'
New-Item -ItemType Directory -Force $obj | Out-Null

$sources = @(
  (Join-Path $PSScriptRoot 'bake.cpp')
) + (Get-ChildItem "$rc\Source\*.cpp").FullName + (Get-ChildItem "$dt\Source\*.cpp").FullName
$quoted = $sources | ForEach-Object { '"' + $_ + '"' }

$exe = Join-Path $Out 'wto_navgen_bake.exe'
$cmd = "`"$vcvars`" >nul && cl /nologo /O2 /EHsc /std:c++17 /MT /W3 /D_CRT_SECURE_NO_WARNINGS " +
  "/I`"$rc\Include`" /I`"$dt\Include`" /I`"$navInc`" " +
  "/Fo`"$obj\\`" $($quoted -join ' ') /Fe`"$exe`""
cmd /c $cmd
if ($LASTEXITCODE -ne 0) { throw "cl failed with exit code $LASTEXITCODE" }
Write-Output $exe
