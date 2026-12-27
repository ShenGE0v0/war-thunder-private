#!/usr/bin/env node
/**
 * Add the stock Sky Sabre / IRIS-T SLM 30-150 kg targetPriority rules to split SAM
 * launcher weapons that lack them. Reads a source aces.vromfs.bin and writes a separate
 * patched pack; it never overwrites the input. Validation is performed on a fresh
 * read-back of the written archive.
 */
import { createHash } from 'node:crypto';
import { mkdirSync, readFileSync, realpathSync, writeFileSync } from 'node:fs';
import { basename, dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const workspaceRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const vromfsUrl = pathToFileURL(resolve(workspaceRoot, 'upstream/WT-Offline-official/packages/vromfs/src/index.ts')).href;
const blkUrl = pathToFileURL(resolve(workspaceRoot, 'upstream/WT-Offline-official/packages/blk/src/index.ts')).href;
const { readArchive, writeArchive, getFile, putFile, NAME_MAP_PATH } = await import(vromfsUrl);
const { decodeBlk, encodeBlk, parseSharedNameMap, cloneBlock } = await import(blkUrl);

function parseArgs(argv) {
  const opts = { input: '', output: '', dryRun: false };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--input') opts.input = argv[++i] || '';
    else if (a === '--output') opts.output = argv[++i] || '';
    else if (a === '--dry-run') opts.dryRun = true;
    else if (a === '--help' || a === '-h') { console.log('Usage: node scripts/wt-patch-aa-small-targets.mjs --input <aces.vromfs.bin> [--output <patched.bin>] [--dry-run]'); process.exit(0); }
    else throw new Error('Unknown argument: ' + a);
  }
  if (!opts.input) throw new Error('--input is required');
  if (!opts.dryRun && !opts.output) throw new Error('--output is required unless --dry-run');
  return opts;
}
const opts = parseArgs(process.argv.slice(2));
const inputPath = resolve(opts.input);
const outputPath = opts.output ? resolve(opts.output) : '';
// Resolve symlinks/junctions and 8.3 aliases so --output cannot write over --input.
function canonicalPath(p) {
  const abs = resolve(p);
  try { return realpathSync.native(abs); } catch {}
  try { return join(realpathSync.native(dirname(abs)), basename(abs)); } catch {}
  return abs;
}
if (!opts.dryRun && outputPath && canonicalPath(outputPath).toLowerCase() === canonicalPath(inputPath).toLowerCase()) {
  throw new Error('refusing to overwrite --input in place');
}
const sha256 = (buf) => createHash('sha256').update(buf).digest('hex');
const prefix = 'gamedata/units/tankmodels/';
const refName = 'uk_sky_sabre_launcher.blk';
const secondRefName = 'germ_iris_slm_launcher.blk';
const targetNames = [
  'fr_samp_t_launcher.blk', 'it_samp_t_launcher.blk',
  'jp_type_03_chusam_launcher.blk', 'jp_type_81_tansam_launcher.blk',
  'sw_nasams_launcher.blk', 'us_nasams_launcher.blk',
  'us_sl_amraam_launcher.blk', 'ussr_buk_m3_launcher.blk',
];
const originalBytes = readFileSync(inputPath);
const originalSha = sha256(originalBytes);
const archive = readArchive(originalBytes);
const originalKeys = [...archive.files.keys()].sort();
const dicts = originalKeys.filter((k) => k.endsWith('.dict'));
const dictionary = dicts.length ? archive.files.get(dicts[0]) : undefined;
const names = archive.files.has(NAME_MAP_PATH) ? parseSharedNameMap(getFile(archive, NAME_MAP_PATH), dictionary).names : [];
const shared = { names, dictionary };

const param = (block, name) => block.params.find((p) => p.name === name);
const val = (block, name) => { const p = param(block, name); return p ? p.value : undefined; };
const isPair = (v, a, b) => Boolean(v && v.type === 'point2' && Math.abs(v.value[0] - a) < 1e-4 && Math.abs(v.value[1] - b) < 1e-4);
const isSmallRule = (tp) => val(tp, 'isUnit')?.value === false && isPair(val(tp, 'massRange'), 30, 150) && isPair(val(tp, 'velRange'), 120, 700);
function actualWeapons(root) {
  const cw = root.blocks.find((b) => b.name === 'commonWeapons');
  if (!cw) return [];
  return cw.blocks.filter((b) => b.name === 'Weapon' && b.blocks.some((c) => c.name === 'targetPriority'));
}
function ruleSummary(tp) {
  const r = (name) => { const v = val(tp, name); return v ? v.value : null; };
  return { isUnit: r('isUnit'), massRange: r('massRange'), velRange: r('velRange'), groundRangeRange: r('groundRangeRange'), altRange: r('altRange'), distRange: r('distRange'), priority: r('priority') };
}
function rulesOfWeapon(weapon) {
  return weapon.blocks.filter((b) => b.name === 'targetPriority').map(ruleSummary);
}
function weaponsOf(root) {
  const ws = actualWeapons(root);
  if (ws.length === 0) throw new Error('no Weapon with targetPriority');
  return ws.map((w) => ({ blk: String(val(w, 'blk')?.value ?? ''), weapon: w }));
}
function smallRulesFrom(root, label) {
  const found = [];
  for (const { weapon, blk } of weaponsOf(root)) {
    for (const tp of weapon.blocks.filter((b) => b.name === 'targetPriority' && isSmallRule(b))) found.push({ blk, tp });
  }
  if (found.length !== 2) throw new Error(label + ': expected 2 small rules, got ' + found.length);
  return found;
}

