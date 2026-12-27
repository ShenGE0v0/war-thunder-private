#!/usr/bin/env node
/**
 * Real War Thunder (`aces.exe`) daScript compile verifier CLI.
 *
 * Usage:
 *   node scripts/wt-test-engine-compile.mjs [options]
 *
 * Options:
 *   --game-copy <dir>    Override game-copy directory (default: WTO_GAME_COPY_DIR or config/wt-private.json)
 *   --latest-clog        Decode and verify the most recent .clog without launching aces.exe
 *   --verify-clog <file> Decode and verify a specific .clog file without launching aces.exe
 *   --no-sync            Do not patch game/wtoai/*.das before launching
 *   --restore            Restore original game.vromfs.bin even if compilation passes
 *   --keep-cache         Do not delete cache/das_ast_x64_rel.bin before launching
 *   --kill-existing      Stop any already-running aces.exe before launching
 *   --keep-running       Keep aces.exe running (detached) when compilation passes
 *   --timeout <sec>      Timeout in seconds (default: 75)
 *   --json               Emit a single JSON result object
 *   --help               Show this help message
 */
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  runRealEngineCompileCheck,
  verifyExistingClog,
} from '../upstream/WT-Offline-official/packages/patcher/src/ground-ai/engine-compile-check.ts';

const scriptDir = dirname(fileURLToPath(import.meta.url));
const workspaceRoot = resolve(scriptDir, '..');
const defaultScriptsFolder = join(workspaceRoot, 'upstream', 'WT-Offline-official', 'game-ai', 'ground');

function printHelp() {
  console.log(`Usage: node scripts/wt-test-engine-compile.mjs [options]

Options:
  --game-copy <dir>    Override game-copy directory (default: WTO_GAME_COPY_DIR or config/wt-private.json)
  --latest-clog        Decode and verify the most recent .clog without launching aces.exe
  --verify-clog <file> Decode and verify a specific .clog file without launching aces.exe
  --no-sync            Do not patch game/wtoai/*.das before launching
  --restore            Restore original game.vromfs.bin even if compilation passes
  --keep-cache         Do not delete cache/das_ast_x64_rel.bin before launching
  --kill-existing      Stop any already-running aces.exe before launching
  --keep-running       Keep aces.exe running (detached) when compilation passes
  --timeout <sec>      Timeout in seconds (default: 75)
  --json               Emit a single JSON result object
  --help               Show this help message`);
}

function resolveGameCopyDir(cliValue) {
  if (cliValue) return cliValue;
  if (process.env.WTO_GAME_COPY_DIR) return process.env.WTO_GAME_COPY_DIR;
  const cfgPath = join(workspaceRoot, 'config', 'wt-private.json');
  if (existsSync(cfgPath)) {
    const cfg = JSON.parse(readFileSync(cfgPath, 'utf8'));
    if (cfg?.paths?.gameCopy) return cfg.paths.gameCopy;
  }
  throw new Error('Could not resolve gameCopy directory; pass --game-copy <dir> or set WTO_GAME_COPY_DIR');
}

function parseArgs(argv) {
  const opts = {
    gameCopyDir: undefined,
    latestClog: false,
    verifyClog: undefined,
    sync: true,
    restoreAfter: false,
    clearAstCache: true,
    killExisting: false,
    keepRunning: false,
    timeoutSec: 75,
    json: false,
    help: false,
  };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    switch (arg) {
      case '--help':
      case '-h':
        opts.help = true;
        break;
      case '--game-copy':
        opts.gameCopyDir = argv[++i];
        if (!opts.gameCopyDir) throw new Error('--game-copy requires a directory path');
        break;
      case '--latest-clog':
        opts.latestClog = true;
        break;
      case '--verify-clog':
        opts.verifyClog = argv[++i];
        if (!opts.verifyClog) throw new Error('--verify-clog requires a file path');
        break;
      case '--no-sync':
        opts.sync = false;
        break;
      case '--restore':
        opts.restoreAfter = true;
        break;
      case '--keep-cache':
        opts.clearAstCache = false;
        break;
      case '--kill-existing':
        opts.killExisting = true;
        break;
      case '--keep-running':
        opts.keepRunning = true;
        break;
      case '--timeout': {
        const raw = argv[++i];
        const sec = Number.parseInt(raw ?? '', 10);
        if (!Number.isInteger(sec) || sec <= 0) throw new Error('--timeout requires a positive integer (seconds)');
        opts.timeoutSec = sec;
        break;
      }
      case '--json':
        opts.json = true;
        break;
      default:
        throw new Error(`Unknown option: ${arg}`);
    }
  }
  return opts;
}

