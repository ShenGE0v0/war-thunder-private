#!/usr/bin/env node
/**
 * Combined, rollback-safe patcher for aces.vromfs.bin.
 *
 * Always reads an untouched source archive (typically runtime/backups/aa-small-targets/aces.vromfs.bin.orig)
 * and applies BOTH patches to a separate --output archive (never overwriting --input):
 *   A. Split SAM small-target (30-150 kg) targetPriority rules (exact 2.13 patch).
 *   B. High-intelligence interceptor behavior tree `wtoInterceptorBot` cloned from `seekerBot`
 *      in gamedata/ai/ailist.blk (original `seekerBot` and all 52 other trees remain unchanged).
 *   C. Companion `wtoInterceptorRtbBot` tree (55th tree) handling direct airfield landing
 *      (stock `missionTargetEliminator` pattern: findClosestAirfield -> land), 15 s ground
 *      repair/refuel/rearm, and automatic takeoff/climb until switched back.
 *   D. SEAD / strike behavior tree `wtoSeadBot` (56th tree) prioritizing mission-targeted
 *      enemy air-defence units before falling back to arbitrary ground targets, with full
 *      85-deg high-density missile evasion and takeoff support.
 *
 * Verification is performed on a fresh readArchive + decodeBlk pass of the written bytes.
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
    else if (a === '--help' || a === '-h') {
      console.log('Usage: node scripts/wt-patch-aces-combined.mjs --input <aces.vromfs.bin.orig> [--output <patched.bin>] [--dry-run]');
      process.exit(0);
    } else {
      throw new Error('Unknown argument: ' + a);
    }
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
const originalBytes = readFileSync(inputPath);
const originalSha = sha256(originalBytes);
const archive = readArchive(originalBytes);
const originalKeys = [...archive.files.keys()].sort();
const dicts = originalKeys.filter((k) => k.endsWith('.dict'));
const dictionary = dicts.length ? archive.files.get(dicts[0]) : undefined;
const names = archive.files.has(NAME_MAP_PATH)
  ? parseSharedNameMap(getFile(archive, NAME_MAP_PATH), dictionary).names
  : [];
const shared = { names, dictionary };

// --- Helpers ---
const param = (block, name) => block.params.find((p) => p.name === name);
const val = (block, name) => { const p = param(block, name); return p ? p.value : undefined; };
const setParamValue = (block, name, value) => {
  const existing = param(block, name);
  if (existing) existing.value = value;
  else block.params.push({ name, value });
};
const isPair = (v, a, b) => Boolean(v && v.type === 'point2' && Math.abs(v.value[0] - a) < 1e-4 && Math.abs(v.value[1] - b) < 1e-4);
const isSmallRule = (tp) => val(tp, 'isUnit')?.value === false && isPair(val(tp, 'massRange'), 30, 150) && isPair(val(tp, 'velRange'), 120, 700);

// --- Patch A: 2.13 split SAM small-target (30-150 kg) rules ---
const tankPrefix = 'gamedata/units/tankmodels/';
const refName = 'uk_sky_sabre_launcher.blk';
const secondRefName = 'germ_iris_slm_launcher.blk';
const targetNames = [
  'fr_samp_t_launcher.blk', 'it_samp_t_launcher.blk',
  'jp_type_03_chusam_launcher.blk', 'jp_type_81_tansam_launcher.blk',
  'sw_nasams_launcher.blk', 'us_nasams_launcher.blk',
  'us_sl_amraam_launcher.blk', 'ussr_buk_m3_launcher.blk',
];

function actualWeapons(root) {
  const cw = root.blocks.find((b) => b.name === 'commonWeapons');
  if (!cw) return [];
  return cw.blocks.filter((b) => b.name === 'Weapon' && b.blocks.some((c) => c.name === 'targetPriority'));
}
function ruleSummary(tp) {
  const r = (name) => { const v = val(tp, name); return v ? v.value : null; };
  return {
    isUnit: r('isUnit'), massRange: r('massRange'), velRange: r('velRange'),
    groundRangeRange: r('groundRangeRange'), altRange: r('altRange'), distRange: r('distRange'), priority: r('priority'),
  };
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

const refRoot = decodeBlk(getFile(archive, tankPrefix + refName), shared);
const refSmallFound = smallRulesFrom(refRoot, refName);
const smallTemplates = refSmallFound.map((r) => cloneBlock(r.tp));
const templateSummaries = smallTemplates.map(ruleSummary);
const secondRefRoot = decodeBlk(getFile(archive, tankPrefix + secondRefName), shared);
const secondSmall = smallRulesFrom(secondRefRoot, secondRefName).map((r) => ruleSummary(r.tp));
if (JSON.stringify(secondSmall) !== JSON.stringify(templateSummaries)) {
  throw new Error(refName + ' and ' + secondRefName + ' small rules differ');
}
const refBefore = weaponsOf(refRoot).map((w) => ({ blk: w.blk, rules: rulesOfWeapon(w.weapon) }));
const secondRefBefore = weaponsOf(secondRefRoot).map((w) => ({ blk: w.blk, rules: rulesOfWeapon(w.weapon) }));

const samPlans = [];
for (const name of targetNames) {
  const rel = tankPrefix + name;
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
  samPlans.push({ name, weaponPlans });
}

// --- Patch B: Add `wtoInterceptorBot` to gamedata/ai/ailist.blk ---
const aiListPath = 'gamedata/ai/ailist.blk';
const aiRoot = decodeBlk(getFile(archive, aiListPath), shared);
const aiCountBefore = aiRoot.blocks.length;
const seekerIdx = aiRoot.blocks.findIndex((b) => b.name === 'selector' && val(b, 'name')?.value === 'seekerBot');
if (seekerIdx < 0) throw new Error('ailist.blk missing seekerBot');
if (aiRoot.blocks.some((b) => val(b, 'name')?.value === 'wtoInterceptorBot')) {
  throw new Error('ailist.blk already contains wtoInterceptorBot; refusing to duplicate');
}
const seekerSnapshot = JSON.stringify(aiRoot.blocks[seekerIdx]);

// Verify original railFlight countermeasure node exists as reference.
const railBlock = aiRoot.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'railFlight');
const railCm = railBlock?.blocks.find((b) => b.name === 'parallel')?.blocks.find((b) => b.name === 'reaction' && val(b, 'event')?.value === 'missileLaunch');
if (!railCm || !railCm.blocks.some((b) => b.name === 'releaseCounterMeasures')) {
  throw new Error('ailist.blk missing reference railFlight missileLaunch/releaseCounterMeasures reaction');
}

const wtoTree = cloneBlock(aiRoot.blocks[seekerIdx]);
setParamValue(wtoTree, 'name', { type: 'string', value: 'wtoInterceptorBot' });

// 1) outsideBattleField flyToPos.minAlt: 100.0 -> 2000.0
const outReaction = wtoTree.blocks.find((b) => b.name === 'reaction' && val(b, 'event')?.value === 'outsideBattleField');
const flyToPos = outReaction?.blocks.find((b) => b.name === 'flyToPos');
if (!flyToPos) throw new Error('seekerBot clone missing outsideBattleField/flyToPos');
setParamValue(flyToPos, 'minAlt', { type: 'real', value: 2000.0 });

// 2) Replace inner combat missileLaunch reaction with top-level doMissileEvade (prevents shadowing)
//    so every missileLaunch triggers simultaneous high-density flares/chaffs + high-G break turn
//    for 2.8-3.4 s, then exits cleanly back into fighterAttackFighter.
const par = wtoTree.blocks.find((b) => b.name === 'parallel');
if (!par) throw new Error('seekerBot clone missing parallel');
const makeDenseCm = () => ({
  name: 'releaseCounterMeasures',
  params: [
    { name: 'flaresReleasePeriod', value: { type: 'real', value: 0.12 } },
    { name: 'flaresSerieSize', value: { type: 'int', value: 4 } },
    { name: 'flaresSeriesReleasePeriod', value: { type: 'real', value: 0.7 } },
  ],
  blocks: [],
});
const cmReaction = {
  name: 'reaction',
  params: [{ name: 'event', value: { type: 'string', value: 'missileLaunch' } }],
  blocks: [makeDenseCm()],
};
const missileEvadeReaction = {
  name: 'reaction',
  params: [{ name: 'event', value: { type: 'string', value: 'missileLaunch' } }],
  blocks: [
    {
      name: 'setNodeWithName',
      params: [{ name: 'nodeName', value: { type: 'string', value: 'doMissileEvade' } }],
      blocks: [],
    },
  ],
};
const almostFrontIdx = wtoTree.blocks.findIndex((b) => b.name === 'reaction' && val(b, 'event')?.value === 'almostBeenHitFront');
if (almostFrontIdx < 0) throw new Error('seekerBot clone missing almostBeenHitFront reaction');
wtoTree.blocks.splice(almostFrontIdx + 1, 0, missileEvadeReaction);

const makeTurn = (direction, maxRoll, timeToTurn, extremeElevator) => ({
  name: 'turn',
  params: [
    { name: 'direction', value: { type: 'string', value: direction } },
    { name: 'maxRoll', value: { type: 'real', value: maxRoll } },
    ...(extremeElevator ? [{ name: 'extremeElevator', value: { type: 'bool', value: true } }] : []),
    { name: 'timeToTurn', value: { type: 'real', value: timeToTurn } },
  ],
  blocks: [],
});
// Mute missileLaunch inside doMissileEvade so repeated launches do not reset the turn timer infinitely.
const doMissileEvadeNode = {
  name: 'parallel',
  params: [{ name: 'name', value: { type: 'string', value: 'doMissileEvade' } }],
  blocks: [
    {
      name: 'reaction',
      params: [{ name: 'event', value: { type: 'string', value: 'missileLaunch' } }],
      blocks: [],
    },
    makeDenseCm(),
    {
      name: 'selector',
      params: [{ name: 'selectStrategy', value: { type: 'string', value: 'random' } }],
      blocks: [
        makeTurn('left', 85.0, 2.8, true),
        makeTurn('right', 85.0, 2.8, true),
        makeTurn('left', 85.0, 3.4, true),
        makeTurn('right', 85.0, 3.4, true),
        { name: 'zigzagSplit', params: [], blocks: [] },
        { name: 'roll180Man', params: [], blocks: [] },
        { name: 'waveout', params: [], blocks: [] },
      ],
    },
  ],
};
wtoTree.blocks.push(doMissileEvadeNode);

// Upgrade doFrontalPanic turns: extremeElevator=yes, maxRoll=80.0, duration 1.6-2.2 s.
const frontalPanic = wtoTree.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'doFrontalPanic');
if (!frontalPanic) throw new Error('seekerBot clone missing doFrontalPanic');
for (let i = 0; i < frontalPanic.blocks.length; i++) {
  const ch = frontalPanic.blocks[i];
  if (ch.name !== 'turn') continue;
  const dir = String(val(ch, 'direction')?.value ?? 'right');
  const prevDur = Number(val(ch, 'timeToTurn')?.value ?? 1.3);
  const newDur = prevDur < 1.0 ? 1.6 : 2.2;
  frontalPanic.blocks[i] = makeTurn(dir, 80.0, newDur, true);
}

// Explicitly set avoidCollisions=yes on fighterAttackFighter (allowSpeedCheat stays no).
const findFaf = (node) => {
  if (node.name === 'fighterAttackFighter') return node;
  for (const ch of node.blocks) {
    const got = findFaf(ch);
    if (got) return got;
  }
  return null;
};
const fafNode = findFaf(par);
if (!fafNode) throw new Error('seekerBot clone missing fighterAttackFighter');
setParamValue(fafNode, 'avoidCollisions', { type: 'bool', value: true });

// 3) Replace ifThenElse else-branch (fighterAttackGround) with high-altitude orbitHere
const makeHighOrbit = () => ({
  name: 'orbitHere',
  params: [
    { name: 'speed', value: { type: 'real', value: 300.0 } },
    { name: 'rollFactor', value: { type: 'real', value: 0.2 } },
    { name: 'alt', value: { type: 'real', value: 3800.0 } },
    { name: 'maxTime', value: { type: 'real', value: 10.0 } },
  ],
  blocks: [],
});
const ite = par.blocks.find((b) => b.name === 'ifThenElse');
if (!ite) throw new Error('seekerBot clone missing parallel/ifThenElse');
const groundBranchIdx = ite.blocks.findIndex((b) => b.name === 'fighterAttackGround');
if (groundBranchIdx < 0) throw new Error('seekerBot clone missing ifThenElse/fighterAttackGround');
ite.blocks[groundBranchIdx] = makeHighOrbit();

// 4) Update outer fallback orbitHere
const outerOrbitIdx = wtoTree.blocks.findIndex((b) => b.name === 'orbitHere');
if (outerOrbitIdx < 0) throw new Error('seekerBot clone missing outer orbitHere');
wtoTree.blocks[outerOrbitIdx] = makeHighOrbit();

aiRoot.blocks.push(wtoTree);

// --- Patch C: Add `wtoInterceptorRtbBot` (55th tree) for AAM-empty RTB/rearm/relaunch ---
if (aiRoot.blocks.some((b) => val(b, 'name')?.value === 'wtoInterceptorRtbBot')) {
  throw new Error('ailist.blk already contains wtoInterceptorRtbBot; refusing to duplicate');
}
const findReaction = (tree, evt) => tree.blocks.find((b) => b.name === 'reaction' && val(b, 'event')?.value === evt);
const muteReaction = (evt) => ({
  name: 'reaction',
  params: [{ name: 'event', value: { type: 'string', value: evt } }],
  blocks: [],
});
const makeStayAtAlt = (alt) => ({
  name: 'stayAtAlt',
  params: [{ name: 'alt', value: { type: 'real', value: alt } }],
  blocks: [],
});
const makeStayAtSpeed = (mode) => ({
  name: 'stayAtSpeed',
  params: [{ name: 'speedMode', value: { type: 'string', value: mode } }],
  blocks: [],
});
const makeRtbOrbit = () => ({
  name: 'orbitHere',
  params: [
    { name: 'speed', value: { type: 'real', value: 300.0 } },
    { name: 'rollFactor', value: { type: 'real', value: 0.2 } },
    { name: 'alt', value: { type: 'real', value: 2600.0 } },
    { name: 'maxTime', value: { type: 'real', value: 10.0 } },
  ],
  blocks: [],
});

const rtbGroundReaction = cloneBlock(findReaction(wtoTree, 'groundAhead'));
const rtbCollisionReaction = cloneBlock(findReaction(wtoTree, 'collisionAhead'));
const rtbOutsideReaction = cloneBlock(findReaction(wtoTree, 'outsideBattleField'));
const rtbAlmostHit = cloneBlock(findReaction(wtoTree, 'almostBeenHit'));
const rtbAlmostHitFront = cloneBlock(findReaction(wtoTree, 'almostBeenHitFront'));
const rtbDoPanic = cloneBlock(wtoTree.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'doPanic'));
const rtbDoFrontalPanic = cloneBlock(wtoTree.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'doFrontalPanic'));

// Stock missionTargetEliminator landing branch: mute divert/flee reactions, find an airfield
// and let the stock `land` node fly its own approach/descent. No findForLanding and no manual
// findApproachPos/flyToPos prelude: the binary shows findForLanding only selects the approach
// point after the airfield is chosen and never widens the airfield filter, while the manual
// prelude is an extra failure point (RTB fell through to orbitHere without landing).
const makeRtbLandBranch = (onlyFriendly) => ({
  name: 'sequencer',
  params: [],
  blocks: [
    muteReaction('groundAhead'),
    muteReaction('collisionAhead'),
    muteReaction('outsideBattleField'),
    muteReaction('almostBeenHit'),
    muteReaction('almostBeenHitFront'),
    {
      name: 'findClosestAirfield',
      params: [
        { name: 'onlyFriendly', value: { type: 'bool', value: onlyFriendly } },
        { name: 'onlyMissionTargets', value: { type: 'bool', value: false } },
        { name: 'radius', value: { type: 'real', value: 100000.0 } },
      ],
      blocks: [],
    },
    { name: 'land', params: [], blocks: [] },
    { name: 'afterLanding', params: [], blocks: [] },
    { name: 'delay', params: [{ name: 'time', value: { type: 'real', value: 15.0 } }], blocks: [] },
    {
      name: 'restore',
      params: [
        { name: 'repair', value: { type: 'bool', value: true } },
        { name: 'refuel', value: { type: 'bool', value: true } },
        { name: 'rearm', value: { type: 'bool', value: true } },
      ],
      blocks: [],
    },
    { name: 'recalculateTree', params: [], blocks: [] },
  ],
});

const wtoRtbTree = {
  name: 'selector',
  params: [
    { name: 'name', value: { type: 'string', value: 'wtoInterceptorRtbBot' } },
    { name: 'selectStrategy', value: { type: 'string', value: 'ordered' } },
  ],
  blocks: [
    rtbGroundReaction,
    rtbCollisionReaction,
    rtbOutsideReaction,
    {
      name: 'reaction',
      params: [{ name: 'event', value: { type: 'string', value: 'missileLaunch' } }],
      blocks: [makeDenseCm()],
    },
    {
      name: 'selector',
      params: [
        { name: 'selectStrategy', value: { type: 'string', value: 'ordered' } },
        { name: 'name', value: { type: 'string', value: 'taxi_and_takeoff' } },
      ],
      blocks: [
        muteReaction('groundAhead'),
        muteReaction('collisionAhead'),
        muteReaction('outsideBattleField'),
        muteReaction('almostBeenHit'),
        muteReaction('almostBeenHitFront'),
        {
          name: 'sequencer',
          params: [],
          blocks: [
            { name: 'isOnAirfield', params: [], blocks: [] },
            {
              name: 'findClosestAirfield',
              params: [
                { name: 'onlyFriendly', value: { type: 'bool', value: true } },
                { name: 'onlyMissionTargets', value: { type: 'bool', value: false } },
              ],
              blocks: [],
            },
            { name: 'waitForAirfieldClearance', params: [], blocks: [] },
            { name: 'taxiOnAirfield', params: [], blocks: [] },
            { name: 'takeoff', params: [], blocks: [] },
            {
              name: 'parallel',
              params: [],
              blocks: [makeStayAtAlt(2200.0), makeStayAtSpeed('boostOn')],
            },
          ],
        },
        { name: 'waitOnLand', params: [], blocks: [] },
      ],
    },
    rtbAlmostHit,
    rtbAlmostHitFront,
    {
      name: 'selector',
      params: [
        { name: 'name', value: { type: 'string', value: 'rtb_and_rearm' } },
        { name: 'selectStrategy', value: { type: 'string', value: 'ordered' } },
      ],
      blocks: [makeRtbLandBranch(true), makeRtbLandBranch(false)],
    },
    makeRtbOrbit(),
    rtbDoPanic,
    rtbDoFrontalPanic,
  ],
};
aiRoot.blocks.push(wtoRtbTree);

// --- Patch D: Add `wtoSeadBot` (56th tree) for SEAD / ground-attack waves ---
if (aiRoot.blocks.some((b) => val(b, 'name')?.value === 'wtoSeadBot')) {
  throw new Error('ailist.blk already contains wtoSeadBot; refusing to duplicate');
}
const makeSeadOutsideReaction = () => {
  const r = cloneBlock(findReaction(wtoTree, 'outsideBattleField'));
  const ftp = r.blocks.find((b) => b.name === 'flyToPos');
  if (!ftp) throw new Error('outsideBattleField missing flyToPos');
  setParamValue(ftp, 'minAlt', { type: 'real', value: 1500.0 });
  return r;
};
const makeSeadTaxiAndTakeoff = () => ({
  name: 'selector',
  params: [
    { name: 'selectStrategy', value: { type: 'string', value: 'ordered' } },
    { name: 'name', value: { type: 'string', value: 'taxi_and_takeoff' } },
  ],
  blocks: [
    muteReaction('groundAhead'),
    muteReaction('collisionAhead'),
    muteReaction('outsideBattleField'),
    muteReaction('almostBeenHit'),
    muteReaction('almostBeenHitFront'),
    {
      name: 'sequencer',
      params: [],
      blocks: [
        { name: 'isOnAirfield', params: [], blocks: [] },
        {
          name: 'findClosestAirfield',
          params: [
            { name: 'onlyFriendly', value: { type: 'bool', value: true } },
            { name: 'onlyMissionTargets', value: { type: 'bool', value: false } },
          ],
          blocks: [],
        },
        { name: 'waitForAirfieldClearance', params: [], blocks: [] },
        { name: 'taxiOnAirfield', params: [], blocks: [] },
        { name: 'takeoff', params: [], blocks: [] },
      ],
    },
    { name: 'waitOnLand', params: [], blocks: [] },
  ],
});
const makeSeadAttackBranch = (onlyMissionTargets) => ({
  name: 'sequencer',
  params: [],
  blocks: [
    {
      name: 'findUnit',
      params: [
        { name: 'searchForAir', value: { type: 'bool', value: false } },
        { name: 'searchForGround', value: { type: 'bool', value: true } },
        { name: 'onlyMissionTargets', value: { type: 'bool', value: onlyMissionTargets } },
        { name: 'radius', value: { type: 'real', value: 100000.0 } },
      ],
      blocks: [],
    },
    {
      name: 'selector',
      params: [{ name: 'selectStrategy', value: { type: 'string', value: 'ordered' } }],
      blocks: [
        {
          name: 'fighterAttackGround',
          params: [
            { name: 'instantAttack', value: { type: 'bool', value: true } },
            { name: 'fireMode', value: { type: 'string', value: 'salvo' } },
          ],
          blocks: [],
        },
        {
          name: 'bombTarget',
          params: [
            { name: 'instantAttack', value: { type: 'bool', value: true } },
            { name: 'fireMode', value: { type: 'string', value: 'salvo' } },
            { name: 'carpetBombing', value: { type: 'bool', value: false } },
          ],
          blocks: [],
        },
      ],
    },
  ],
});
const makeSeadOrbit = () => ({
  name: 'orbitHere',
  params: [
    { name: 'speed', value: { type: 'real', value: 280.0 } },
    { name: 'rollFactor', value: { type: 'real', value: 0.2 } },
    { name: 'alt', value: { type: 'real', value: 2500.0 } },
    { name: 'maxTime', value: { type: 'real', value: 10.0 } },
  ],
  blocks: [],
});
const wtoSeadTree = {
  name: 'selector',
  params: [
    { name: 'name', value: { type: 'string', value: 'wtoSeadBot' } },
    { name: 'selectStrategy', value: { type: 'string', value: 'ordered' } },
  ],
  blocks: [
    cloneBlock(findReaction(wtoTree, 'groundAhead')),
    cloneBlock(findReaction(wtoTree, 'collisionAhead')),
    makeSeadOutsideReaction(),
    makeSeadTaxiAndTakeoff(),
    cloneBlock(findReaction(wtoTree, 'almostBeenHit')),
    cloneBlock(findReaction(wtoTree, 'almostBeenHitFront')),
    cloneBlock(missileEvadeReaction),
    {
      name: 'selector',
      params: [{ name: 'selectStrategy', value: { type: 'string', value: 'ordered' } }],
      blocks: [
        makeSeadAttackBranch(true),
        makeSeadAttackBranch(false),
      ],
    },
    makeSeadOrbit(),
    cloneBlock(doMissileEvadeNode),
    cloneBlock(wtoTree.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'doPanic')),
    cloneBlock(wtoTree.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'doFrontalPanic')),
  ],
};
aiRoot.blocks.push(wtoSeadTree);

putFile(archive, aiListPath, encodeBlk(aiRoot));

// --- Patch E: WTO top-tier mixed air-to-air presets (latest ARH + latest IR) ---
// For each top-tier fighter: keep 2 infrared dogfight missiles and put the latest active-radar
// missile on every remaining ARH-capable mount (no 8-missile cap; heavy fighters carry more).
// Prefer IR-only slots so no ARH mount is sacrificed; when every IR slot overlaps an ARH slot,
// replace the cheapest ARH mounts first.
const WtoMixTargets = [
  ['ef_2000_fgr4', 'typhoon_fgr4_aim_120c', 'typhoon_fgr4_uk_aim132_asraam_x2'],
  ['ef_2000_typhoon_aesa', 'ef_2000_aesa_aim_120c', 'ef_2000_typhoon_aesa_uk_aim132_asraam_x2'],
  ['f_35a_raaf', 'f_35a_aim_120d_beast_mode', 'f_35a_aim_9x'],
  ['fa_18f_block_2_raaf', 'fa_18f_block_2_raaf_aim_120d', 'fa_18f_block_2_raaf_aim_9x_2'],
  ['f_16a_block_72v_china', 'f_16a_block_72v_china_aim_120d', 'f_16a_block_72v_china_aim_9m'],
  ['j_10c', 'j_10c_pl12a', 'j_10c_pl10'],
  ['j_15t', 'j_15t_pl12a', 'j_15t_pl10'],
  ['j_16', 'j_16_pl12a', 'j_16_pl10'],
  ['j_35', 'j_35_pl12a_beast_mode', 'j_35_pl10'],
  ['f_35a_netherlands', 'f_35a_aim_120d_beast_mode', 'f_35a_aim_9x'],
  ['rafale_c_f3', 'rafale_c_f3_mica_em', 'rafale_c_f3_mica_ir'],
  ['rafale_m_f3r', 'rafale_c_f3_mica_em', 'rafale_c_f3_mica_ir'],
  ['ef_2000_aesa', 'ef_2000_aesa_aim_120c', 'ef_2000_aesa_de_aim2000_iris_t_x2'],
  ['ef_2000_block_10', 'ef_2000_block_10_aim_120c', 'ef_2000_block_10_de_aim2000_iris_t_x2'],
  ['f_35a_germany', 'f_35a_aim_120d_beast_mode', 'f_35a_aim_9x'],
  ['f_35i_adir', 'f_35a_aim_120d_beast_mode', 'f_35a_aim_9x'],
  ['rafale_eg_greece', 'rafale_c_f3_mica_em', 'rafale_c_f3_mica_ir'],
  ['ef_2000a', 'f_2000a_aim_120c', 'f_2000a_de_aim2000_iris_t_x2'],
  ['ef_2000a_aesa', 'ef_2000_aesa_aim_120c', 'ef_2000_aesa_de_aim2000_iris_t_x2'],
  ['f_35a_italy', 'f_35a_aim_120d_beast_mode', 'f_35a_aim_9x'],
  ['f_35a_japan', 'f_35a_aim_120d_beast_mode', 'f_35a_aim_9x'],
  ['su_30mkm', 'su_30mkm_r77', 'su_30mkm_rvv_md2'],
  ['f_35a_finland', 'f_35a_aim_120d_beast_mode', 'f_35a_aim_9x'],
  ['saab_jas39e', 'saab_jas39e_rockets_aim_120c', 'saab_jas39e_rockets_rb_98'],
  ['f_15c_golden_eagle', 'f_15c_golden_eagle_aim_120d_tank', 'f_15c_golden_eagle_aim_9x'],
  ['f_16c_block_52_aesa', 'f_16c_block_52_aesa_aim_120d', 'f_16c_block_52_aesa_aim_9m'],
  ['f_35a', 'f_35a_aim_120d_beast_mode', 'f_35a_aim_9x'],
  ['fa_18e_block_2', 'fa_18e_block_2_aim_120d', 'fa_18e_block_2_aim_9x_2'],
  ['mig_35', 'mig_35_6x_r77', 'mig_35_8x_r74m'],
  ['su_30sm', 'su_30sm_r77', 'su_30sm_r74m2'],
  ['su_30sm2', 'su_30sm2_r77', 'su_30sm2_r74m2'],
  ['su_35s', 'su_35s_r77', 'su_35s_r74m2'],
];
const WTO_MIX_SUFFIX = '_wto_top_mix';
const WTO_MIX_IR_TARGET = 2;
const wtoMixCount = (presetName) => {
  const m = /(?:^|_)x(\d+)(?:_|$)/.exec(presetName);
  return m ? Number(m[1]) : 1;
};
const wtoMixModelPath = (vehicle) => `gamedata/flightmodels/${vehicle}.blk`;
const wtoMixSlots = (modelRoot) => {
  const slots = new Map();
  const ws = modelRoot.blocks.find((b) => b.name === 'WeaponSlots');
  for (const slot of ws?.blocks ?? []) {
    if (slot.name !== 'WeaponSlot') continue;
    const index = val(slot, 'index')?.value;
    if (typeof index !== 'number') continue;
    const names = new Set();
    for (const mount of slot.blocks) {
      const n = val(mount, 'name')?.value;
      if (typeof n === 'string') names.add(n);
    }
    slots.set(index, names);
  }
  return slots;
};
const wtoMixPresetDef = (modelRoot, presetName) => {
  const presets = modelRoot.blocks.find((b) => b.name === 'weapon_presets');
  if (!presets) throw new Error('model has no weapon_presets');
  return presets.blocks.find((b) => b.name === 'preset' && val(b, 'name')?.value === presetName);
};
const wtoMixEntries = (presetPath) => {
  const root = decodeBlk(getFile(archive, presetPath), shared);
  return root.blocks
    .filter((b) => b.name === 'Weapon')
    .map((b) => {
      const slot = Number(val(b, 'slot')?.value);
      const preset = String(val(b, 'preset')?.value ?? '');
      return { slot, preset, count: wtoMixCount(preset) };
    })
    // Drop external fuel tanks carried by a stock preset; the mixed preset carries only missiles.
    .filter((e) => !/^fueltank/i.test(e.preset));
};
const wtoMixChoose = (arhEntries, irEntries, irTarget) => {
  const arhBySlot = new Map(arhEntries.map((e) => [e.slot, e]));
  let bestIr = null;
  let bestScore = null;
  const n = irEntries.length;
  for (let mask = 1; mask < (1 << n); mask++) {
    const chosen = [];
    let irCount = 0;
    for (let i = 0; i < n; i++) if (mask & (1 << i)) { chosen.push(irEntries[i]); irCount += irEntries[i].count; }
    if (irCount !== irTarget) continue;
    const replaced = chosen.filter((e) => arhBySlot.has(e.slot));
    const arhLoss = replaced.reduce((s, e) => s + arhBySlot.get(e.slot).count, 0);
    const score = replaced.length * 1e6 + arhLoss * 1e4 + chosen.length * 100 + chosen.reduce((s, e) => s + e.slot, 0);
    if (bestScore === null || score < bestScore) { bestScore = score; bestIr = chosen; }
  }
  if (bestIr === null) throw new Error(`cannot select ${irTarget} IR missiles from ${n} mounts`);
  const irSlots = new Set(bestIr.map((e) => e.slot));
  const arhChosen = arhEntries.filter((e) => !irSlots.has(e.slot));
  return {
    arhChosen,
    irChosen: bestIr,
    arhTotal: arhChosen.reduce((s, e) => s + e.count, 0),
    irTotal: bestIr.reduce((s, e) => s + e.count, 0),
  };
};
const wtoMixPlans = [];
const wtoMixPayloadPaths = [];
for (const [vehicle, arhPreset, irPreset] of WtoMixTargets) {
  const modelPath = wtoMixModelPath(vehicle);
  if (!archive.files.has(modelPath)) throw new Error('missing flight model: ' + modelPath);
  const modelRoot = decodeBlk(getFile(archive, modelPath), shared);
  const arhDef = wtoMixPresetDef(modelRoot, arhPreset);
  const irDef = wtoMixPresetDef(modelRoot, irPreset);
  if (!arhDef || !irDef) throw new Error(`${vehicle}: source preset missing (${arhPreset} / ${irPreset})`);
  const arhPath = String(val(arhDef, 'blk')?.value ?? '').toLowerCase();
  const irPath = String(val(irDef, 'blk')?.value ?? '').toLowerCase();
  if (!archive.files.has(arhPath) || !archive.files.has(irPath)) throw new Error(`${vehicle}: payload blk missing`);
  const mounts = wtoMixSlots(modelRoot);
  const arhEntries = wtoMixEntries(arhPath);
  const irEntries = wtoMixEntries(irPath);
  for (const e of [...arhEntries, ...irEntries]) {
    if (!mounts.get(e.slot)?.has(e.preset)) throw new Error(`${vehicle}: mount ${e.slot}:${e.preset} not in WeaponSlots`);
  }
  const chosen = wtoMixChoose(arhEntries, irEntries, WTO_MIX_IR_TARGET);
  const mixed = [...chosen.arhChosen, ...chosen.irChosen].sort((a, b) => a.slot - b.slot);
  if (new Set(mixed.map((e) => e.slot)).size !== mixed.length) throw new Error(`${vehicle}: duplicate slot in mix`);
  const mixName = vehicle + WTO_MIX_SUFFIX;
  const mixBlk = `gamedata/flightmodels/weaponpresets/${mixName}.blk`;
  const payloadRoot = {
    name: '',
    params: [],
    blocks: mixed.map((e) => ({
      name: 'Weapon',
      params: [
        { name: 'slot', value: { type: 'int', value: e.slot } },
        { name: 'preset', value: { type: 'string', value: e.preset } },
      ],
      blocks: [],
    })),
  };
  putFile(archive, mixBlk, encodeBlk(payloadRoot));
  wtoMixPayloadPaths.push(mixBlk);
  const presets = modelRoot.blocks.find((b) => b.name === 'weapon_presets');
  if (presets.blocks.some((b) => b.name === 'preset' && val(b, 'name')?.value === mixName)) {
    throw new Error(`${vehicle}: preset ${mixName} already exists`);
  }
  presets.blocks.push({
    name: 'preset',
    params: [
      { name: 'name', value: { type: 'string', value: mixName } },
      { name: 'blk', value: { type: 'string', value: mixBlk } },
    ],
    blocks: [],
  });
  putFile(archive, modelPath, encodeBlk(modelRoot));
  wtoMixPlans.push({
    vehicle, modelPath, mixName, mixBlk, arhPreset, irPreset,
    arhTotal: chosen.arhTotal, irTotal: chosen.irTotal,
    slots: mixed.map((e) => `${e.slot}:${e.preset}`),
  });
}

// --- Rebuild and full read-back verification ---
const patchedBytes = writeArchive(archive);
const patchedSha = sha256(patchedBytes);

const checkArchive = readArchive(patchedBytes);
const patchedKeys = [...checkArchive.files.keys()].sort();
const expectedKeys = [...originalKeys, ...wtoMixPayloadPaths].sort();
if (patchedKeys.length !== expectedKeys.length || patchedKeys.some((k, i) => k !== expectedKeys[i])) {
  throw new Error('archive file list changed unexpectedly');
}

// Verify Patch A
const samReports = [];
for (const p of samPlans) {
  const rel = tankPrefix + p.name;
  const root = decodeBlk(getFile(checkArchive, rel), shared);
  const wsAfter = weaponsOf(root);
  if (wsAfter.length !== p.weaponPlans.length) throw new Error(p.name + ': weapon count changed');
  const weaponReports = [];
  for (let i = 0; i < wsAfter.length; i++) {
    const wp = p.weaponPlans[i];
    const after = rulesOfWeapon(wsAfter[i].weapon);
    if (wsAfter[i].blk !== wp.blk) throw new Error(p.name + ': weapon order changed');
    if (after.length !== wp.beforeCount + smallTemplates.length) throw new Error(p.name + ': targetPriority count mismatch');
    if (JSON.stringify(after.slice(0, wp.beforeCount)) !== JSON.stringify(wp.before)) throw new Error(p.name + ': existing rules changed');
    const appended = after.slice(wp.beforeCount);
    if (JSON.stringify(appended) !== JSON.stringify(templateSummaries)) throw new Error(p.name + ': appended rule values mismatch');
    weaponReports.push({ blk: wp.blk, beforeCount: wp.beforeCount, afterCount: after.length });
  }
  samReports.push({ name: p.name, weapons: weaponReports });
}
const refAfter = weaponsOf(decodeBlk(getFile(checkArchive, tankPrefix + refName), shared)).map((w) => ({ blk: w.blk, rules: rulesOfWeapon(w.weapon) }));
const secondRefAfter = weaponsOf(decodeBlk(getFile(checkArchive, tankPrefix + secondRefName), shared)).map((w) => ({ blk: w.blk, rules: rulesOfWeapon(w.weapon) }));
if (JSON.stringify(refAfter) !== JSON.stringify(refBefore)) throw new Error('reference file changed');
if (JSON.stringify(secondRefAfter) !== JSON.stringify(secondRefBefore)) throw new Error('second reference file changed');

// Verify Patch B, C & D
const aiCheck = decodeBlk(getFile(checkArchive, aiListPath), shared);
if (aiCheck.blocks.length !== aiCountBefore + 3) {
  throw new Error(`ailist.blk top-level block count mismatch: expected ${aiCountBefore + 3}, got ${aiCheck.blocks.length}`);
}
const seekerAfter = aiCheck.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'seekerBot');
if (JSON.stringify(seekerAfter) !== seekerSnapshot) {
  throw new Error('original seekerBot was modified');
}
const wtoCheck = aiCheck.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'wtoInterceptorBot');
if (!wtoCheck) throw new Error('wtoInterceptorBot missing after round-trip');
const wtoJson = JSON.stringify(wtoCheck);
const wtoPar = wtoCheck.blocks.find((b) => b.name === 'parallel' && !val(b, 'name'));
const wtoEvade = wtoCheck.blocks.find((b) => b.name === 'parallel' && val(b, 'name')?.value === 'doMissileEvade');
const wtoEvadeCm = wtoEvade?.blocks.find((b) => b.name === 'releaseCounterMeasures');
const wtoEvadeSel = wtoEvade?.blocks.find((b) => b.name === 'selector');
const wtoFront = wtoCheck.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'doFrontalPanic');
const wtoFaf = wtoPar ? findFaf(wtoPar) : null;
const wtoTopMslReact = wtoCheck.blocks.find((b) => b.name === 'reaction' && val(b, 'event')?.value === 'missileLaunch');
const checks = {
  hasUpdateTarget200km: Boolean(wtoPar?.blocks.find((b) => b.name === 'updateTarget' && val(b, 'radius')?.value === 200000)),
  hasFighterAttackFighter: Boolean(wtoFaf),
  fafAvoidCollisions: val(wtoFaf, 'avoidCollisions')?.value === true,
  fafNoSpeedCheat: val(wtoFaf, 'allowSpeedCheat')?.value === false,
  noShadowingMissileLaunchInCombat: !wtoPar?.blocks.some((b) => b.name === 'reaction' && val(b, 'event')?.value === 'missileLaunch'),
  hasTopMissileEvadeReaction: val(wtoTopMslReact?.blocks.find((b) => b.name === 'setNodeWithName'), 'nodeName')?.value === 'doMissileEvade',
  hasDoMissileEvade: Boolean(wtoEvade && wtoEvadeSel && wtoEvade.blocks.some((b) => b.name === 'reaction' && val(b, 'event')?.value === 'missileLaunch' && b.blocks.length === 0)),
  evadeDenseCm: Boolean(wtoEvadeCm && Math.abs(Number(val(wtoEvadeCm, 'flaresReleasePeriod')?.value) - 0.12) < 1e-4 && val(wtoEvadeCm, 'flaresSerieSize')?.value === 4 && Math.abs(Number(val(wtoEvadeCm, 'flaresSeriesReleasePeriod')?.value) - 0.7) < 1e-4),
  evadeBreakTurns85: Boolean(wtoEvadeSel?.blocks.filter((b) => b.name === 'turn' && val(b, 'maxRoll')?.value === 85 && val(b, 'extremeElevator')?.value === true).length === 4),
  hasDoPanic: Boolean(wtoCheck.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'doPanic')),
  hasDoFrontalPanic: Boolean(wtoFront),
  frontalPanicUpgraded80: Boolean(wtoFront?.blocks.filter((b) => b.name === 'turn').every((b) => val(b, 'maxRoll')?.value === 80 && val(b, 'extremeElevator')?.value === true && Number(val(b, 'timeToTurn')?.value) >= 1.5)),
  hasMissileLaunch: wtoJson.includes('"missileLaunch"'),
  hasReleaseCounterMeasures: wtoJson.includes('"releaseCounterMeasures"'),
  hasOrbitAlt3800: Boolean(wtoCheck.blocks.find((b) => b.name === 'orbitHere' && val(b, 'alt')?.value === 3800)),
  noFighterAttackGround: !wtoJson.includes('"fighterAttackGround"'),
  outsideMinAlt2000: val(wtoCheck.blocks.find((b) => b.name === 'reaction' && val(b, 'event')?.value === 'outsideBattleField')?.blocks.find((b) => b.name === 'flyToPos'), 'minAlt')?.value === 2000,
  seekerBotUnchanged: true,
};
for (const [k, ok] of Object.entries(checks)) {
  if (!ok) throw new Error(`wtoInterceptorBot verification failed: ${k}`);
}

const rtbCheck = aiCheck.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'wtoInterceptorRtbBot');
if (!rtbCheck) throw new Error('wtoInterceptorRtbBot missing after round-trip');
const rtbTaxi = rtbCheck.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'taxi_and_takeoff');
const rtbTaxiSeq = rtbTaxi?.blocks.find((b) => b.name === 'sequencer');
const rtbBranch = rtbCheck.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'rtb_and_rearm');
const rtbLandBranches = rtbBranch?.blocks.filter((b) => b.name === 'sequencer') ?? [];
const rtbBranchFind = (br) => br.blocks.find((b) => b.name === 'findClosestAirfield');
const rtbBranchRestore = (br) => br.blocks.find((b) => b.name === 'restore');
const rtbBranchDelay = (br) => br.blocks.find((b) => b.name === 'delay');
const rtbDirectLandOrder = (br) => {
  const names = br.blocks.map((b) => b.name);
  const landIdx = names.indexOf('land');
  const afterIdx = names.indexOf('afterLanding');
  const delayIdx = names.indexOf('delay');
  const restoreIdx = names.indexOf('restore');
  const recalcIdx = names.indexOf('recalculateTree');
  return landIdx >= 0 && afterIdx > landIdx && delayIdx > afterIdx && restoreIdx > delayIdx && recalcIdx > restoreIdx;
};
const rtbFriendlyFind = rtbLandBranches[0] ? rtbBranchFind(rtbLandBranches[0]) : undefined;
const rtbAnyFind = rtbLandBranches[1] ? rtbBranchFind(rtbLandBranches[1]) : undefined;
const rtbNoFindForLanding = (br) => {
  const f = br ? rtbBranchFind(br) : undefined;
  return Boolean(f && !param(f, 'findForLanding'));
};
const rtbJson = JSON.stringify(rtbCheck);
const rtbChecks = {
  hasTaxiAndTakeoff: Boolean(rtbTaxi && rtbTaxiSeq),
  hasIsOnAirfield: Boolean(rtbTaxiSeq?.blocks.some((b) => b.name === 'isOnAirfield')),
  hasTaxiOnAirfield: Boolean(rtbTaxiSeq?.blocks.some((b) => b.name === 'taxiOnAirfield')),
  hasTakeoff: Boolean(rtbTaxiSeq?.blocks.some((b) => b.name === 'takeoff')),
  hasStayAtAlt: Boolean(rtbTaxiSeq?.blocks.find((b) => b.name === 'parallel')?.blocks.some((b) => b.name === 'stayAtAlt' && val(b, 'alt')?.value === 2200)),
  hasStayAtSpeed: Boolean(rtbTaxiSeq?.blocks.find((b) => b.name === 'parallel')?.blocks.some((b) => b.name === 'stayAtSpeed')),
  hasWaitOnLand: Boolean(rtbTaxi?.blocks.some((b) => b.name === 'waitOnLand')),
  hasDirectLandSelector: Boolean(rtbBranch && val(rtbBranch, 'selectStrategy')?.value === 'ordered' && rtbLandBranches.length === 2),
  hasFriendlyAirfieldBranch: Boolean(rtbFriendlyFind && val(rtbFriendlyFind, 'onlyFriendly')?.value === true && val(rtbFriendlyFind, 'onlyMissionTargets')?.value === false && val(rtbFriendlyFind, 'radius')?.value === 100000),
  hasAnyAirfieldFallback: Boolean(rtbAnyFind && val(rtbAnyFind, 'onlyFriendly')?.value === false && val(rtbAnyFind, 'onlyMissionTargets')?.value === false && val(rtbAnyFind, 'radius')?.value === 100000),
  noFindForLanding: rtbLandBranches.length === 2 && rtbLandBranches.every((br) => rtbNoFindForLanding(br)),
  noManualApproachPrelude: !rtbJson.includes('"findApproachPos"'),
  bothBranchesDirectLand: rtbLandBranches.length === 2 && rtbLandBranches.every((br) => rtbDirectLandOrder(br)),
  bothBranchesMuteDiverts: rtbLandBranches.length === 2 && rtbLandBranches.every((br) => ['groundAhead', 'collisionAhead', 'outsideBattleField', 'almostBeenHit', 'almostBeenHitFront'].every((evt) => br.blocks.some((b) => b.name === 'reaction' && val(b, 'event')?.value === evt && b.blocks.length === 0))),
  hasMissileLaunchCm: rtbJson.includes('"missileLaunch"') && rtbJson.includes('"releaseCounterMeasures"'),
  hasLand: rtbLandBranches.length === 2 && rtbLandBranches.every((br) => br.blocks.filter((b) => b.name === 'land').length === 1),
  hasAfterLanding: rtbLandBranches.length === 2 && rtbLandBranches.every((br) => br.blocks.some((b) => b.name === 'afterLanding')),
  hasDelay15: rtbLandBranches.length === 2 && rtbLandBranches.every((br) => val(rtbBranchDelay(br), 'time')?.value === 15),
  hasRestoreAll: rtbLandBranches.length === 2 && rtbLandBranches.every((br) => {
    const r = rtbBranchRestore(br);
    return Boolean(r && val(r, 'repair')?.value === true && val(r, 'refuel')?.value === true && val(r, 'rearm')?.value === true);
  }),
  hasRecalculateTree: rtbLandBranches.length === 2 && rtbLandBranches.every((br) => br.blocks.some((b) => b.name === 'recalculateTree')),
  hasOrbit2600Fallback: Boolean(rtbCheck.blocks.find((b) => b.name === 'orbitHere' && val(b, 'alt')?.value === 2600)),
  hasDoPanic: Boolean(rtbCheck.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'doPanic')),
  hasDoFrontalPanic: Boolean(rtbCheck.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'doFrontalPanic')),
};
for (const [k, ok] of Object.entries(rtbChecks)) {
  if (!ok) throw new Error(`wtoInterceptorRtbBot verification failed: ${k}`);
}

const seadCheck = aiCheck.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'wtoSeadBot');
if (!seadCheck) throw new Error('wtoSeadBot missing after round-trip');
const seadSel = seadCheck.blocks.find((b) => b.name === 'selector' && !val(b, 'name'));
const seadBranches = seadSel?.blocks.filter((b) => b.name === 'sequencer') ?? [];
const seadPrimaryFind = seadBranches[0]?.blocks.find((b) => b.name === 'findUnit');
const seadFallbackFind = seadBranches[1]?.blocks.find((b) => b.name === 'findUnit');
const seadEvade = seadCheck.blocks.find((b) => b.name === 'parallel' && val(b, 'name')?.value === 'doMissileEvade');
const seadTopMslReact = seadCheck.blocks.find((b) => b.name === 'reaction' && val(b, 'event')?.value === 'missileLaunch');
const seadJson = JSON.stringify(seadCheck);
const seadChecks = {
  outsideMinAlt1500: val(seadCheck.blocks.find((b) => b.name === 'reaction' && val(b, 'event')?.value === 'outsideBattleField')?.blocks.find((b) => b.name === 'flyToPos'), 'minAlt')?.value === 1500,
  hasTaxiAndTakeoff: Boolean(seadCheck.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'taxi_and_takeoff')),
  hasTopMissileEvadeReaction: val(seadTopMslReact?.blocks.find((b) => b.name === 'setNodeWithName'), 'nodeName')?.value === 'doMissileEvade',
  hasDoMissileEvade: Boolean(seadEvade && seadEvade.blocks.some((b) => b.name === 'releaseCounterMeasures')),
  hasMissionTargetFirst: Boolean(seadPrimaryFind && val(seadPrimaryFind, 'searchForGround')?.value === true && val(seadPrimaryFind, 'searchForAir')?.value === false && val(seadPrimaryFind, 'onlyMissionTargets')?.value === true && val(seadPrimaryFind, 'radius')?.value === 100000),
  hasGroundFallbackSecond: Boolean(seadFallbackFind && val(seadFallbackFind, 'searchForGround')?.value === true && val(seadFallbackFind, 'onlyMissionTargets')?.value === false && val(seadFallbackFind, 'radius')?.value === 100000),
  hasFighterAttackGroundSalvo: seadJson.includes('"fighterAttackGround"') && seadJson.includes('"salvo"'),
  hasBombTargetNoCarpet: seadJson.includes('"bombTarget"') && seadJson.includes('"carpetBombing"'),
  hasOrbitAlt2500: Boolean(seadCheck.blocks.find((b) => b.name === 'orbitHere' && val(b, 'alt')?.value === 2500)),
  hasDoPanic: Boolean(seadCheck.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'doPanic')),
  hasDoFrontalPanic: Boolean(seadCheck.blocks.find((b) => b.name === 'selector' && val(b, 'name')?.value === 'doFrontalPanic')),
};
for (const [k, ok] of Object.entries(seadChecks)) {
  if (!ok) throw new Error(`wtoSeadBot verification failed: ${k}`);
}

// Verify Patch E
const mixReports = [];
for (const plan of wtoMixPlans) {
  const modelRoot = decodeBlk(getFile(checkArchive, plan.modelPath), shared);
  const def = wtoMixPresetDef(modelRoot, plan.mixName);
  if (!def) throw new Error(`${plan.vehicle}: mixed preset missing after round-trip`);
  const blkPath = String(val(def, 'blk')?.value ?? '').toLowerCase();
  if (blkPath !== plan.mixBlk) throw new Error(`${plan.vehicle}: mixed preset payload path mismatch`);
  const payloadRoot = decodeBlk(getFile(checkArchive, plan.mixBlk), shared);
  const entries = payloadRoot.blocks.filter((b) => b.name === 'Weapon').map((b) => ({
    slot: Number(val(b, 'slot')?.value),
    preset: String(val(b, 'preset')?.value ?? ''),
  }));
  const slots = entries.map((e) => e.slot);
  if (new Set(slots).size !== slots.length) throw new Error(`${plan.vehicle}: duplicate slots after round-trip`);
  const expected = plan.slots.join('|');
  const actual = entries.map((e) => `${e.slot}:${e.preset}`).join('|');
  if (actual !== expected) throw new Error(`${plan.vehicle}: mixed payload changed on round-trip`);
  const mounts = wtoMixSlots(modelRoot);
  for (const e of entries) {
    if (!mounts.get(e.slot)?.has(e.preset)) throw new Error(`${plan.vehicle}: ${e.slot}:${e.preset} missing in WeaponSlots`);
  }
  if (plan.irTotal < 2) throw new Error(`${plan.vehicle}: mix carries fewer than 2 IR`);
  if (plan.arhTotal <= 0) throw new Error(`${plan.vehicle}: mix carries no ARH`);
  mixReports.push({ vehicle: plan.vehicle, preset: plan.mixName, arh: plan.arhTotal, ir: plan.irTotal, slots: slots.length });
}

const report = {
  input: inputPath,
  originalSha,
  patchedSha,
  originalSize: originalBytes.length,
  patchedSize: patchedBytes.length,
  fileCount: patchedKeys.length,
  patchA: {
    launcherFiles: samReports.length,
    weaponCount: samReports.reduce((s, r) => s + r.weapons.length, 0),
    targets: samReports,
  },
  patchB: {
    aiListPath,
    treesBefore: aiCountBefore,
    treesAfter: aiCheck.blocks.length,
    checks,
  },
  patchC: {
    treeName: 'wtoInterceptorRtbBot',
    checks: rtbChecks,
  },
  patchD: {
    treeName: 'wtoSeadBot',
    checks: seadChecks,
  },
  patchE: {
    mixedPresets: mixReports,
  },
};

if (!opts.dryRun) {
  mkdirSync(dirname(outputPath), { recursive: true });
  writeFileSync(outputPath, patchedBytes);
  const diskSha = sha256(readFileSync(outputPath));
  if (diskSha !== patchedSha) throw new Error('written output hash mismatch');
}

console.log(JSON.stringify(report, null, 2));
console.log(opts.dryRun ? 'DRY-RUN PASS' : 'COMBINED PATCH PASS: ' + outputPath);
