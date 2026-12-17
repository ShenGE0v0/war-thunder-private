/**
 * 以分离进程启动受管本地服务，stdin 置空、stdout/stderr 直接写日志文件，
 * 避免调用方管道被后台 Node 进程继承而挂起。stdout 只返回启动 JSON。
 */
import { spawn } from 'node:child_process';
import { closeSync, mkdirSync, openSync, renameSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { parseArgs } from 'node:util';

function parseCli() {
  const args = process.argv.slice(2);
  const sep = args.indexOf('--');
  if (sep < 0) throw new Error('missing -- separator before server args');
  const { values } = parseArgs({ args: args.slice(0, sep), options: {
    node: { type: 'string' }, cwd: { type: 'string' }, stdout: { type: 'string' }, stderr: { type: 'string' }, result: { type: 'string' },
  } });
  if (!values.node || !values.cwd || !values.stdout || !values.stderr) throw new Error('missing --node/--cwd/--stdout/--stderr');
  return { values, serverArgs: args.slice(sep + 1) };
}

try {
  const { values, serverArgs } = parseCli();
  mkdirSync(dirname(values.stdout), { recursive: true });
  mkdirSync(dirname(values.stderr), { recursive: true });
  const outFd = openSync(values.stdout, 'a');
  const errFd = openSync(values.stderr, 'a');
  const child = spawn(resolve(values.node), serverArgs, {
    cwd: resolve(values.cwd),
    detached: true,
    windowsHide: true,
    stdio: ['ignore', outFd, errFd],
  });
  const pid = child.pid;
  if (!pid) throw new Error('spawn returned no pid');
  child.unref();
  closeSync(outFd); closeSync(errFd);
  const payload = JSON.stringify({ ok: true, pid }) + '\n';
  if (values.result) { const tmp = `${values.result}.tmp`; writeFileSync(tmp, payload, 'utf8'); renameSync(tmp, values.result); }
  process.stdout.write(payload);
} catch (error) {
  const payload = JSON.stringify({ ok: false, error: error instanceof Error ? error.message : String(error) }) + '\n';
  if (process.argv.includes('--result')) { try { const p = process.argv[process.argv.indexOf('--result') + 1]; writeFileSync(p, payload, 'utf8'); } catch { /* ignore */ } }
  process.stdout.write(payload);
  process.exitCode = 1;
}