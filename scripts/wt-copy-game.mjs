/**
 * 从只读原版目录准备独立游戏副本。默认把上游白名单内的静态资源用 NTFS 硬链接复用，
 * 其余文件逐份复制；排除线上玩家数据与日志。只写入 --out，不修改 --source。
 */
import { constants, existsSync, realpathSync, statSync } from 'node:fs';
import { copyFile, link, lstat, mkdir, readdir, realpath, rm, stat, statfs, utimes } from 'node:fs/promises';
import { dirname, isAbsolute, join, relative, resolve, sep } from 'node:path';
import { pathToFileURL } from 'node:url';
import { parseArgs } from 'node:util';

const SKIPPED_TOP_LEVEL = new Set([
  '.game_logs', 'cache', 'replays', 'screenshots', 'usermissions', 'userskins', 'usersights',
  '.gaijin_updater_logs', '.launcher_log', '.obsolete', '.start_app_logs', 'warthundercdk', 'wtoffline',
]);

function usageError(message) {
  process.stdout.write(JSON.stringify({ ok: false, error: message }, null, 2) + '\n');
  process.exitCode = 2;
}

function isInside(child, parent) {
  const rel = relative(parent, child);
  return rel === '' || (!rel.startsWith('..') && !isAbsolute(rel));
}

async function scanTree(source, applyHardlinkRules) {
  const files = [];
  const folders = [];
  let linkedBytes = 0;
  let linkedFiles = 0;
  const pending = [source];
  while (pending.length > 0) {
    const folder = pending.pop();
    const entries = await readdir(folder, { withFileTypes: true });
    if (folder !== source) {
      if (entries.some((entry) => entry.isFile() && entry.name.toLowerCase() === 'wtoffline launcher.exe')) continue;
      folders.push(relative(source, folder));
    }
    for (const entry of entries) {
      const fullPath = join(folder, entry.name);
      if (folder === source && SKIPPED_TOP_LEVEL.has(entry.name.toLowerCase())) continue;
      if (entry.isDirectory()) {
        pending.push(fullPath);
      } else if (entry.isFile()) {
        const info = await lstat(fullPath);
        const relativePath = relative(source, fullPath);
        const hardlink = applyHardlinkRules(relativePath, info.size);
        files.push({ relativePath, bytes: info.size, atimeMs: info.atimeMs, mtimeMs: info.mtimeMs, hardlink });
        if (hardlink) { linkedBytes += info.size; linkedFiles += 1; }
      }
    }
  }
  return { files, folders, linkedBytes, linkedFiles };
}

async function main() {
  const { values } = parseArgs({
    options: {
      source: { type: 'string' },
      out: { type: 'string' },
      mode: { type: 'string', default: 'hardlink' },
      upstream: { type: 'string' },
      'reserve-mib': { type: 'string', default: '256' },
    },
  });
  if (!values.source || !values.out) { usageError('usage: wt-copy-game.mjs --source <stock> --out <new copy> --mode hardlink|copy --upstream <dir>'); return; }
  const mode = values.mode;
  if (!['hardlink', 'copy'].includes(mode)) { usageError(`unknown copy mode: ${mode}`); return; }
  const sourceInput = resolve(values.source);
  const outInput = resolve(values.out);
  if (!existsSync(sourceInput) || !statSync(sourceInput).isDirectory()) throw new Error(`原版目录不存在: ${sourceInput}`);
  const source = await realpath(sourceInput);
  const out = resolve(outInput);
  const outParent = dirname(out);
  await mkdir(outParent, { recursive: true });
  const outParentCanonical = await realpath(outParent);
  const outCanonical = join(outParentCanonical, relative(outParent, out));
  if (isInside(outCanonical, source) || isInside(source, outCanonical)) throw new Error('输出目录与原版目录不得相同或互相包含');
  if (outCanonical.toLowerCase().split(sep).includes('steamapps')) throw new Error('输出目录不得位于 Steam 库（steamapps）内');
  if (existsSync(out)) {
    const existing = await readdir(out);
    if (existing.length > 0) throw new Error(`输出目录已存在且非空: ${out}`);
  }
  let isHardlink = (rel, bytes) => false;
  if (mode === 'hardlink') {
    if (!values.upstream) throw new Error('hardlink 模式需要 --upstream 以读取上游硬链接白名单');
    const rulesModule = await import(pathToFileURL(join(resolve(values.upstream), 'packages/patcher/src/hardlink-resources.ts')).href);
    const rules = rulesModule.hardlinkResourceRules();
    // 与上游 launcher 一致：只有白名单静态资源参与硬链接，其余全部复制。
    isHardlink = (rel, bytes) => rulesModule.isHardlinkableResource(rel, bytes);
  }
  const sourceStat = await stat(source);
  const parentStat = await stat(outParentCanonical);
  if (sourceStat.dev !== parentStat.dev) throw new Error('hardlink 或同卷部署不可用：原版与输出目录不在同一卷，请将 copyMode 设为 copy 或修改 gameCopy 路径');
  const plan = await scanTree(source, isHardlink);
  const linkedBytes = mode === 'hardlink' ? plan.linkedBytes : 0;
  const linkedFiles = mode === 'hardlink' ? plan.linkedFiles : 0;
  for (const file of plan.files) if (mode !== 'hardlink') file.hardlink = false;
  const totalBytes = plan.files.reduce((sum, file) => sum + file.bytes, 0);
  const copiedBytes = totalBytes - linkedBytes;
  const copiedFiles = plan.files.length - linkedFiles;
  const reserveBytes = Number(values['reserve-mib']) * 1024 * 1024;
  const fsStats = await statfs(outParentCanonical);
  const freeBytes = Number(fsStats.bavail) * Number(fsStats.bsize);
  if (Number.isFinite(freeBytes) && freeBytes < copiedBytes + reserveBytes) {
    throw new Error(`目标卷剩余空间不足：需要复制约 ${(copiedBytes / 1073741824).toFixed(2)} GiB，加预留共 ${((copiedBytes + reserveBytes) / 1073741824).toFixed(2)} GiB，可用 ${(freeBytes / 1073741824).toFixed(2)} GiB`);
  }
  let created = false;
  try {
    await mkdir(out, { recursive: true });
    created = true;
    for (const folder of plan.folders) await mkdir(join(out, folder), { recursive: true });
    let done = 0;
    for (const file of plan.files) {
      const from = join(source, file.relativePath);
      const to = join(out, file.relativePath);
      await mkdir(dirname(to), { recursive: true });
      if (file.hardlink) {
        // link 会增加源文件链接计数，但原子替换已打补丁的目标文件不会影响源文件内容。
        await link(from, to);
      } else {
        await copyFile(from, to, constants.COPYFILE_EXCL);
        try { const meta = await stat(from); await utimes(to, meta.atime, meta.mtime); } catch { /* 时间戳保留失败不影响内容 */ }
      }
      done += 1;
    }
    const result = {
      ok: true, mode, source, out: outCanonical, totalFiles: plan.files.length, totalBytes, copiedFiles, copiedBytes, linkedFiles, linkedBytes,
      skippedTopLevel: [...SKIPPED_TOP_LEVEL], doneFiles: done,
    };
    process.stdout.write(JSON.stringify(result, null, 2) + '\n');
  } catch (error) {
    if (created) { try { await rm(out, { recursive: true, force: true }); } catch { /* 清理失败交由上层报告 */ } }
    throw error;
  }
}

main().catch((error) => {
  process.stdout.write(JSON.stringify({ ok: false, error: error instanceof Error ? error.message : String(error) }, null, 2) + '\n');
  process.exitCode = 1;
});
