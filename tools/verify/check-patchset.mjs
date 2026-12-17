#!/usr/bin/env node
/**
 * Independent patch-set readiness check for task-4.
 * Uses the official upstream @wto/patcher API against the stock game files (read-only).
 */
import { existsSync, readFileSync, readdirSync, statSync, writeFileSync, mkdirSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const SCRIPT_DIR = dirname(fileURLToPath(import.meta.url));
const REPO_DEFAULT = resolve(SCRIPT_DIR, '..', '..');

function parseArgs(argv) {
  const out = {};
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (!arg.startsWith('--')) throw new Error('unexpected argument: ' + arg);
    const key = arg.slice(2);
    const next = argv[i + 1];
    if (next === undefined || next.startsWith('--')) out[key] = true;
    else { out[key] = next; i++; }
  }
  return out;
}

function countFiles(dir, fileName, recursive) {
  if (!existsSync(dir)) return 0;
  let count = 0;
  for (const entry of readdirSync(dir)) {
    const p = join(dir, entry);
    const st = statSync(p);
    if (st.isDirectory()) { if (recursive) count += countFiles(p, fileName, true); }
    else if (entry === fileName) count++;
  }
  return count;
}

function stripJsonc(text) {
  let out = '';
  let inString = false;
  let escaped = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    const next = text[i + 1];
    if (inString) {
      out += ch;
      if (escaped) escaped = false;
      else if (ch === '\\') escaped = true;
      else if (ch === '"') inString = false;
      continue;
    }
    if (ch === '"') { inString = true; out += ch; continue; }
    if (ch === '/' && next === '/') { while (i < text.length && text[i] !== '\n') i++; out += '\n'; continue; }
    if (ch === '/' && next === '*') { i += 2; while (i < text.length && !(text[i] === '*' && text[i + 1] === '/')) i++; i++; continue; }
    out += ch;
  }
  return out.replace(/,\s*([}\]])/g, '$1');
}

function canonical(value) {
  if (Array.isArray(value)) return value.map(canonical);
  if (value && typeof value === 'object') {
    return Object.fromEntries(Object.keys(value).sort().map((k) => [k, canonical(value[k])]));
  }
  return value;
}
function sameJson(a, b) { return JSON.stringify(canonical(a)) === JSON.stringify(canonical(b)); }

