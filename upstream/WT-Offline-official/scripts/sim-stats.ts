/**
 * Development script: single-vehicle decision statistics from ground AI traces (simulator .simlog
 * or a decrypted game log), for comparing the AI before and after a change on the same scenarios
 * (docs: tank-ai-revision-plan, sections 3.6 and 4).
 *
 *   node scripts/sim-stats.ts <log or folder> [<log or folder> ...]
 *
 * Every argument is one column: a log file, or a folder whose *.simlog files are added together.
 * The numbers come from the trace samples (every diagnostics.traceIntervalSec) and the SHOT, HIT
 * and DEATH lines.
 */
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { basename, join } from 'node:path';
import { BEHAVIOR_NAMES, DENY_NAMES, parseTraceLog, type BotSample, type TraceBattle, type UnitSample } from '../packages/ground-sim/src/index.ts';

const MOVING_MPS = 1.0;
const CLOSE_M = 100;
const MID_M = 300;
const IDLE_ALIGN_DEG = 15;
const REACT_SEC = 10;
const REACT_GUN_DEG = 20;

class Tally {
  readonly counts = new Map<string, number>();
  readonly samples = new Map<string, number[]>();
  add(key: string, n = 1): void { this.counts.set(key, (this.counts.get(key) ?? 0) + n); }
  get(key: string): number { return this.counts.get(key) ?? 0; }
  push(key: string, v: number): void {
    const list = this.samples.get(key) ?? [];
    list.push(v);
    this.samples.set(key, list);
  }
  list(key: string): number[] { return this.samples.get(key) ?? []; }
}

function angleDiff(a: number, b: number): number {
  return Math.abs(((((a - b) % 360) + 540) % 360) - 180);
}

function dist(a: UnitSample, b: UnitSample): number {
  return Math.hypot(a.x - b.x, a.z - b.z);
}

function bearing(from: UnitSample, to: UnitSample): number {
  return (Math.atan2(to.z - from.z, to.x - from.x) * 180) / Math.PI;
}

function band(d: number): string {
  return d < CLOSE_M ? 'close' : d < MID_M ? 'mid' : 'far';
}

/** Entity ids are written in hex; none is 0x0 (0 in older lines). */
function none(id: string): boolean {
  return id === '0' || id === '0x0';
}

function focusOf(b: BotSample): string {
  return b.focus;
}

/** Shooting windows: target in sight and the gun loaded. Deny reasons by motion and distance. */
function windows(battle: TraceBattle, t: Tally): void {
  for (const f of battle.frames) {
    for (const b of f.bots.values()) {
      const u = f.units.get(b.eid);
      const tgt = f.units.get(b.target);
      if (u === undefined || !b.targetInSight || !b.gunReady || b.reloading || tgt === undefined) continue;
      const moving = u.speed > MOVING_MPS ? 'moving' : 'standing';
      const d = band(dist(u, tgt));
      const deny = DENY_NAMES[b.deny] ?? String(b.deny);
      t.add('win');
      t.add(`win.${moving}`);
      t.add(`win.${moving}.${deny}`);
      t.add(`win.${d}`);
      t.add(`win.${d}.${deny}`);
      if (b.requestedSpeed < 98) {
        t.add('slowAsked');
        if (u.speed > b.requestedSpeed + 1) t.add('slowIgnored');
      }
    }
  }
}

/** Turret while it has nothing to aim at: how often it follows the hull and how fast it swings. */
function idleTurret(battle: TraceBattle, t: Tally): void {
  const prev = new Map<string, { t: number; gun: number }>();
  for (const f of battle.frames) {
    for (const b of f.bots.values()) {
      const u = f.units.get(b.eid);
      const gun = b.gunYaw ?? u?.gunYaw;
      const idle = b.lookReason !== 1 && b.lookReason !== 2 && none(focusOf(b));
      if (u === undefined || gun === undefined || !idle) { prev.delete(b.eid); continue; }
      t.add('idle');
      if (angleDiff(gun, u.yaw) <= IDLE_ALIGN_DEG) t.add('idle.withHull');
      const p = prev.get(b.eid);
      if (p !== undefined && f.t - p.t > 0.05 && f.t - p.t < 1.5) t.push('idle.swing', angleDiff(gun, p.gun) / (f.t - p.t));
      prev.set(b.eid, { t: f.t, gun });
    }
  }
}

