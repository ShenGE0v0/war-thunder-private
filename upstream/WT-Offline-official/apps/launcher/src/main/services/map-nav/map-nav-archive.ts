import { execFile } from 'node:child_process';
import { readFile, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { promisify } from 'node:util';
import { PatchPackError } from '@wto/patcher';
import { MapNavManifestSchema, type MapNavManifest } from '@shared/schemas/map-nav-pack.ts';
import { installerDigest } from '../app-update/installer-integrity.ts';
import { RELEASE_MANIFEST_MAX_BYTES } from '../patch-pack/release-assets.ts';

const execute = promisify(execFile);

/** Compare the exact maps written by the installer with the signed release manifest. */
export async function verifyMapNavFolder(folder: string, manifest: MapNavManifest): Promise<void> {
  const stored = MapNavManifestSchema.parse(JSON.parse(await readFile(join(folder, 'manifest.json'), 'utf8')));
  if (JSON.stringify(stored) !== JSON.stringify(MapNavManifestSchema.parse(manifest))) {
    throw new PatchPackError('contents', 'The map pack manifest does not match the signed release.');
  }
  for (const entry of manifest.maps) {
    const digest = await installerDigest(join(folder, 'maps', entry.level + '.wtonav'), entry.size);
    if (digest.size !== entry.size || digest.sha256 !== entry.sha256) {
      throw new PatchPackError('contents', 'The map file does not match the signed release: ' + entry.level);
    }
  }
  for (const entry of manifest.vantage ?? []) {
    const digest = await installerDigest(join(folder, 'maps', 'vantage', entry.file), entry.size);
    if (digest.size !== entry.size || digest.sha256 !== entry.sha256) {
      throw new PatchPackError('contents', 'The vantage file does not match the signed release: ' + entry.file);
    }
  }
}

/** The ZIP is already verified. Extract only the exact file names and sizes the manifest promises. */
export async function extractMapNavArchive(zip: string, staging: string, manifest: MapNavManifest): Promise<string> {
  const parsed = MapNavManifestSchema.parse(manifest);
  const folder = join(staging, 'map-nav');
  const index = join(staging, 'expected-maps.json');
  const script = join(staging, 'extract-maps.ps1');
  const expected = [
    ...parsed.maps.map(({ level, size }) => ({ name: 'map-nav/maps/' + level + '.wtonav', size })),
    ...(parsed.vantage ?? []).map(({ file, size }) => ({ name: 'map-nav/maps/vantage/' + file, size })),
  ];
  await writeFile(index, JSON.stringify(expected));
  await writeFile(script, '\uFEFF' + EXTRACTION_SCRIPT.join('\r\n'), 'utf8');
  await execute('powershell.exe', [
    '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', script,
    zip, staging, index, String(RELEASE_MANIFEST_MAX_BYTES),
  ], { windowsHide: true, timeout: 180_000 });
  await verifyMapNavFolder(folder, parsed);
  return folder;
}

const EXTRACTION_SCRIPT = [
  'param([string]$ZipPath, [string]$Root, [string]$IndexPath, [long]$ManifestLimit)',
  "$ErrorActionPreference = 'Stop'",
  'Add-Type -AssemblyName System.IO.Compression.FileSystem',
  '$expected = [System.Collections.Generic.Dictionary[string,long]]::new([StringComparer]::Ordinal)',
  '$hasVantage = $false',
  'foreach ($item in (Get-Content -LiteralPath $IndexPath -Raw -Encoding UTF8 | ConvertFrom-Json)) {',
  '  $expected.Add($item.name, $item.size)',
  '  if ($item.name.StartsWith("map-nav/maps/vantage/", [StringComparison]::Ordinal)) { $hasVantage = $true }',
  '}',
  '$seenManifest = $false',
  '$zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)',
  'try {',
  '  [System.IO.Directory]::CreateDirectory((Join-Path $Root "map-nav/maps")) | Out-Null',
  '  if ($hasVantage) { [System.IO.Directory]::CreateDirectory((Join-Path $Root "map-nav/maps/vantage")) | Out-Null }',
  '  foreach ($entry in $zip.Entries) {',
  '    $name = $entry.FullName',
  '    if ($entry.Length -eq 0 -and ($name -ceq "map-nav/" -or $name -ceq "map-nav/maps/" -or ($hasVantage -and $name -ceq "map-nav/maps/vantage/"))) { continue }',
  '    if (!$seenManifest -and $name -ceq "map-nav/manifest.json" -and $entry.Length -le $ManifestLimit) {',
  '      $seenManifest = $true',
  '    } else {',
  '      if (!$expected.ContainsKey($name) -or $entry.Length -ne $expected[$name]) { throw "Unexpected map pack entry: $name" }',
  '      [void]$expected.Remove($name)',
  '    }',
  '    $dest = Join-Path $Root $name',
  '    [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($dest)) | Out-Null',
  '    [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $dest, $false)',
  '  }',
  '  if (!$seenManifest -or $expected.Count -gt 0) { throw "The map pack is incomplete." }',
  '} finally { $zip.Dispose() }',
];
