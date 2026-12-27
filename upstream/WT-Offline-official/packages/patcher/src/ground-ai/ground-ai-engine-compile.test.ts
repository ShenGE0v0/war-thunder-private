import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';
import {
  analyzeClogForWtoAi,
  CLOG_KEY_LEN,
  CLOG_MAGIC,
  decodeClog,
  extractClogKey,
  runRealEngineCompileCheck,
} from './engine-compile-check.ts';

const repoRoot = fileURLToPath(new URL('../../../..', import.meta.url));
const scriptsFolder = join(repoRoot, 'game-ai', 'ground');
const workspaceConfigPath = fileURLToPath(new URL('../../../../../../config/wt-private.json', import.meta.url));

function resolveGameCopyDir(): string | null {
  if (process.env.WTO_GAME_COPY_DIR) return process.env.WTO_GAME_COPY_DIR;
  if (existsSync(workspaceConfigPath)) {
    const cfg = JSON.parse(readFileSync(workspaceConfigPath, 'utf8')) as { paths?: { gameCopy?: string } };
    if (cfg.paths?.gameCopy) return cfg.paths.gameCopy;
  }
  return null;
}

describe('real-engine .clog decoder and analyzer', () => {
  it('extracts the 128-byte XOR key from aces.exe bytes and decodes a .clog round-trip', () => {
    const key = new Uint8Array(CLOG_KEY_LEN);
    for (let i = 0; i < CLOG_KEY_LEN; i++) key[i] = (i * 17 + 0x5a) & 0xff;

    const exe = new Uint8Array(512);
    exe.set(key, 193);

    const plaintext = `${CLOG_MAGIC} TIMESTAMP: Dec 17 2026 08:48:36\n26.68 [D]  $10 daScript: file game/wtoai/wto_ai_runtime.das loaded in 642 ms\n`;
    const plainBytes = new TextEncoder().encode(plaintext);
    const enc = new Uint8Array(plainBytes.length);
    for (let i = 0; i < plainBytes.length; i++) {
      enc[i] = (plainBytes[i] ?? 0) ^ (key[i % CLOG_KEY_LEN] ?? 0);
    }

    const derived = extractClogKey(enc, exe);
    assert.deepEqual(derived, key);
    assert.equal(decodeClog(enc, derived), plaintext);
  });

  it('reports pass and coldCompile=true on a clean real-format .clog excerpt', () => {
    const sample = [
      'BUILD TIMESTAMP:   Dec 17 2026 08:48:36',
      ' 21.35 [D]  $10 das: serialize: Versions differ: init from text files, writeback the result.',
      ' 26.45 [D]  $11 dascript: queue: job loaded ok? 1 in 5096 ms 398 files',
      ' 26.68 [W]  $10 daScript: failed to link cpp aot <game/wtoai/wto_ai_runtime.das>: 658 errors',
      ' 26.68 [D]  $10 daScript: file game/wtoai/wto_ai_runtime.das loaded in 642 ms',
      ' 26.68 [D]  $10 das: serialize: Serializing 524 files',
    ].join('\n');

    const res = analyzeClogForWtoAi(sample);
    assert.equal(res.status, 'pass');
    assert.equal(res.coldCompile, true);
    assert.equal(res.queueLoadedOk, true);
    assert.match(res.runtimeLoadedLine ?? '', /wto_ai_runtime\.das loaded in 642 ms/);
    assert.deepEqual(res.wtoFailedFiles, []);
    assert.deepEqual(res.wtoErrorLines, []);
  });

  it('reports fail and captures real engine error lines (utils_common, shellPropsId, temp PropsId)', () => {
    const samples = [
      [
        ' 26.68 [E]  $10 failed to compile <game/wtoai/wto_ai_weak_point_live.das> cwd=E:\\game',
        ' 26.68 [E]  $10 error[30928]: field \'shellPropsId\' not found in Weapon::BulletProperties const? const',
        'game/wtoai/wto_ai_weak_point_live.das:80:28',
        '    let shell = bs.bullet[0].shellPropsId',
      ].join('\n'),
      [
        ' 27.32 [E]  $11 failed to compile <game/wtoai/wto_ai_weak_point_live.das> cwd=E:\\game',
        ' 27.32 [E]  $11 error[30915]: can\'t copy temporary value, PropsManager::PropsId -const = PropsManager::PropsId const&#',
        'game/wtoai/wto_ai_weak_point_live.das:82:13',
        '    outShell = shell',
      ].join('\n'),
      [
        ' 27.00 [E]  $11 failed to compile <game/wtoai/wto_ai_runtime.das> cwd=E:\\game',
        ' 27.00 [E]  $11 error[30101]: module utils_common is not visible directly from wto_ai_weak_point_live',
        'game/wtoai/wto_ai_weak_point_live.das:67:2',
        '  foreach_primary_gun(unit.weap.Weapons) <| $(var weapon)',
      ].join('\n'),
    ];

    for (const sample of samples) {
      const res = analyzeClogForWtoAi(sample);
      assert.equal(res.status, 'fail');
      assert.ok(res.wtoFailedFiles.length >= 1, 'expected wtoFailedFiles entry');
      assert.ok(res.wtoErrorLines.length >= 1, 'expected wtoErrorLines entry');
    }
  });

  it('reports pending while .clog has not yet finished daScript loading', () => {
    const sample = [
      'BUILD TIMESTAMP:   Dec 17 2026 08:48:36',
      '  5.10 [D]  loading shaders...',
    ].join('\n');
    const res = analyzeClogForWtoAi(sample);
    assert.equal(res.status, 'pending');
    assert.equal(res.runtimeLoadedLine, null);
    assert.equal(res.coldCompile, false);
  });
});

describe('real game engine (aces.exe) cold compile test', () => {
  it('cold-compiles game/wtoai/wto_ai_runtime.das cleanly in real aces.exe', async (t) => {
    if (process.env.WTO_TEST_REAL_ENGINE !== '1') {
      return t.skip('Set WTO_TEST_REAL_ENGINE=1 (or run scripts/wt-test-engine-compile.mjs) to execute the live aces.exe compile test');
    }
    const gameCopyDir = resolveGameCopyDir();
    assert.ok(gameCopyDir, 'gameCopyDir must be configured via WTO_GAME_COPY_DIR or config/wt-private.json');

    const res = await runRealEngineCompileCheck({
      gameCopyDir,
      scriptsFolder,
      sync: true,
      restoreAfter: true,
      clearAstCache: true,
      killExisting: process.env.WTO_TEST_KILL_EXISTING === '1',
    });

    assert.equal(
      res.ok,
      true,
      `real engine compile failed:\nfailed=${res.analysis.wtoFailedFiles.join('\n')}\nerrors=${res.analysis.wtoErrorLines.join('\n')}`,
    );
    assert.ok(res.analysis.runtimeLoadedLine, 'expected wto_ai_runtime.das loaded line in .clog');
    assert.deepEqual(res.analysis.wtoFailedFiles, []);
    assert.deepEqual(res.analysis.wtoErrorLines, []);
  });
});