async function main() {
  const args = parseArgs(process.argv.slice(2));
  if (args.help) {
    console.log('usage: node tools/verify/check-patchset.mjs [--repo DIR] [--upstream DIR] [--game DIR] [--patches DIR] [--expect-version X] [--record FILE] [--require-record] [--json] [--json-out FILE]');
    return 0;
  }
  const repoRoot = resolve(args.repo ?? REPO_DEFAULT);
  const upstream = resolve(args.upstream ?? join(repoRoot, 'upstream', 'WT-Offline-official'));
  const game = resolve(args.game ?? 'E:/WarThunder');
  const patches = resolve(args.patches ?? join(repoRoot, 'compat', 'patches-263'));
  const expectVersion = typeof args['expect-version'] === 'string' ? args['expect-version'] : undefined;
  const recordPath = typeof args.record === 'string' ? resolve(args.record)
    : (expectVersion ? join(patches, 'versions', expectVersion + '.jsonc') : undefined);
  const requireRecord = Boolean(args['require-record']);
  const jsonOut = typeof args['json-out'] === 'string' ? resolve(args['json-out']) : undefined;
  const jsonOnly = Boolean(args.json);

  const patcherEntry = join(upstream, 'packages', 'patcher', 'src', 'index.ts');
  const patcher = await import(pathToFileURL(patcherEntry).href);
  const { checkGameBuild, GAME_FILES, patchFeatures } = patcher;

  const exeTotal = countFiles(join(patches, 'exe'), 'patch.jsonc', true);
  const guiTotal = countFiles(join(patches, 'gui'), 'patch.jsonc', true);
  const nativeDir = join(patches, 'native');
  const nativeTotal = existsSync(nativeDir) ? readdirSync(nativeDir).filter((n) => n.endsWith('.jsonc')).length : 0;

  const executablePath = join(game, GAME_FILES.executable);
  const guiPackPath = join(game, GAME_FILES.guiPack);
  const record = checkGameBuild({
    executable: readFileSync(executablePath),
    guiPack: readFileSync(guiPackPath),
    patches,
  });

  const exeReady = Object.keys(record.exePatches).length;
  const guiReady = Object.keys(record.guiPatches).length;
  const nativeReady = Object.keys(record.nativeModules).length;
  const unavailableIds = Object.keys(record.unavailable);
  const unavailable = Object.entries(record.unavailable).map(([id, reason]) => ({ id, reason }));
  const featureRows = patchFeatures(patches);
  const essentialUnavailable = featureRows
    .filter((row) => row.essential && row.patchIds.some((id) => Object.hasOwn(record.unavailable, id)))
    .map((row) => ({ tag: row.tag, patchIds: row.patchIds.filter((id) => Object.hasOwn(record.unavailable, id)) }));

  let recordInfo = { path: recordPath ?? null, present: false, matches: null, differences: [] };
  if (recordPath && existsSync(recordPath)) {
    const raw = JSON.parse(stripJsonc(readFileSync(recordPath, 'utf8')));
    const diffs = [];
    const pairs = [
      ['game_version', record.gameVersion, raw.game_version],
      ['executable_sha256', record.executableSha256, raw.executable_sha256],
      ['gui_pack_sha256', record.guiPackSha256, raw.gui_pack_sha256],
      ['exe_patches', record.exePatches, raw.exe_patches],
      ['gui_patches', record.guiPatches, raw.gui_patches],
      ['native_modules', record.nativeModules, raw.native_modules],
      ['native_values', record.nativeValues, raw.native_values],
      ['unavailable', record.unavailable, raw.unavailable],
    ];
    for (const [name, live, saved] of pairs) {
      if (!sameJson(live, saved)) diffs.push(name);
    }
    recordInfo = { path: recordPath, present: true, matches: diffs.length === 0, differences: diffs };
  }

  const versionMatches = !expectVersion || record.gameVersion === expectVersion;
  const complete = exeReady === exeTotal && guiReady === guiTotal && nativeReady === nativeTotal && unavailableIds.length === 0;
  const recordOk = !requireRecord || recordInfo.present === true && recordInfo.matches === true;
  const ok = versionMatches && complete && essentialUnavailable.length === 0 && recordOk;

  const summary = {
    generatedAt: new Date().toISOString(),
    ok,
    game: executablePath,
    gameVersion: record.gameVersion,
    expectedVersion: expectVersion ?? null,
    versionMatches,
    executableSha256: record.executableSha256,
    guiPackSha256: record.guiPackSha256,
    patches,
    upstream,
    counts: {
      exe: { ready: exeReady, total: exeTotal, missing: exeTotal - exeReady },
      gui: { ready: guiReady, total: guiTotal, missing: guiTotal - guiReady },
      native: { ready: nativeReady, total: nativeTotal, missing: nativeTotal - nativeReady },
    },
    unavailableCount: unavailableIds.length,
    unavailable,
    essentialUnavailable,
    record: recordInfo,
  };

  if (jsonOut) {
    mkdirSync(dirname(jsonOut), { recursive: true });
    writeFileSync(jsonOut, JSON.stringify(summary, null, 2) + '\n', 'utf8');
  }
  if (jsonOnly) {
    process.stdout.write(JSON.stringify(summary, null, 2) + '\n');
  } else {
    console.log('official patcher check against ' + executablePath);
    console.log('game version: ' + record.gameVersion + (expectVersion ? ' (expected ' + expectVersion + ')' : ''));
    console.log('patches: ' + patches);
    console.log('EXE: ' + exeReady + '/' + exeTotal + ' ready; GUI: ' + guiReady + '/' + guiTotal + ' ready; native: ' + nativeReady + '/' + nativeTotal + ' ready');
    console.log('unavailable: ' + unavailableIds.length + '; essential unavailable: ' + essentialUnavailable.length);
    for (const item of unavailable) console.log('  UNAVAILABLE ' + item.id + ': ' + item.reason);
    if (recordPath) console.log('record ' + recordPath + ': present=' + recordInfo.present + ' matches=' + recordInfo.matches + (recordInfo.differences.length ? ' diffs=' + recordInfo.differences.join(',') : ''));
    console.log(ok ? 'PATCHSET CHECK: PASS' : 'PATCHSET CHECK: FAIL');
  }
  return ok ? 0 : 1;
}

main().then((code) => { process.exitCode = code; }).catch((error) => { console.error(error?.stack ?? String(error)); process.exitCode = 2; });
