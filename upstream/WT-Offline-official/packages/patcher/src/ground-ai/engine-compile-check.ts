/**
 * Real War Thunder (`aces.exe`) daScript cold-compile verifier for WTOffline ground AI.
 *
 * The simulator's `daslang.exe` stubs can diverge from the real engine's bound types and module
 * exports. This module optionally syncs `game/wtoai/*.das` into a game copy, clears the daScript
 * AST cache so `aces.exe` performs a true cold compile, decodes the XOR-obfuscated `.clog`, and
 * reports whether `game/wtoai/wto_ai_runtime.das` compiled and loaded with zero errors.
 */
import { spawn, spawnSync } from 'node:child_process';
import {
  existsSync,
  readdirSync,
  readFileSync,
  renameSync,
  rmSync,
  statSync,
  writeFileSync,
} from 'node:fs';
import { join } from 'node:path';
import { putFile, readArchive, writeArchive } from '@wto/vromfs';
import {
  GAME_AI_ARCHIVE_FOLDER,
  GAME_AI_CONFIG_FILE,
  GAME_PACK_FILE,
  validateGroundAiGamePack,
} from './game-pack.ts';

export const CLOG_MAGIC = 'BUILD';
export const CLOG_KEY_LEN = 128;

const DEFAULT_ACES_ARGS = [
  '-forcestart',
  '-skip_pkg_validation',
  '-nobeac',
  '-crashpad-disable-upload',
  '--nosteam',
] as const;

export interface WtoAiClogAnalysis {
  readonly status: 'pass' | 'fail' | 'pending';
  readonly runtimeLoadedLine: string | null;
  readonly queueLoadedLine: string | null;
  readonly queueLoadedOk: boolean | null;
  readonly coldCompile: boolean;
  readonly wtoFailedFiles: readonly string[];
  readonly wtoErrorLines: readonly string[];
}

export interface RealEngineCompileOptions {
  readonly gameCopyDir: string;
  readonly scriptsFolder?: string | undefined;
  readonly sync?: boolean | undefined;
  readonly restoreAfter?: boolean | undefined;
  readonly clearAstCache?: boolean | undefined;
  readonly killExisting?: boolean | undefined;
  readonly keepRunning?: boolean | undefined;
  readonly timeoutMs?: number | undefined;
  readonly pollIntervalMs?: number | undefined;
}

export interface RealEngineCompileResult {
  readonly ok: boolean;
  readonly pid: number | null;
  readonly clogPath: string | null;
  readonly elapsedMs: number;
  readonly updatedModules: readonly string[];
  readonly restoredPack: boolean;
  readonly analysis: WtoAiClogAnalysis;
}

export function extractClogKey(clogBytes: Uint8Array, exeBytes: Uint8Array): Uint8Array {
  if (clogBytes.length < CLOG_MAGIC.length) {
    throw new Error(`clog is too short to derive XOR key (${clogBytes.length} bytes)`);
  }
  const prefix = new Uint8Array(CLOG_MAGIC.length);
  for (let i = 0; i < CLOG_MAGIC.length; i++) {
    prefix[i] = (clogBytes[i] ?? 0) ^ CLOG_MAGIC.charCodeAt(i);
  }
  const offset = Buffer.from(exeBytes.buffer, exeBytes.byteOffset, exeBytes.byteLength).indexOf(prefix);
  if (offset < 0) {
    const hex = Buffer.from(prefix).toString('hex');
    throw new Error(`failed to locate ${CLOG_KEY_LEN}-byte clog XOR key in aces.exe (prefix=${hex})`);
  }
  if (offset + CLOG_KEY_LEN > exeBytes.length) {
    throw new Error(`clog XOR key at offset ${offset} exceeds aces.exe length (${exeBytes.length})`);
  }
  return exeBytes.subarray(offset, offset + CLOG_KEY_LEN);
}

export function decodeClog(clogBytes: Uint8Array, key: Uint8Array): string {
  if (key.length === 0) throw new Error('clog XOR key must not be empty');
  const out = new Uint8Array(clogBytes.length);
  const keyLen = key.length;
  for (let i = 0; i < clogBytes.length; i++) {
    out[i] = (clogBytes[i] ?? 0) ^ (key[i % keyLen] ?? 0);
  }
  return new TextDecoder('utf-8', { fatal: false }).decode(out);
}

