/**
 * Line-ups for simulated battles, from the vehicle data snapshot (scripts/build-sim-data.ts):
 * - match: each team's AI vehicle pool by the local server's rules (selectCustomBots with the
 *   battle and ground AI tuning), then vehicles drawn by the pool weights, as the game's bot system
 *   picks AI vehicles from customBots;
 * - log: the vehicles of a real battle, from the WTO_AI|UNIT lines of its trace;
 * - manual: names picked in the page.
 */
import { existsSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';
import { loadTuning, selectCustomBots, type CatalogueVehicle, type SimVehicleData } from '@wto/server';

export interface SnapshotVehicle extends SimVehicleData {
  readonly catalogue?: CatalogueVehicle;
}

export interface Snapshot {
  readonly gameVersion: string;
  readonly vehicles: Readonly<Record<string, SnapshotVehicle>>;
}

/** One entry of the page's vehicle list. */
export interface VehicleListEntry {
  readonly name: string;
  readonly country: string;
  readonly role: string;
  readonly br: number;
  readonly wheeled: boolean;
  readonly turret: boolean;
  readonly autocannon: boolean;
}

export interface TeamLineup {
  readonly army: 1 | 2;
  readonly vehicles: readonly string[];
}

export interface MatchLineupRequest {
  readonly countries1: readonly string[];
  readonly countries2: readonly string[];
  readonly br: number;
  readonly size: number;
  readonly seed: number;
}

let cached: { file: string; mtime: number; snapshot: Snapshot } | undefined;

/** The newest snapshot under `simData` (current.json), or undefined when none was exported. */
export function loadSnapshot(simData: string): Snapshot | undefined {
  const current = path.join(simData, 'current.json');
  if (!existsSync(current)) return undefined;
  const { gameVersion } = JSON.parse(readFileSync(current, 'utf8')) as { gameVersion: string };
  const file = path.join(simData, gameVersion, 'vehicles.json');
  if (!existsSync(file)) return undefined;
  const mtime = statSync(file).mtimeMs;
  if (cached?.file === file && cached.mtime === mtime) return cached.snapshot;
  const snapshot = JSON.parse(readFileSync(file, 'utf8')) as Snapshot;
  cached = { file, mtime, snapshot };
  return snapshot;
}

/** Automatic gun for the page's labels (the simulator decides with WTO_AI_FC_AC_MIN_RATE_HZ). */
export function isAutocannon(v: SimVehicleData): boolean {
  return v.gun !== undefined && (v.gun.isBelt || (v.gun.isCannon && v.gun.shotFreq >= 1.5));
}

function roleName(v: SnapshotVehicle): string {
  if (v.type === 'typeSPAA' || v.expClass === 'exp_SPAA') return 'spaa';
  if (v.type === 'typeTankDestroyer' || v.expClass === 'exp_tank_destroyer') return 'td';
  if (v.type === 'typeHeavyTank' || v.expClass === 'exp_heavy_tank') return 'heavy';
  if (v.type === 'typeLightTank' || v.catalogue?.isLightTank === true) return 'light';
  return 'medium';
}

/** Ground vehicles with a main gun that the tech tree lists, for the page's pickers. */
export function vehicleList(snapshot: Snapshot): VehicleListEntry[] {
  return Object.values(snapshot.vehicles)
    .filter((v) => v.gun !== undefined && v.catalogue !== undefined && !v.gun.isRocketOnly)
    .map((v) => ({
      name: v.name,
      country: (v.catalogue?.country ?? '').replace(/^country_/, ''),
      role: roleName(v),
      br: Math.round((1 + (v.catalogue?.economicRankArcade ?? 0) / 3) * 10) / 10,
      wheeled: !v.tracked,
      turret: v.gun !== undefined && v.gun.yawLimits[1] - v.gun.yawLimits[0] >= 359,
      autocannon: isAutocannon(v),
    }))
    .sort((a, b) => a.country.localeCompare(b.country) || a.br - b.br || a.name.localeCompare(b.name));
}

/** Small deterministic generator (mulberry32), so a seed gives the same line-up. */
function random(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** Both teams by the local server's AI pool rules around one battle rating (arcade ranks). */
export function matchLineup(snapshot: Snapshot, serverData: string, req: MatchLineupRequest): TeamLineup[] {
  const tuning = loadTuning(serverData, () => undefined);
  const vehicles = Object.values(snapshot.vehicles)
    .filter((v) => v.gun !== undefined && !v.gun.isRocketOnly && v.catalogue !== undefined)
    .map((v) => v.catalogue as CatalogueVehicle);
  const mrank = Math.round((req.br - 1) * 3);
  const rnd = random(req.seed);
  const team = (army: 1 | 2, countries: readonly string[]): TeamLineup => {
    const pool = selectCustomBots(vehicles, {
      difficulty: 'arcade',
      requiredClass: 'tank',
      allowedClasses: ['tank'],
      countries,
      centerMrank: mrank,
      minMrank: mrank - tuning.battle.brSpreadMrank,
      maxMrank: mrank + tuning.battle.brSpreadMrank,
      limitPerType: tuning.battle.botPoolLimitPerType,
    }, undefined, tuning.groundAi.lineupWeights).tanks;
    const total = pool.reduce((sum, e) => sum + Math.max(0, e.weight), 0);
    const picked: string[] = [];
    for (let i = 0; i < req.size && total > 0; i++) {
      let r = rnd() * total;
      const entry = pool.find((e) => (r -= Math.max(0, e.weight)) < 0) ?? pool[pool.length - 1];
      if (entry !== undefined) picked.push(entry.name);
    }
    return { army, vehicles: picked };
  };
  return [team(1, req.countries1), team(2, req.countries2)];
}

/** Vehicles that appear later than this after a battle's first one are respawns, not its opening line-up. */
const LOG_OPENING_SEC = 90;

/** The opening line-up of the last battle in a trace that wrote WTO_AI|UNIT lines, by army. */
export function logLineup(text: string): TeamLineup[] {
  let teams: Map<number, Map<string, string>> | undefined;
  let current = new Map<number, Map<string, string>>();
  let firstAt: number | undefined;
  for (const line of text.split('\n')) {
    if (line.includes('WTO_AI|RUNTIME_READY')) {
      if (current.size > 0) teams = current;
      current = new Map();
      firstAt = undefined;
      continue;
    }
    const at = line.indexOf('WTO_AI|UNIT|');
    if (at < 0) continue;
    const f = Object.fromEntries(line.slice(at).trim().split('|').slice(2).map((p) => p.split('=', 2) as [string, string]));
    const army = Number(f['army']);
    const t = Number(f['t']);
    firstAt ??= t;
    if ((army !== 1 && army !== 2) || !f['name'] || !f['eid'] || t > firstAt + LOG_OPENING_SEC) continue;
    const byEid = current.get(army) ?? new Map<string, string>();
    byEid.set(f['eid'], f['name']);
    current.set(army, byEid);
  }
  if (current.size > 0) teams = current;
  return ([1, 2] as const).map((army) => ({ army, vehicles: [...(teams?.get(army)?.values() ?? [])] }));
}