function printHumanAnalysis(label, clogPath, analysis, extra = {}) {
  const statusTag = analysis.status === 'pass' ? 'PASS' : analysis.status === 'fail' ? 'FAIL' : 'PENDING';
  console.log(`[${statusTag}] ${label}`);
  if (clogPath) console.log(`  clog: ${clogPath}`);
  if (extra.pid !== undefined && extra.pid !== null) console.log(`  pid: ${extra.pid}`);
  if (extra.elapsedMs !== undefined) console.log(`  elapsed: ${(extra.elapsedMs / 1000).toFixed(1)}s`);
  console.log(`  coldCompile: ${analysis.coldCompile}`);
  if (analysis.queueLoadedLine) console.log(`  queue: ${analysis.queueLoadedLine}`);
  if (analysis.runtimeLoadedLine) console.log(`  runtime: ${analysis.runtimeLoadedLine}`);
  if (extra.updatedModules && extra.updatedModules.length > 0) {
    console.log(`  updated: ${extra.updatedModules.join(', ')}`);
  }
  if (extra.restoredPack) console.log('  restored: game.vromfs.bin rolled back to original bytes');
  if (analysis.wtoFailedFiles.length > 0) {
    console.log(`  failedFiles (${analysis.wtoFailedFiles.length}):`);
    for (const f of analysis.wtoFailedFiles) console.log(`    ${f}`);
  }
  if (analysis.wtoErrorLines.length > 0) {
    console.log(`  errorLines (${analysis.wtoErrorLines.length}):`);
    for (const e of analysis.wtoErrorLines) {
      for (const l of e.split('\n')) console.log(`    ${l}`);
    }
  }
}

async function main() {
  let opts;
  try {
    opts = parseArgs(process.argv.slice(2));
  } catch (err) {
    console.error(`Error: ${err.message}`);
    process.exit(2);
  }
  if (opts.help) {
    printHelp();
    process.exit(0);
  }

  let gameCopyDir;
  try {
    gameCopyDir = resolveGameCopyDir(opts.gameCopyDir);
  } catch (err) {
    console.error(`Error: ${err.message}`);
    process.exit(2);
  }

  try {
    if (opts.latestClog || opts.verifyClog) {
      const result = verifyExistingClog(gameCopyDir, opts.verifyClog);
      const ok = result.analysis.status === 'pass';
      if (opts.json) {
        console.log(JSON.stringify({ ok, ...result }, null, 2));
      } else {
        printHumanAnalysis('Existing .clog verification', result.clogPath, result.analysis);
      }
      process.exit(ok ? 0 : 1);
    }

    const result = await runRealEngineCompileCheck({
      gameCopyDir,
      scriptsFolder: defaultScriptsFolder,
      sync: opts.sync,
      restoreAfter: opts.restoreAfter,
      clearAstCache: opts.clearAstCache,
      killExisting: opts.killExisting,
      keepRunning: opts.keepRunning,
      timeoutMs: opts.timeoutSec * 1000,
    });
    if (opts.json) {
      console.log(JSON.stringify(result, null, 2));
    } else {
      printHumanAnalysis('Real game engine (aces.exe) compile check', result.clogPath, result.analysis, result);
    }
    process.exit(result.ok ? 0 : 1);
  } catch (err) {
    if (opts.json) {
      console.log(JSON.stringify({ ok: false, error: err.message, code: err.code ?? null }, null, 2));
    } else {
      console.error(`Error: ${err.message}`);
    }
    process.exit(err.code === 'ACES_ALREADY_RUNNING' ? 2 : 1);
  }
}

await main();