export function analyzeClogForWtoAi(decodedText: string): WtoAiClogAnalysis {
  const lines = decodedText.split(/\r?\n/);
  const runtimeRe = /daScript:\s*file\s+game\/wtoai\/wto_ai_runtime\.das\s+loaded\s+in\s+\d+\s+ms/i;
  const queueRe = /dascript:\s*queue:\s*job loaded ok\?\s*([01])\b/i;
  const coldRe = /das:\s*serialize:\s*(?:Versions differ: init from text files|Serializing \d+ files)/i;
  const failedRe = /failed to compile\s+<[^>]*wto(?:ai|_ai)[^>]*>/i;
  const errHeaderRe = /error\[\d+\]:/i;
  const wtoRefRe = /wtoai\/|wto_ai_/i;

  let runtimeLoadedLine: string | null = null;
  let queueLoadedLine: string | null = null;
  let queueLoadedOk: boolean | null = null;
  let coldCompile = false;
  const wtoFailedFiles: string[] = [];
  const failedSeen = new Set<string>();
  const wtoErrorLines: string[] = [];
  const errSeen = new Set<string>();

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i] ?? '';
    if (runtimeLoadedLine === null && runtimeRe.test(line)) {
      runtimeLoadedLine = line.trim();
    }
    const qm = queueRe.exec(line);
    if (qm) {
      queueLoadedLine = line.trim();
      queueLoadedOk = qm[1] === '1';
    }
    if (!coldCompile && coldRe.test(line)) {
      coldCompile = true;
    }
    if (failedRe.test(line)) {
      const trimmed = line.trim();
      if (!failedSeen.has(trimmed)) {
        failedSeen.add(trimmed);
        wtoFailedFiles.push(trimmed);
      }
    }
    if (errHeaderRe.test(line)) {
      const next1 = lines[i + 1] ?? '';
      const next2 = lines[i + 2] ?? '';
      if (wtoRefRe.test(line) || wtoRefRe.test(next1) || wtoRefRe.test(next2)) {
        const block = [line, next1, next2]
          .map((s) => s.trimEnd())
          .filter((s) => s.length > 0)
          .join('\n');
        if (!errSeen.has(block)) {
          errSeen.add(block);
          wtoErrorLines.push(block);
        }
      }
    }
  }

  let status: 'pass' | 'fail' | 'pending' = 'pending';
  if (wtoFailedFiles.length > 0 || wtoErrorLines.length > 0) {
    status = 'fail';
  } else if (runtimeLoadedLine !== null && (queueLoadedOk === null || queueLoadedOk === true)) {
    status = 'pass';
  }

  return {
    status,
    runtimeLoadedLine,
    queueLoadedLine,
    queueLoadedOk,
    coldCompile,
    wtoFailedFiles,
    wtoErrorLines,
  };
}

function listClogs(logsDir: string): string[] {
  if (!existsSync(logsDir)) return [];
  return readdirSync(logsDir)
    .filter((name) => name.endsWith('.clog'))
    .map((name) => join(logsDir, name));
}

function findLatestClog(logsDir: string): string {
  const entries = listClogs(logsDir)
    .map((path) => ({ path, mtimeMs: statSync(path).mtimeMs }))
    .sort((a, b) => b.mtimeMs - a.mtimeMs);
  const first = entries[0];
  if (!first) throw new Error(`no .clog files found in ${logsDir}`);
  return first.path;
}

export function verifyExistingClog(
  gameCopyDir: string,
  clogPath?: string,
): { clogPath: string; analysis: WtoAiClogAnalysis } {
  const exePath = join(gameCopyDir, 'win64', 'aces.exe');
  if (!existsSync(exePath)) throw new Error(`aces.exe not found at ${exePath}`);
  const targetClog = clogPath ?? findLatestClog(join(gameCopyDir, '.game_logs'));
  if (!existsSync(targetClog)) throw new Error(`.clog not found at ${targetClog}`);
  const exeBytes = readFileSync(exePath);
  const clogBytes = readFileSync(targetClog);
  const key = extractClogKey(clogBytes, exeBytes);
  const decoded = decodeClog(clogBytes, key);
  return { clogPath: targetClog, analysis: analyzeClogForWtoAi(decoded) };
}

function atomicWriteFile(filePath: string, bytes: Uint8Array): void {
  const tmpPath = `${filePath}.tmp`;
  writeFileSync(tmpPath, bytes);
  renameSync(tmpPath, filePath);
}