/** Nearest enemy within closeM that the bot neither targets, looks at, focuses nor lists on top. */
function closeUnaware(battle: TraceBattle, t: Tally): void {
  for (const f of battle.frames) {
    for (const b of f.bots.values()) {
      const u = f.units.get(b.eid);
      if (u === undefined) continue;
      let near: UnitSample | undefined;
      let best = CLOSE_M;
      for (const e of f.units.values()) {
        if (e.army === u.army || !e.alive) continue;
        const d = dist(u, e);
        if (d < best) { best = d; near = e; }
      }
      if (near === undefined) continue;
      t.add('close');
      const known = [b.target, b.lookAt, b.topThreat, b.topVisibleThreat, focusOf(b)];
      if (!known.includes(near.eid)) t.add('close.unaware');
    }
  }
}

/** After a bot is hit by an enemy: how long until it targets, looks at or points its gun at it. */
function hitReaction(battle: TraceBattle, t: Tally): void {
  const last = new Map<string, number>();
  for (const e of battle.events) {
    if (e.kind !== 'HIT' || e.eid === undefined) continue;
    const off = e.fields['off'] ?? '0';
    const key = `${e.eid}>${off}`;
    if ((last.get(key) ?? -99) > e.t - REACT_SEC) continue;
    last.set(key, e.t);
    let reacted: number | undefined;
    let isBot = false;
    for (const f of battle.frames) {
      if (f.t < e.t || f.t > e.t + REACT_SEC) continue;
      const b = f.bots.get(e.eid);
      const me = f.units.get(e.eid);
      const them = f.units.get(off);
      if (b === undefined || me === undefined) continue;
      isBot = true;
      const gun = b.gunYaw ?? me.gunYaw;
      const pointed = them !== undefined && gun !== undefined && angleDiff(gun, bearing(me, them)) <= REACT_GUN_DEG;
      if (b.target === off || b.lookAt === off || focusOf(b) === off || pointed) { reacted = f.t - e.t; break; }
    }
    if (!isBot) continue;
    t.add('hit');
    if (reacted === undefined) t.add('hit.noReaction');
    else t.push('hit.reactSec', reacted);
  }
}

/** Shots and their motion; seconds from first having a target in sight to the first shot at it. */
function shots(battle: TraceBattle, t: Tally): void {
  const firstSeen = new Map<string, number>();
  for (const f of battle.frames) {
    for (const b of f.bots.values()) {
      if (b.targetInSight && !none(b.target) && !firstSeen.has(`${b.eid}>${b.target}`)) firstSeen.set(`${b.eid}>${b.target}`, f.t);
    }
  }
  const shotPairs = new Set<string>();
  for (const e of battle.events) {
    if (e.kind === 'SHOT') {
      t.add('shots');
      if (Number(e.fields['spd'] ?? 0) > MOVING_MPS) t.add('shots.moving');
      const key = `${e.eid}>${e.fields['tgt']}`;
      const seen = firstSeen.get(key);
      if (!shotPairs.has(key) && seen !== undefined && e.t >= seen) t.push('firstShotSec', e.t - seen);
      shotPairs.add(key);
    } else if (e.kind === 'HIT') t.add('hits');
    else if (e.kind === 'DEATH') t.add(`deaths.${e.fields['army']}`);
  }
}

function battleTime(battle: TraceBattle, t: Tally): void {
  t.add('battles');
  t.add('seconds', battle.endT - battle.startT);
}

/** What the bots do: behaviour shares and mean speed over all bot samples. */
function behaviours(battle: TraceBattle, t: Tally): void {
  for (const f of battle.frames) {
    for (const b of f.bots.values()) {
      const u = f.units.get(b.eid);
      t.add('bot');
      t.add(`bhv.${BEHAVIOR_NAMES[b.behavior] ?? b.behavior}`);
      if (u !== undefined) t.add('speedSum', u.speed);
    }
  }
}

function analyse(text: string, t: Tally): void {
  for (const m of text.matchAll(/WTO_SIM\|END\|.*\|winner=(\d)/g)) t.add(`winner.${m[1]}`);
  for (const battle of parseTraceLog(text)) {
    battleTime(battle, t);
    behaviours(battle, t);
    windows(battle, t);
    idleTurret(battle, t);
    closeUnaware(battle, t);
    hitReaction(battle, t);
    shots(battle, t);
  }
}

