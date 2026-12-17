/**
 * 只读预检：核对上游基线、原版核心文件、补丁集全量命中和原生钩子。
 * 由 scripts/wt.ps1 调用；不写入任何文件，stdout 只输出 JSON。
 */
import { createHash } from 'node:crypto';
import { createReadStream, existsSync, readFileSync, statSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { parseArgs } from 'node:util';

function parseCli() {
  const { values } = parseArgs({
    options: {
      config: { type: 'string' },
      'repo-root': { type: 'string' },
      port: { type: 'string' },
      'hashes-only': { type: 'boolean', default: false },
    },
  });
  if (!values.config || !values['repo-root']) throw new Error('usage: wt-preflight.mjs --config <file> --repo-root <dir> [--port <n>] [--hashes-only]');
  return values;
}

async function sha256File(path) {
  return await new Promise((resolveHash, rejectHash) => {
    const hash = createHash('sha256');
    const stream = createReadStream(path);
    stream.on('data', (chunk) => hash.update(chunk));
    stream.on('error', rejectHash);
    stream.on('end', () => resolveHash(hash.digest('hex')));
  });
}

function errorMessage(error) {
  return error instanceof Error ? error.message : String(error);
}

function addError(errors, code, message) {
  errors.push({ code, message });
}

async function readCoreHashes(stockGame, expectedMap) {
  const actual = {};
  const details = {};
  const errors = [];
  for (const [relativePath, expectedRaw] of Object.entries(expectedMap ?? {})) {
    const fullPath = join(stockGame, relativePath);
    const expected = String(expectedRaw).toLowerCase();
    const entry = { relativePath, expectedSha256: expected, actualSha256: null, exists: false, bytes: 0, matches: false };
    if (!existsSync(fullPath) || !statSync(fullPath).isFile()) {
      addError(errors, 'core-file-missing', `原版核心文件缺失: ${relativePath}`);
    } else {
      try {
        const info = statSync(fullPath);
        const digest = await sha256File(fullPath);
        entry.exists = true;
        entry.bytes = info.size;
        entry.actualSha256 = digest;
        entry.matches = digest === expected;
        actual[relativePath] = digest;
        if (!entry.matches) addError(errors, 'core-hash-mismatch', `原版核心文件哈希不匹配: ${relativePath}`);
      } catch (error) {
        addError(errors, 'core-hash-error', `读取原版核心文件失败: ${relativePath}: ${errorMessage(error)}`);
      }
    }
    details[relativePath] = entry;
  }
  return { actual, details, errors };
}

async function main() {
  const args = parseCli();
  const repoRoot = resolve(args['repo-root']);
  const configPath = resolve(args.config);
  const config = JSON.parse(readFileSync(configPath, 'utf8'));
  const resolvePath = (value) => resolve(repoRoot, value);
  const P = config.paths ?? {};
  const expectedVersion = config.client?.expectedVersion ?? '';
  const upstreamDir = resolvePath(P.upstream ?? '');
  const patchesDir = resolvePath(P.patches ?? '');
  const stockGame = resolvePath(P.stockGame ?? '');
  const nativeDir = resolvePath(P.nativeDir ?? '');
  const effectivePort = Number(args.port ?? config.server?.port);

  const core = await readCoreHashes(stockGame, config.client?.coreSha256);
  if (args['hashes-only']) {
    process.stdout.write(JSON.stringify({
      hashesOnly: true,
      client: { stockGame, expectedVersion, coreSha256: core.actual, files: core.details, errors: core.errors },
    }, null, 2) + '\n');
    return;
  }

  const errors = [];
  const warnings = [];
  const upstream = {
    path: upstreamDir,
    exists: existsSync(upstreamDir),
    expectedCommit: config.upstream?.expectedCommit ?? '',
    actualCommit: null,
    commitMatches: false,
    requiredFiles: {},
    nodeModulesPresent: false,
  };
  const requiredUpstream = [
    'package.json',
    'scripts/build-game-copy.ts',
    'apps/server/src/cli.ts',
    'packages/patcher/src/index.ts',
  ];
  for (const rel of requiredUpstream) {
    const present = existsSync(join(upstreamDir, rel));
    upstream.requiredFiles[rel] = present;
    if (!present) addError(errors, 'upstream-file-missing', `上游文件缺失: ${rel}`);
  }
  upstream.nodeModulesPresent = existsSync(join(upstreamDir, 'node_modules'));
  if (!upstream.nodeModulesPresent) addError(errors, 'node-modules-missing', '上游 node_modules 不存在，请先在 upstream 目录完成依赖安装');
  const sourceFile = join(upstreamDir, '.upstream-source.json');
  if (existsSync(sourceFile)) {
    try {
      const info = JSON.parse(readFileSync(sourceFile, 'utf8'));
      upstream.actualCommit = info.commit ?? null;
      const expected = String(upstream.expectedCommit).toLowerCase();
      const actual = String(upstream.actualCommit ?? '').toLowerCase();
      upstream.commitMatches = actual.length > 0 && (actual === expected || actual.startsWith(expected) || expected.startsWith(actual));
      if (!upstream.commitMatches) addError(errors, 'upstream-commit-mismatch', `上游 commit 与配置不符: 实际 ${upstream.actualCommit}, 期望 ${upstream.expectedCommit}`);
    } catch (error) {
      addError(errors, 'upstream-source-unreadable', `读取 .upstream-source.json 失败: ${errorMessage(error)}`);
    }
  } else {
    addError(errors, 'upstream-source-missing', '缺少上游 .upstream-source.json，基线无法核对');
  }

  const native = { path: join(nativeDir, 'wto_ws.dll'), exists: false, bytes: 0, sha256: null };
  if (existsSync(native.path) && statSync(native.path).isFile()) {
    native.exists = true;
    native.bytes = statSync(native.path).size;
    native.sha256 = await sha256File(native.path);
    if (native.bytes === 0) addError(errors, 'native-hook-empty', 'wto_ws.dll 为空文件');
  } else {
    addError(errors, 'native-hook-missing', `原生钩子库缺失: ${native.path}`);
  }

  for (const item of core.errors) errors.push(item);

  const client = {
    stockGame,
    exists: existsSync(stockGame),
    expectedVersion,
    coreSha256: core.actual,
    files: core.details,
  };
  if (!client.exists) addError(errors, 'stock-game-missing', `原版游戏目录不存在: ${stockGame}`);

  const patches = {
    path: patchesDir,
    exists: existsSync(patchesDir),
    summary: null,
    expectedCounts: config.upstream?.expectedPatchCounts ?? null,
    countsMatch: false,
    targetVersionRecordExists: false,
    targetVersionRecordPath: join(patchesDir, 'versions', `${expectedVersion}.jsonc`),
  };
  if (!patches.exists) addError(errors, 'patches-missing', `补丁集目录不存在: ${patchesDir}`);
  for (const folder of ['exe', 'gui', 'native', 'versions']) {
    if (!existsSync(join(patchesDir, folder))) addError(errors, 'patch-folder-missing', `补丁集缺少子目录: ${folder}`);
  }
  patches.targetVersionRecordExists = existsSync(patches.targetVersionRecordPath);
  if (!patches.targetVersionRecordExists) warnings.push({ code: 'no-target-version-record', message: `补丁集尚无 ${expectedVersion} 的版本核对记录（不作为构建阻塞项）` });

  const compatibility = {
    ready: false,
    checked: false,
    gameVersion: null,
    patchTotals: null,
    applied: null,
    unavailableCount: null,
    unavailable: {},
    essentialBlockers: [],
    error: null,
  };
  let rec = null;
  let checkPatchers = null;
  if (patches.exists && upstream.requiredFiles['packages/patcher/src/index.ts']) {
    try {
      const patcherUrl = pathToFileURL(join(upstreamDir, 'packages/patcher/src/index.ts')).href;
      checkPatchers = await import(patcherUrl);
      if (existsSync(join(patchesDir, 'exe')) && existsSync(join(patchesDir, 'gui')) && existsSync(join(patchesDir, 'native')) && existsSync(join(patchesDir, 'versions'))) {
        patches.summary = checkPatchers.checkPatchSet(patchesDir);
        const expectedCounts = patches.expectedCounts ?? {};
        patches.countsMatch = ['exe', 'gui', 'native'].every((key) => expectedCounts[key] === undefined || patches.summary[`${key}Patches`] === expectedCounts[key] || (key === 'native' && patches.summary.nativeModules === expectedCounts[key]));
        if (!patches.countsMatch) {
          addError(errors, 'patch-count-mismatch', `补丁数量与清单不符: 实际 ${patches.summary.exePatches}/${patches.summary.guiPatches}/${patches.summary.nativeModules} (exe/gui/native)，期望 ${expectedCounts.exe ?? '-'}/${expectedCounts.gui ?? '-'}/${expectedCounts.native ?? '-'}`);
        }
      }
      const exeBytes = existsSync(join(stockGame, 'win64/aces.exe')) ? readFileSync(join(stockGame, 'win64/aces.exe')) : null;
      const guiBytes = existsSync(join(stockGame, 'gui.vromfs.bin')) ? readFileSync(join(stockGame, 'gui.vromfs.bin')) : null;
      if (exeBytes && guiBytes) {
        compatibility.checked = true;
        rec = checkPatchers.checkGameBuild({ executable: exeBytes, guiPack: guiBytes, patches: patchesDir });
        compatibility.gameVersion = rec.gameVersion;
        client.gameVersion = rec.gameVersion;
        client.versionMatches = rec.gameVersion === expectedVersion;
        if (!client.versionMatches) addError(errors, 'client-version-mismatch', `客户端版本为 ${rec.gameVersion}，期望 ${expectedVersion}`);
        const applied = {
          exe: Object.keys(rec.exePatches).length,
          gui: Object.keys(rec.guiPatches).length,
          native: Object.keys(rec.nativeModules).length,
        };
        const totals = patches.summary ? { exe: patches.summary.exePatches, gui: patches.summary.guiPatches, native: patches.summary.nativeModules } : { exe: applied.exe, gui: applied.gui, native: applied.native };
        const unavailableEntries = Object.entries(rec.unavailable ?? {});
        compatibility.patchTotals = totals;
        compatibility.applied = applied;
        compatibility.unavailable = Object.fromEntries(unavailableEntries);
        compatibility.unavailableCount = unavailableEntries.length;
        compatibility.ready = unavailableEntries.length === 0 && patches.countsMatch && client.versionMatches !== false;
        let features = [];
        try { features = checkPatchers.patchFeatures(patchesDir); } catch (error) { addError(errors, 'patch-features-error', `解析补丁功能标签失败: ${errorMessage(error)}`); }
        const tagsById = new Map();
        for (const feature of features) for (const id of feature.patchIds ?? []) {
          if (!tagsById.has(id)) tagsById.set(id, []);
          tagsById.get(id).push(feature.tag);
        }
        for (const [id, reason] of unavailableEntries) {
          addError(errors, 'patch-unavailable', `${id}: ${reason}`);
          const tags = tagsById.get(id) ?? [];
          const essentialTags = tags.filter((tag) => checkPatchers.ESSENTIAL_FEATURES.has(tag));
          if (essentialTags.length) compatibility.essentialBlockers.push({ id, reason, features: essentialTags });
        }
        if (unavailableEntries.length === 0) {
          // 全部命中：仍需检查总数量是否一致，避免补丁集缺文件却全部命中。
          compatibility.ready = patches.countsMatch;
        }
      } else {
        compatibility.error = '原版 aces.exe 或 gui.vromfs.bin 缺失，未执行补丁命中检查';
        addError(errors, 'compat-check-unavailable', compatibility.error);
      }
    } catch (error) {
      compatibility.error = errorMessage(error);
      addError(errors, 'patch-check-failed', `补丁预检异常: ${compatibility.error}`);
    }
  } else {
    compatibility.error = '上游或补丁集缺失，未执行补丁命中检查';
    addError(errors, 'compat-check-skipped', compatibility.error);
  }
  if (compatibility.checked && !rec) compatibility.ready = false;

  const ready = errors.length === 0;
  const result = {
    schemaVersion: 1,
    ok: ready,
    ready,
    generatedAt: new Date().toISOString(),
    effectivePort,
    upstream,
    native,
    patches,
    client,
    compatibility,
    errors,
    warnings,
  };
  process.stdout.write(JSON.stringify(result, null, 2) + '\n');
}

main().catch((error) => {
  process.stdout.write(JSON.stringify({ schemaVersion: 1, ok: false, ready: false, fatal: errorMessage(error), errors: [{ code: 'preflight-fatal', message: errorMessage(error) }] }, null, 2) + '\n');
  process.exitCode = 1;
});