export function syncGroundAiPack(
  gameCopyDir: string,
  scriptsFolder: string,
): { updated: string[]; totalModules: number; backupBytes: Uint8Array } {
  const packPath = join(gameCopyDir, GAME_PACK_FILE);
  if (!existsSync(packPath)) throw new Error(`${GAME_PACK_FILE} not found at ${packPath}`);
  if (!existsSync(scriptsFolder)) throw new Error(`ground AI scripts folder not found at ${scriptsFolder}`);

  const original = readFileSync(packPath);
  const backupBytes = Uint8Array.from(original);
  const archive = readArchive(original);
  const updated: string[] = [];
  const allModules: string[] = [];

  for (const name of readdirSync(scriptsFolder).sort()) {
    if (!name.endsWith('.das')) continue;
    const rel = `${GAME_AI_ARCHIVE_FOLDER}/${name}`;
    allModules.push(rel);
    // Keep the existing client config intact.
    if (name === GAME_AI_CONFIG_FILE) continue;
    const disk = readFileSync(join(scriptsFolder, name));
    const current = archive.files.get(rel);
    if (!current || !Buffer.from(current).equals(disk)) {
      putFile(archive, rel, disk);
      updated.push(rel);
    }
  }

  const out = writeArchive(archive);
  const existingModules = allModules.filter((m) => archive.files.has(m));
  validateGroundAiGamePack(out, existingModules);
  if (updated.length > 0) {
    atomicWriteFile(packPath, out);
  }
  return { updated, totalModules: existingModules.length, backupBytes };
}

