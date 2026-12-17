#!/usr/bin/env node
/** Read effective tuning using the official upstream server loader, without starting the server. */
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const repo = resolve(here, '..', '..');
const argv = process.argv.slice(2);
function arg(name, fallback) {
  const i = argv.indexOf('--' + name);
  return i >= 0 && argv[i + 1] ? argv[i + 1] : fallback;
}
const upstream = resolve(arg('upstream', join(repo, 'upstream', 'WT-Offline-official')));
const data = resolve(arg('data', ''));
if (!arg('data', '')) {
  console.error('usage: node tools/verify/read-tuning.mjs --data DIR [--upstream DIR]');
  process.exit(2);
}
try {
  const mod = await import(pathToFileURL(join(upstream, 'apps', 'server', 'src', 'tuning', 'tuning.ts')).href);
  const tuning = mod.loadTuning(data, () => {});
  console.log(JSON.stringify({ ok: true, newProfile: tuning.newProfile, battle: { playerCount: tuning.battle?.playerCount ?? null } }, null, 2));
} catch (error) {
  console.error(JSON.stringify({ ok: false, error: String(error?.message ?? error) }));
  process.exitCode = 1;
}
