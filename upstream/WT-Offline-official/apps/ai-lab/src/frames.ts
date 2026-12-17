/** Looking up the battle state at any time between two trace samples. */
import type { BotSample, CapSample, TraceBattle, TraceEvent, UnitSample } from '@wto/ground-sim';

export interface UnitAt {
  readonly unit: UnitSample;
  /** Interpolated position, hull heading, pitch and roll. */
  readonly x: number;
  readonly y: number;
  readonly z: number;
  readonly yaw: number;
  readonly hullPitch: number;
  readonly hullRoll: number;
  /** Interpolated gun world yaw and pitch; from the bot line, or the hull, when the unit line has none. */
  readonly gunYaw: number;
  readonly gunPitch: number;
  /** Decision state of the sample at or before the time; undefined for players. */
  readonly bot: BotSample | undefined;
}

export interface SceneAt {
  readonly t: number;
  readonly units: Map<string, UnitAt>;
  readonly caps: CapSample[];
}

/** Index of the last frame at or before `t` (-1 before the first). */
export function frameIndexAt(battle: TraceBattle, t: number): number {
  let lo = 0;
  let hi = battle.frames.length - 1;
  let found = -1;
  while (lo <= hi) {
    const mid = (lo + hi) >> 1;
    if ((battle.frames[mid]?.t ?? Infinity) <= t) { found = mid; lo = mid + 1; } else hi = mid - 1;
  }
  return found;
}

function lerpYaw(a: number, b: number, k: number): number {
  const d = ((((b - a) % 360) + 540) % 360) - 180;
  return a + d * k;
}

function lerp(a: number, b: number | undefined, k: number): number {
  return a + ((b ?? a) - a) * k;
}

function gunOf(u: UnitSample, bot: BotSample | undefined): [number, number] {
  return [u.gunYaw ?? bot?.gunYaw ?? u.yaw, u.gunPitch ?? 0];
}

interface Wreck {
  readonly t: number;
  readonly at: UnitAt;
}

/** How many frames before a DEATH line to look for the vehicle's last sample. */
const WRECK_LOOKBACK = 60;
const wreckCache = new WeakMap<TraceBattle, Wreck[]>();

/**
 * Dead vehicles where they died. The trace writes only live units, so each DEATH line becomes a
 * wreck with the vehicle's last pose, at the death position, until the end of the battle.
 */
function wrecksOf(battle: TraceBattle): Wreck[] {
  const cached = wreckCache.get(battle);
  if (cached !== undefined) return cached;
  const out: Wreck[] = [];
  for (const e of battle.events) {
    if (e.kind !== 'DEATH' || e.eid === undefined) continue;
    const eid = e.eid;
    const last = frameIndexAt(battle, e.t);
    for (let i = last; i >= 0 && i > last - WRECK_LOOKBACK; i--) {
      const f = battle.frames[i];
      const u = f?.units.get(eid);
      if (u === undefined) continue;
      const x = Number(e.fields['x'] ?? u.x);
      const z = Number(e.fields['z'] ?? u.z);
      const [gunYaw, gunPitch] = gunOf(u, f?.bots.get(eid));
      out.push({
        t: e.t,
        at: {
          unit: { ...u, alive: false, speed: 0, shooting: false, x, z },
          x, y: u.y, z, yaw: u.yaw, hullPitch: u.hullPitch ?? 0, hullRoll: u.hullRoll ?? 0, gunYaw, gunPitch, bot: undefined,
        },
      });
      break;
    }
  }
  wreckCache.set(battle, out);
  return out;
}

export function sceneAt(battle: TraceBattle, t: number): SceneAt {
  const i = Math.max(0, frameIndexAt(battle, t));
  const a = battle.frames[i];
  const b = battle.frames[i + 1];
  const units = new Map<string, UnitAt>();
  if (a === undefined) return { t, units, caps: [] };
  const k = b !== undefined && b.t > a.t ? Math.min(1, Math.max(0, (t - a.t) / (b.t - a.t))) : 0;
  for (const [eid, ua] of a.units) {
    const ub = b?.units.get(eid);
    const move = ub !== undefined && ua.alive && ub.alive ? k : 0;
    const bot = a.bots.get(eid);
    const [gyA, gpA] = gunOf(ua, bot);
    const [gyB, gpB] = ub !== undefined ? gunOf(ub, b?.bots.get(eid)) : [gyA, gpA];
    units.set(eid, {
      unit: ua,
      x: lerp(ua.x, ub?.x, move),
      y: lerp(ua.y, ub?.y, move),
      z: lerp(ua.z, ub?.z, move),
      yaw: lerpYaw(ua.yaw, ub?.yaw ?? ua.yaw, move),
      hullPitch: lerp(ua.hullPitch ?? 0, ub?.hullPitch, move),
      hullRoll: lerp(ua.hullRoll ?? 0, ub?.hullRoll, move),
      gunYaw: lerpYaw(gyA, gyB, move),
      gunPitch: lerp(gpA, gpB, move),
      bot,
    });
  }
  for (const w of wrecksOf(battle)) {
    if (w.t <= t && !units.has(w.at.unit.eid)) units.set(w.at.unit.eid, w.at);
  }
  return { t, units, caps: a.caps };
}

/** Events with time in [from, to], from the sorted event list. */
export function eventsBetween(battle: TraceBattle, from: number, to: number): TraceEvent[] {
  let lo = 0;
  let hi = battle.events.length;
  while (lo < hi) {
    const mid = (lo + hi) >> 1;
    if ((battle.events[mid]?.t ?? Infinity) < from) lo = mid + 1; else hi = mid;
  }
  const out: TraceEvent[] = [];
  for (let i = lo; i < battle.events.length; i++) {
    const e = battle.events[i];
    if (e === undefined || e.t > to) break;
    out.push(e);
  }
  return out;
}