function listAcesPids(): number[] {
  const res = spawnSync(
    'powershell',
    ['-NoProfile', '-Command', 'Get-Process aces -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id'],
    { encoding: 'utf8' },
  );
  if (res.status !== 0 && !res.stdout) return [];
  return res.stdout
    .split(/\r?\n/)
    .map((s) => Number.parseInt(s.trim(), 10))
    .filter((n) => Number.isInteger(n) && n > 0);
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function stopAllAcesProcesses(): Promise<void> {
  spawnSync(
    'powershell',
    ['-NoProfile', '-Command', 'Get-Process aces -ErrorAction SilentlyContinue | Stop-Process -Force'],
    { encoding: 'utf8' },
  );
  const deadline = Date.now() + 5000;
  while (Date.now() < deadline) {
    if (listAcesPids().length === 0) return;
    await sleep(250);
  }
}

function launchAcesDetached(exePath: string, cwd: string): number {
  const argLine = DEFAULT_ACES_ARGS.join(' ');
  const cmdLine = `"${exePath}" ${argLine}`;
  const ps = [
    '$startup = New-CimInstance -ClassName Win32_ProcessStartup -ClientOnly -Property @{ ShowWindow = [uint16]1 }',
    `$res = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = '${cmdLine.replace(/'/g, "''")}'; CurrentDirectory = '${cwd.replace(/'/g, "''")}'; ProcessStartupInformation = $startup }`,
    'if ($res.ReturnValue -ne 0) { throw "Win32_Process.Create failed with ReturnValue=$($res.ReturnValue)" }',
    'Write-Output $res.ProcessId',
  ].join('; ');
  const res = spawnSync('powershell', ['-NoProfile', '-Command', ps], { encoding: 'utf8' });
  if (res.status !== 0) {
    throw new Error(`failed to launch aces.exe detached: ${(res.stderr || res.stdout).trim()}`);
  }
  const pid = Number.parseInt(res.stdout.trim().split(/\r?\n/).at(-1) ?? '', 10);
  if (!Number.isInteger(pid) || pid <= 0) {
    throw new Error(`failed to parse launched aces.exe PID from output: ${res.stdout.trim()}`);
  }
  return pid;
}

function killPidTree(pid: number): void {
  spawnSync('taskkill', ['/PID', String(pid), '/T', '/F'], { stdio: 'ignore' });
}

function pickNewClog(logsDir: string, beforeSet: ReadonlySet<string>, pid: number): string | null {
  const candidates = listClogs(logsDir).filter((p) => !beforeSet.has(p));
  if (candidates.length === 0) return null;
  const pidSuffix = `__${pid}.clog`;
  const byPid = candidates.find((p) => p.endsWith(pidSuffix));
  if (byPid) return byPid;
  return candidates
    .map((path) => ({ path, mtimeMs: statSync(path).mtimeMs }))
    .sort((a, b) => b.mtimeMs - a.mtimeMs)[0]?.path ?? null;
}

function createCodedError(message: string, code: string): Error & { code: string } {
  const err = new Error(message) as Error & { code: string };
  err.code = code;
  return err;
}

export async function runRealEngineCompileCheck(
  options: RealEngineCompileOptions,
): Promise<RealEngineCompileResult> {
  const start = Date.now();
  const gameCopyDir = options.gameCopyDir;
  const sync = options.sync ?? true;
  const restoreAfter = options.restoreAfter ?? false;
  const clearAstCache = options.clearAstCache ?? true;
  const killExisting = options.killExisting ?? false;
  const keepRunning = options.keepRunning ?? false;
  const timeoutMs = options.timeoutMs ?? 75_000;
  const pollIntervalMs = options.pollIntervalMs ?? 1000;

  const exePath = join(gameCopyDir, 'win64', 'aces.exe');
  const packPath = join(gameCopyDir, GAME_PACK_FILE);
  const logsDir = join(gameCopyDir, '.game_logs');
  const astCachePath = join(gameCopyDir, 'cache', 'das_ast_x64_rel.bin');

  if (!existsSync(exePath)) throw new Error(`aces.exe not found at ${exePath}`);
  if (!existsSync(packPath)) throw new Error(`${GAME_PACK_FILE} not found at ${packPath}`);

  // Step A: ensure no stale aces.exe holds locks or interferes with the compile check.
  const existingPids = listAcesPids();
  if (existingPids.length > 0) {
    if (!killExisting) {
      throw createCodedError(
        `aces.exe is already running (PID: ${existingPids.join(', ')}); pass --kill-existing or close it first`,
        'ACES_ALREADY_RUNNING',
      );
    }
    await stopAllAcesProcesses();
  }

  let backupBytes: Uint8Array | null = null;
  let updatedModules: string[] = [];
  let launchedPid: number | null = null;
  let clogPath: string | null = null;
  let restoredPack = false;
  let analysis: WtoAiClogAnalysis = {
    status: 'pending',
    runtimeLoadedLine: null,
    queueLoadedLine: null,
    queueLoadedOk: null,
    coldCompile: false,
    wtoFailedFiles: [],
    wtoErrorLines: [],
  };

  try {
    // Step B: sync ground AI scripts if requested.
    if (sync && options.scriptsFolder) {
      const synced = syncGroundAiPack(gameCopyDir, options.scriptsFolder);
      updatedModules = synced.updated;
      backupBytes = synced.backupBytes;
    }

    // Step C: force a true cold compile from .das source instead of reading stale serialized AST.
    if (clearAstCache && existsSync(astCachePath)) {
      rmSync(astCachePath, { force: true });
    }

    // Step D: snapshot existing .clog paths before launching.
    const beforeClogs = new Set(listClogs(logsDir));

    // Step E: launch aces.exe.
    if (keepRunning) {
      launchedPid = launchAcesDetached(exePath, gameCopyDir);
    } else {
      const child = spawn(exePath, [...DEFAULT_ACES_ARGS], {
        cwd: gameCopyDir,
        stdio: 'ignore',
        windowsHide: false,
      });
      launchedPid = child.pid ?? null;
    }
    if (launchedPid === null) {
      throw new Error('failed to obtain PID for launched aces.exe');
    }

    // Step F: poll .clog until daScript finishes loading or reports a wtoai compile error.
    const exeBytes = readFileSync(exePath);
    let cachedKey: Uint8Array | null = null;
    const deadline = Date.now() + timeoutMs;

    while (Date.now() < deadline) {
      await sleep(pollIntervalMs);
      const found = pickNewClog(logsDir, beforeClogs, launchedPid);
      if (!found) continue;
      clogPath = found;
      let clogBytes: Uint8Array;
      try {
        clogBytes = readFileSync(found);
      } catch {
        continue;
      }
      if (clogBytes.length < CLOG_KEY_LEN) continue;
      if (!cachedKey) {
        try {
          cachedKey = extractClogKey(clogBytes, exeBytes);
        } catch {
          continue;
        }
      }
      analysis = analyzeClogForWtoAi(decodeClog(clogBytes, cachedKey));
      if (analysis.status === 'pass') break;
      if (analysis.status === 'fail') {
        // Give the logger a moment to flush trailing error[...]/source lines.
        await sleep(800);
        try {
          const finalBytes = readFileSync(found);
          analysis = analyzeClogForWtoAi(decodeClog(finalBytes, cachedKey));
        } catch {
          // Keep the previously decoded failure analysis.
        }
        break;
      }
    }
  } finally {
    // Step G: stop launched process unless caller requested keepRunning on a passing build.
    if (launchedPid !== null && (!keepRunning || analysis.status !== 'pass')) {
      killPidTree(launchedPid);
      await sleep(1000);
    }
    if (backupBytes !== null && (restoreAfter || analysis.status !== 'pass')) {
      atomicWriteFile(packPath, backupBytes);
      restoredPack = true;
    }
  }

  return {
    ok: analysis.status === 'pass',
    pid: launchedPid,
    clogPath,
    elapsedMs: Date.now() - start,
    updatedModules,
    restoredPack,
    analysis,
  };
}
