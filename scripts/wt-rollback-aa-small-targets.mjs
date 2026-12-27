#!/usr/bin/env node
/**
 * Rollback helper for the aa-small-targets patch.
 * - Verifies the backup and manifest hashes before doing anything.
 * - --check          verify backup and report current game archive state
 * - --to <file>      copy the verified original backup to another file (no process kill)
 * - (default)        stop aces.exe when needed and restore game archive from backup
 * - --no-kill        refuse default restore while aces.exe is running
 */
import { createHash } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { copyFileSync, existsSync, readFileSync, statSync } from 'node:fs';
import { dirname, isAbsolute, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const workspaceRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const manifestPath = resolve(workspaceRoot, 'runtime/backups/aa-small-targets/manifest.json');
function parseArgs(argv) {
  const opts = { check: false, to: '', noKill: false };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--check') opts.check = true;
    else if (a === '--to') { opts.to = argv[++i] || ''; if (!opts.to) throw new Error('--to requires a path'); }
    else if (a === '--no-kill') opts.noKill = true;
    else if (a === '--help' || a === '-h') { console.log('Usage: node scripts/wt-rollback-aa-small-targets.mjs [--check] [--to <file>] [--no-kill]'); process.exit(0); }
    else throw new Error('Unknown argument: ' + a);
  }
  if (opts.check && opts.to) throw new Error('use --check or --to, not both');
  return opts;
}
const opts = parseArgs(process.argv.slice(2));
const sha256 = (path) => createHash('sha256').update(readFileSync(path)).digest('hex').toLowerCase();
const relOrAbs = (p) => isAbsolute(p) ? p : resolve(workspaceRoot, p);
function verify(path, expected, label) {
  if (!existsSync(path)) throw new Error(label + ' not found: ' + path);
  const st = statSync(path);
  const actual = sha256(path);
  const want = String(expected || '').toLowerCase();
  if (st.size !== Number(expectedSize(label)) || actual !== want) {
    throw new Error(label + ' integrity check failed: size=' + st.size + ' sha256=' + actual);
  }
  console.log(label + ' OK: ' + st.size + ' bytes sha256=' + actual);
  return actual;
}
function expectedSize(label) { return label === 'backup' ? manifest.original.size : manifest.patched.size; }
function isAcesRunning() {
  const r = spawnSync('tasklist', ['/FI', 'IMAGENAME eq aces.exe', '/NH'], { encoding: 'utf8', windowsHide: true });
  return /aces\.exe/i.test(r.stdout || '');
}
function sleep(ms) { Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms); }
function restore(target) {
  copyFileSync(backupPath, target);
  const st = statSync(target);
  const actual = sha256(target);
  if (st.size !== manifest.original.size || actual !== manifest.original.sha256.toLowerCase()) {
    throw new Error('restored file verification failed: ' + target);
  }
  console.log('RESTORED: ' + target);
  console.log('RESTORED ' + st.size + ' bytes sha256=' + actual);
}

if (!existsSync(manifestPath)) throw new Error('manifest not found: ' + manifestPath);
const manifest = JSON.parse(readFileSync(manifestPath, 'utf8'));
const backupPath = relOrAbs(manifest.backupPath);
const gamePath = relOrAbs(manifest.archivePath);
verify(backupPath, manifest.original.sha256, 'backup');

if (opts.check) {
  if (!existsSync(gamePath)) { console.log('game archive missing: ' + gamePath); process.exit(1); }
  const st = statSync(gamePath);
  const actual = sha256(gamePath);
  const state = actual === manifest.original.sha256.toLowerCase() ? 'ORIGINAL' : actual === manifest.patched.sha256.toLowerCase() ? 'PATCHED' : 'UNKNOWN';
  console.log('game archive: ' + gamePath);
  console.log('game archive state: ' + state + ' size=' + st.size + ' sha256=' + actual);
  console.log('aces.exe running: ' + (isAcesRunning() ? 'yes' : 'no'));
  process.exit(0);
}
if (opts.to) {
  const target = resolve(opts.to);
  if (!existsSync(dirname(target))) throw new Error('target directory does not exist: ' + dirname(target));
  restore(target);
  process.exit(0);
}
if (isAcesRunning()) {
  if (opts.noKill) throw new Error('aces.exe is running; close the game first or omit --no-kill');
  console.log('Stopping aces.exe ...');
  const k = spawnSync('taskkill', ['/IM', 'aces.exe', '/F'], { stdio: 'inherit', windowsHide: true });
  for (let i = 0; i < 20 && isAcesRunning(); i++) sleep(250);
  if (isAcesRunning()) throw new Error('aces.exe is still running after taskkill');
}
restore(gamePath);
console.log('Rollback complete. Start the game again with: node scripts/wt-test-engine-compile.mjs --kill-existing --keep-running');