const refRoot = decodeBlk(getFile(archive, prefix + refName), shared);
const refSmallFound = smallRulesFrom(refRoot, refName);
const smallTemplates = refSmallFound.map((r) => cloneBlock(r.tp));
const templateSummaries = smallTemplates.map(ruleSummary);
const secondRefRoot = decodeBlk(getFile(archive, prefix + secondRefName), shared);
const secondSmall = smallRulesFrom(secondRefRoot, secondRefName).map((r) => ruleSummary(r.tp));
if (JSON.stringify(secondSmall) !== JSON.stringify(templateSummaries)) throw new Error(refName + ' and ' + secondRefName + ' small rules differ');
const refBefore = weaponsOf(refRoot).map((w) => ({ blk: w.blk, rules: rulesOfWeapon(w.weapon) }));
const secondRefBefore = weaponsOf(secondRefRoot).map((w) => ({ blk: w.blk, rules: rulesOfWeapon(w.weapon) }));
console.log('reference', refName, 'weapon=' + refSmallFound[0].blk, 'smallRules=' + smallTemplates.length);
for (const s of templateSummaries) console.log('  template', JSON.stringify(s));

const plans = [];
for (const name of targetNames) {
  const rel = prefix + name;
  if (!archive.files.has(rel)) throw new Error('missing target archive entry: ' + rel);
  const root = decodeBlk(getFile(archive, rel), shared);
  const ws = weaponsOf(root);
  const weaponPlans = [];
  for (const { weapon, blk } of ws) {
    const before = rulesOfWeapon(weapon);
    if (before.some((r) => r.isUnit === false && Array.isArray(r.massRange) && r.massRange[0] === 30 && r.massRange[1] === 150)) {
      throw new Error(name + ' ' + blk + ' already has 30-150 kg targetPriority; refusing to duplicate');
    }
    for (const tpl of smallTemplates) weapon.blocks.push(cloneBlock(tpl));
    weaponPlans.push({ blk, beforeCount: before.length, afterCount: before.length + smallTemplates.length, before });
  }
  putFile(archive, rel, encodeBlk(root));
  plans.push({ name, weaponPlans });
}

const patchedBytes = writeArchive(archive);
const patchedSha = sha256(patchedBytes);
const check = readArchive(patchedBytes);
const patchedKeys = [...check.files.keys()].sort();
if (patchedKeys.length !== originalKeys.length || patchedKeys.some((k, i) => k !== originalKeys[i])) throw new Error('archive file list changed');
const report = { input: inputPath, originalSha, patchedSha, originalSize: originalBytes.length, patchedSize: patchedBytes.length, reference: { name: refName, weapon: refSmallFound[0].blk, templates: templateSummaries }, targets: [] };
for (const p of plans) {
  const rel = prefix + p.name;
  const root = decodeBlk(getFile(check, rel), shared);
  const wsAfter = weaponsOf(root);
  if (wsAfter.length !== p.weaponPlans.length) throw new Error(p.name + ': weapon count changed');
  const weaponReports = [];
  for (let i = 0; i < wsAfter.length; i++) {
    const wp = p.weaponPlans[i];
    const after = rulesOfWeapon(wsAfter[i].weapon);
    if (wsAfter[i].blk !== wp.blk) throw new Error(p.name + ': weapon order changed');
    if (after.length !== wp.beforeCount + smallTemplates.length) throw new Error(p.name + ': targetPriority count mismatch after=' + after.length);
    if (JSON.stringify(after.slice(0, wp.beforeCount)) !== JSON.stringify(wp.before)) throw new Error(p.name + ': existing rules changed');
    const appended = after.slice(wp.beforeCount);
    if (JSON.stringify(appended) !== JSON.stringify(templateSummaries)) throw new Error(p.name + ': appended rule values mismatch');
    weaponReports.push({ blk: wp.blk, beforeCount: wp.beforeCount, afterCount: after.length, appended });
  }
  report.targets.push({ name: p.name, weapons: weaponReports });
}
const refAfter = weaponsOf(decodeBlk(getFile(check, prefix + refName), shared)).map((w) => ({ blk: w.blk, rules: rulesOfWeapon(w.weapon) }));
const secondRefAfter = weaponsOf(decodeBlk(getFile(check, prefix + secondRefName), shared)).map((w) => ({ blk: w.blk, rules: rulesOfWeapon(w.weapon) }));
if (JSON.stringify(refAfter) !== JSON.stringify(refBefore)) throw new Error('reference file changed');
if (JSON.stringify(secondRefAfter) !== JSON.stringify(secondRefBefore)) throw new Error('second reference file changed');
if (!opts.dryRun) {
  mkdirSync(dirname(outputPath), { recursive: true });
  writeFileSync(outputPath, patchedBytes);
  const diskSha = sha256(readFileSync(outputPath));
  if (diskSha !== patchedSha) throw new Error('written output hash mismatch');
}
console.log(JSON.stringify(report, null, 2));
console.log(opts.dryRun ? 'DRY-RUN PASS' : 'PATCH PASS: ' + outputPath);
