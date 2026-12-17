/**
 * Reads the ground AI replay trace out of a decrypted game log (wtotools decrypt-clog). Every
 * `WTO_AI|` line is `<log clock> [D]  WTO_AI|KIND|key=value|...`. A battle starts at
 * RUNTIME_READY; lines before the first one (hangar) are skipped. TRACE_CAP, TRACE_U and TRACE_B
 * lines with the same time form one frame; all other kinds become events. Lines without a `t` field get
 * their mission time from the log clock, offset by the last line that had both. The simulator's
 * trace (native/wto-ai-sim) has no log clock: there such lines take the time of the last line with a
 * `t`, and its WTO_AI|CLOCK line at the start of every frame only sets that time.
 */
import type { BotSample, CapSample, TraceBattle, TraceEvent, TraceFrame, UnitSample } from './types.ts';

type Fields = Record<string, string>;

interface MutableBattle {
  level: string | undefined;
  frames: TraceFrame[];
  events: TraceEvent[];
}

const MARK = 'WTO_AI|';

function splitLine(line: string): { clock: number; kind: string; fields: Fields } | undefined {
  const at = line.indexOf(MARK);
  if (at < 0) return undefined;
  const clock = Number.parseFloat(line);
  const parts = line.slice(at + MARK.length).trimEnd().split('|');
  const kind = parts[0] ?? '';
  const fields: Fields = {};
  for (let i = 1; i < parts.length; i++) {
    const part = parts[i] ?? '';
    const eq = part.indexOf('=');
    if (eq > 0) fields[part.slice(0, eq)] = part.slice(eq + 1);
  }
  return { clock, kind, fields };
}

function num(f: Fields, key: string): number {
  const v = Number(f[key]);
  return Number.isFinite(v) ? v : 0;
}

/** A number that older traces lack, or that the game marks unknown with 9999. */
function optNum(f: Fields, key: string): number | undefined {
  const raw = f[key];
  if (raw === undefined) return undefined;
  const v = Number(raw);
  return Number.isFinite(v) && v !== 9999 ? v : undefined;
}

function flag(f: Fields, key: string): boolean {
  return f[key] === '1';
}

function id(f: Fields, key: string): string {
  return f[key] ?? '0';
}

function readCap(f: Fields): CapSample {
  return { idx: num(f, 'idx'), x: num(f, 'x'), z: num(f, 'z'), r: num(f, 'r'), owner: num(f, 'owner'), progress: num(f, 'prog') };
}

function readUnit(f: Fields): UnitSample {
  return {
    eid: id(f, 'eid'), army: num(f, 'army'), bot: flag(f, 'bot'), human: flag(f, 'human'), alive: flag(f, 'alive'),
    x: num(f, 'x'), y: num(f, 'y'), z: num(f, 'z'), yaw: num(f, 'yaw'), speed: num(f, 'v'),
    hullPitch: optNum(f, 'hp'), hullRoll: optNum(f, 'hr'), gunYaw: optNum(f, 'gy'), gunPitch: optNum(f, 'gp'),
    shooting: flag(f, 'shoot'), light: flag(f, 'light'),
  };
}

function readBot(f: Fields): BotSample {
  const gun = num(f, 'gun');
  return {
    eid: id(f, 'eid'), vehicleClass: num(f, 'cls'), hasOrder: flag(f, 'ord'), command: num(f, 'cmd'),
    urgency: num(f, 'urg'), capIdx: num(f, 'cap'), lane: num(f, 'lane'), goalX: num(f, 'gx'), goalZ: num(f, 'gz'),
    behavior: num(f, 'bhv'), behaviorScore: num(f, 'bs'), state: num(f, 'st'), wantSpeed: num(f, 'wantV'),
    forwardSpeed: num(f, 'vf'), reverseTravel: flag(f, 'rev'), target: id(f, 'tgt'), targetInSight: flag(f, 'los'),
    threatCount: num(f, 'threats'), topThreat: id(f, 'top'), topVisibleThreat: id(f, 'topVis'),
    lookAt: id(f, 'look'), lookReason: num(f, 'why'), wishYaw: num(f, 'wish'),
    gunYaw: gun === 9999 ? undefined : gun, gunReady: flag(f, 'ready'), reloading: flag(f, 'reload'),
    deny: num(f, 'deny'), hitProb: num(f, 'p'), threshold: num(f, 'thr'), requestedSpeed: num(f, 'reqV'),
    focus: id(f, 'focus'), observeYaw: optNum(f, 'obs'), holdYaw: optNum(f, 'hold'),
    duel: num(f, 'duel'),
  };
}

function frameAt(battle: MutableBattle, t: number): TraceFrame {
  const last = battle.frames[battle.frames.length - 1];
  if (last !== undefined && last.t === t) return last;
  const frame: TraceFrame = { t, caps: [], units: new Map(), bots: new Map() };
  battle.frames.push(frame);
  return frame;
}

function finish(b: MutableBattle): TraceBattle {
  b.events.sort((a, c) => a.t - c.t);
  const firstFrame = b.frames[0];
  const lastFrame = b.frames[b.frames.length - 1];
  const firstEvent = b.events[0];
  const lastEvent = b.events[b.events.length - 1];
  const startT = Math.min(firstFrame?.t ?? Infinity, firstEvent?.t ?? Infinity);
  const endT = Math.max(lastFrame?.t ?? -Infinity, lastEvent?.t ?? -Infinity);
  return { level: b.level, frames: b.frames, events: b.events, startT: Number.isFinite(startT) ? startT : 0, endT: Number.isFinite(endT) ? endT : 0 };
}

/** All battles of one decrypted log, in log order. Battles without any trace frame are kept. */
export function parseTraceLog(text: string): TraceBattle[] {
  const battles: TraceBattle[] = [];
  let current: MutableBattle | undefined;
  let pendingLevel: string | undefined;
  let clockOffset: number | undefined;
  let lastT: number | undefined;
  const open = (): MutableBattle => {
    if (current !== undefined) battles.push(finish(current));
    current = { level: pendingLevel, frames: [], events: [] };
    return current;
  };
  for (const line of text.split('\n')) {
    const parsed = splitLine(line);
    if (parsed === undefined) continue;
    const { clock, kind, fields } = parsed;
    if (kind.startsWith('NAVMESH') && fields['level'] !== undefined && fields['level'] !== '') {
      pendingLevel = fields['level'];
      if (current !== undefined && current.level === undefined) current.level = pendingLevel;
    }
    if (kind === 'RUNTIME_READY') {
      open();
      clockOffset = undefined;
      lastT = undefined;
      continue;
    }
    const hasT = fields['t'] !== undefined;
    let t: number;
    if (hasT) {
      t = num(fields, 't');
      lastT = t;
      if (Number.isFinite(clock)) clockOffset = clock - t;
    } else if (clockOffset !== undefined && Number.isFinite(clock)) {
      t = clock - clockOffset;
    } else if (lastT !== undefined && !Number.isFinite(clock)) {
      t = lastT;
    } else {
      continue;
    }
    if (kind === 'CLOCK') continue;
    const battle: MutableBattle | undefined = current;
    if (battle === undefined) continue;
    if (kind === 'TRACE_CAP') frameAt(battle, t).caps.push(readCap(fields));
    else if (kind === 'TRACE_U') { const u = readUnit(fields); frameAt(battle, t).units.set(u.eid, u); }
    else if (kind === 'TRACE_B') { const b = readBot(fields); frameAt(battle, t).bots.set(b.eid, b); }
    else battle.events.push({ t, kind, eid: fields['eid'], fields });
  }
  if (current !== undefined) battles.push(finish(current));
  return battles;
}