function filesOf(arg: string): string[] {
  if (!statSync(arg).isDirectory()) return [arg];
  return readdirSync(arg).filter((n) => n.endsWith('.simlog') || n.endsWith('.log')).sort().map((n) => join(arg, n));
}

function pct(n: number, d: number): string {
  return d > 0 ? `${((100 * n) / d).toFixed(0)}%` : '-';
}

function quant(list: number[], q: number): string {
  if (list.length === 0) return '-';
  const s = [...list].sort((a, b) => a - b);
  return (s[Math.min(s.length - 1, Math.floor(q * s.length))] ?? 0).toFixed(1);
}

type Row = [string, (t: Tally) => string];

function denyRows(prefix: string, label: string): Row[] {
  const top = ['ok', 'hitProb', 'aimErr', 'settle', 'traverse', 'longWindow', 'muzzleHard', 'arcHard', 'friendly'];
  return top.map((d): Row => [`  ${label}: ${d}`, (t) => pct(t.get(`${prefix}.${d}`), t.get(prefix))]);
}

const ROWS: Row[] = [
  ['battles / seconds', (t) => `${t.get('battles')} / ${t.get('seconds').toFixed(0)}`],
  ['deaths team 1 / 2', (t) => `${t.get('deaths.1')} / ${t.get('deaths.2')}`],
  ['decided battles (a team destroyed)', (t) => String(t.get('winner.1') + t.get('winner.2'))],
  ['bot mean speed m/s', (t) => (t.get('bot') > 0 ? (t.get('speedSum') / t.get('bot')).toFixed(1) : '-')],
  ...BEHAVIOR_NAMES.map((n): Row => [`  ${n}`, (t) => pct(t.get(`bhv.${n}`), t.get('bot'))]),
  ['shots / hits', (t) => `${t.get('shots')} / ${t.get('hits')}`],
  ['shots on the move', (t) => pct(t.get('shots.moving'), t.get('shots'))],
  ['first shot after sighting, median / p90 s', (t) => `${quant(t.list('firstShotSec'), 0.5)} / ${quant(t.list('firstShotSec'), 0.9)}`],
  ['shooting windows (samples)', (t) => String(t.get('win'))],
  ['  of them moving', (t) => pct(t.get('win.moving'), t.get('win'))],
  ...denyRows('win.moving', 'moving'),
  ...denyRows('win.standing', 'standing'),
  ...denyRows('win.close', `< ${CLOSE_M} m`),
  ['slow-down asked / hull still fast (>1 m/s over)', (t) => `${t.get('slowAsked')} / ${pct(t.get('slowIgnored'), t.get('slowAsked'))}`],
  ['idle turret samples', (t) => String(t.get('idle'))],
  [`  gun within ${IDLE_ALIGN_DEG} deg of hull`, (t) => pct(t.get('idle.withHull'), t.get('idle'))],
  ['  gun swing median / p90 deg/s', (t) => `${quant(t.list('idle.swing'), 0.5)} / ${quant(t.list('idle.swing'), 0.9)}`],
  [`enemy within ${CLOSE_M} m: samples / unaware`, (t) => `${t.get('close')} / ${pct(t.get('close.unaware'), t.get('close'))}`],
  [`hits on bots / no reaction in ${REACT_SEC} s`, (t) => `${t.get('hit')} / ${pct(t.get('hit.noReaction'), t.get('hit'))}`],
  ['  reaction median / p90 s', (t) => `${quant(t.list('hit.reactSec'), 0.5)} / ${quant(t.list('hit.reactSec'), 0.9)}`],
];

const args = process.argv.slice(2);
if (args.length === 0) {
  console.error('usage: node scripts/sim-stats.ts <log or folder> [<log or folder> ...]');
  process.exit(1);
}
const columns = args.map((arg) => {
  const t = new Tally();
  for (const file of filesOf(arg)) analyse(readFileSync(file, 'utf8'), t);
  return { name: basename(arg), t };
});
const width = Math.max(...ROWS.map(([label]) => label.length)) + 2;
console.log(''.padEnd(width) + columns.map((c) => c.name.padStart(16)).join(''));
for (const [label, cell] of ROWS) console.log(label.padEnd(width) + columns.map((c) => cell(c.t).padStart(16)).join(''));
