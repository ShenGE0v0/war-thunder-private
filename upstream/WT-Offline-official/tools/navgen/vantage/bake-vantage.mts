/**
 * Offline vantage bake for one mission: the enemy's approach routes to each capture zone, the
 * places near the zones (cover points, peek spots, open ground), what each place sees inside the
 * zones and along the routes, whether it does so with the hull hidden, and its nearest retreat out
 * of sight. Parameters come from apps/server/tuning/ground-ai.jsonc "vantageBake".
 *
 * Usage (from the worktree):
 *   node tools/navgen/vantage/bake-vantage.mts --maps build/nav-stage2-fix/maps \
 *     --geo build/nav-stage2-fix/work --level avg_poland --mission poland_Dom --variant arcade \
 *     --out build/vantage/avg_poland.poland_Dom.arcade.vantage.json
 */
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { availableParallelism } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { parseArgs } from 'node:util';
import { Worker } from 'node:worker_threads';
import { TuningReader } from '../../../apps/server/src/tuning/tuning-reader.ts';
import { parseJsonc } from '../../../packages/jsonc/src/index.ts';
import { readGeo, readNavPack, type NavPack } from '../../../packages/ground-sim/src/index.ts';
import { buildLos, type Los } from './los.ts';
import { buildWalkGrid, centreOf, distinctRoutes, keepMainRegion, nearestWalkable, pathLength, type WalkGrid } from './grid.ts';
import { computeSight, findRetreats, pickStations, type BattleBox, type Sight, type Station, type VantageParams, type Zone } from './stations.ts';
import { buildWtovant, verifyWtovantBytes } from './wtovant.ts';

const tuningPath = join(import.meta.dirname, '../../../apps/server/tuning/ground-ai.jsonc');

function readParams(): VantageParams {
  const r = new TuningReader(tuningPath, parseJsonc(readFileSync(tuningPath, 'utf8'))).object('vantageBake');
  const gunHeightM = r.number('gunHeightM', { min: 0.5, max: 5 });
  return {
    walkGridCellM: r.number('walkGridCellM', { min: 1, max: 16 }),
    maxRoutes: r.int('maxRoutes', { min: 1, max: 8 }),
    routeSeparationM: r.number('routeSeparationM', { min: 5, max: 300 }),
    routePenaltyMul: r.number('routePenaltyMul', { min: 1, max: 100 }),
    routeMaxLengthRatio: r.number('routeMaxLengthRatio', { min: 1, max: 5 }),
    routeMaxSharedFrac: r.number('routeMaxSharedFrac', { min: 0, max: 1 }),
    routeSampleM: r.number('routeSampleM', { min: 2, max: 200 }),
    capRingPoints: r.int('capRingPoints', { min: 0, max: 64 }),
    battleAreaMarginM: r.number('battleAreaMarginM', { min: 0, max: 200 }),
    stationSpacingM: r.number('stationSpacingM', { min: 2, max: 200 }),
    outerSpacingM: r.number('outerSpacingM', { min: 2, max: 400 }),
    coreRadiusM: r.number('coreRadiusM', { min: 50, max: 5000 }),
    routeCorridorM: r.number('routeCorridorM', { min: 20, max: 2000 }),
    maxSightM: r.number('maxSightM', { min: 50, max: 5000 }),
    gunHeightM,
    targetHeightM: r.number('targetHeightM', { min: 0.2, max: 5 }),
    hullHeightM: r.number('hullHeightM', { min: 0.2, max: gunHeightM }),
    retreatSearchM: r.number('retreatSearchM', { min: 5, max: 500 }),
    retreatMaxDetour: r.number('retreatMaxDetour', { min: 1, max: 5 }),
    retreatSeenFrac: r.number('retreatSeenFrac', { min: 0, max: 1 }),
  };
}

interface PoiPoint { name: string; x: number; y: number; z: number; radius: number; mission: string }
interface SpawnSlot { mission: string; army: number; name: string; x: number; z: number }
interface PoiBattleArea { mission: string; name: string; minX: number; minZ: number; maxX: number; maxZ: number }

/** Matches stock dom/conq/bttl_template.blk: realistic uses `_realistic`, else `_arcade` / non-sim. */
function forVariant<T extends { name: string; mission: string }>(list: readonly T[], mission: string, tag: string): T[] {
  const all = list.filter((p) => p.mission === mission);
  const match = (name: string, round: number): boolean => {
    const lower = name.toLowerCase();
    const isSim = lower.includes('hardcore') || lower.includes('_sim_');
    const isRb = lower.includes('realistic');
    const isAb = lower.includes('arcade');
    if (tag === 'hardcore') return round === 0 ? isSim : (round === 1 ? isAb : !isRb);
    if (tag === 'realistic') return round === 0 ? isRb : (round === 1 ? isAb : !isSim);
    return round === 0 ? isAb : (round === 1 ? (!isSim && !isRb) : true);
  };
  for (let round = 0; round < 3; round++) {
    const picked = all.filter((p) => match(p.name, round));
    if (picked.length > 0) return picked;
  }
  return all;
}

/** Spawn bases of an army: slot groups (`_zoneNN` or `_NN`) merged within 90 m like mission-bounds. */
function spawnBases(slots: readonly SpawnSlot[], army: number): [number, number][] {
  const groups = new Map<string, { x: number; z: number; n: number }>();
  for (const s of slots) {
    if (s.army !== army) continue;
    const k = s.name.replace(/(?:_zone\d+|_\d+)$/i, '');
    const g = groups.get(k) ?? { x: 0, z: 0, n: 0 };
    g.x += s.x; g.z += s.z; g.n++; groups.set(k, g);
  }
  const raw = [...groups.values()].map((g): [number, number] => [g.x / g.n, g.z / g.n]);
  const bases: [number, number][] = [];
  for (const [x, z] of raw) {
    if (!bases.some(([bx, bz]) => Math.hypot(bx - x, bz - z) < 90)) bases.push([x, z]);
  }
  return bases;
}

/** Distinct routes of an army to a zone from all its bases, the shorter first, overlap removed. */
function armyRoutes(grid: WalkGrid, bases: readonly [number, number][], goal: number, p: VantageParams): number[][] {
  const opts = { maxRoutes: p.maxRoutes, separationM: p.routeSeparationM, penaltyMul: p.routePenaltyMul, maxLengthRatio: p.routeMaxLengthRatio, maxSharedFrac: p.routeMaxSharedFrac };
  const all: number[][] = [];
  for (const [x, z] of bases) {
    const start = nearestWalkable(grid, x, z, 60);
    if (start >= 0) all.push(...distinctRoutes(grid, start, goal, opts));
  }
  all.sort((a, b) => pathLength(grid, a) - pathLength(grid, b));
  const near = new Uint8Array(grid.cols * grid.rows);
  const reach = Math.ceil(p.routeSeparationM / grid.cellM);
  const kept: number[][] = [];
  for (const route of all) {
    const len = pathLength(grid, route);
    let walked = 0; let counted = 0; let shared = 0;
    for (let i = 1; i < route.length; i++) {
      const [ax, az] = centreOf(grid, route[i - 1]!); const [bx, bz] = centreOf(grid, route[i]!);
      const step = Math.hypot(bx - ax, bz - az); walked += step;
      if (len - walked < p.routeSeparationM * 2) continue;
      counted += step; if (near[route[i]!]) shared += step;
    }
    if (kept.length > 0 && (counted === 0 || shared / counted > p.routeMaxSharedFrac)) continue;
    if (kept.length >= p.maxRoutes) break;
    kept.push(route);
    for (const cell of route) {
      const c = cell % grid.cols; const r = Math.floor(cell / grid.cols);
      for (let dr = -reach; dr <= reach; dr++) for (let dc = -reach; dc <= reach; dc++) {
        const nc = c + dc; const nr = r + dr;
        if (nc >= 0 && nr >= 0 && nc < grid.cols && nr < grid.rows && dc * dc + dr * dr <= reach * reach) near[nr * grid.cols + nc] = 1;
      }
    }
  }
  return kept;
}

class Targets {
  readonly points: [number, number, number][] = [];
  readonly #hash = new Map<string, number[]>();
  readonly los: Los;
  readonly mergeM: number;
  constructor(los: Los, mergeM: number) { this.los = los; this.mergeM = mergeM; }
  /** The target at x, z, reusing one closer than mergeM. */
  add(x: number, z: number, merge: boolean): number {
    const k = (a: number, b: number): string => `${Math.floor(a / this.mergeM)},${Math.floor(b / this.mergeM)}`;
    if (merge) {
      const cx = Math.floor(x / this.mergeM); const cz = Math.floor(z / this.mergeM);
      for (let dz = -1; dz <= 1; dz++) for (let dx = -1; dx <= 1; dx++) {
        for (const i of this.#hash.get(`${cx + dx},${cz + dz}`) ?? []) {
          const [px, , pz] = this.points[i]!;
          if (Math.hypot(px - x, pz - z) < this.mergeM) return i;
        }
      }
    }
    const i = this.points.length;
    this.points.push([x, this.los.height(x, z), z]);
    const key = k(x, z); const list = this.#hash.get(key); if (list) list.push(i); else this.#hash.set(key, [i]);
    return i;
  }
}

/** Target ids every routeSampleM along a route, and its line (~16 m steps) for display. */
function sampleRoute(grid: WalkGrid, route: readonly number[], targets: Targets, p: VantageParams): { ids: number[]; line: [number, number][] } {
  const ids: number[] = []; const line: [number, number][] = [];
  const lineStep = Math.max(1, Math.round(16 / grid.cellM));
  let next = 0; let walked = 0;
  for (let i = 0; i < route.length; i++) {
    const [x, z] = centreOf(grid, route[i]!);
    if (i > 0) { const [px, pz] = centreOf(grid, route[i - 1]!); walked += Math.hypot(x - px, z - pz); }
    if (i % lineStep === 0 || i === route.length - 1) line.push([Math.round(x * 10) / 10, Math.round(z * 10) / 10]);
    if (walked >= next) { ids.push(targets.add(x, z, true)); next += p.routeSampleM; }
  }
  return { ids, line };
}

/** Mission battle box from `battleAreas` (shrunk by `marginM`), or spawns + zones + 350 m fallback. */
function missionBattleBox(
  nav: NavPack, areas: readonly PoiBattleArea[], caps: readonly PoiPoint[], slots: readonly SpawnSlot[], marginM: number,
): BattleBox {
  let minX = Infinity; let minZ = Infinity; let maxX = -Infinity; let maxZ = -Infinity;
  if (areas.length > 0) {
    for (const a of areas) {
      minX = Math.min(minX, a.minX + marginM); minZ = Math.min(minZ, a.minZ + marginM);
      maxX = Math.max(maxX, a.maxX - marginM); maxZ = Math.max(maxZ, a.maxZ - marginM);
    }
  }
  for (const c of caps) {
    const pad = areas.length > 0 ? c.radius : c.radius + 350;
    minX = Math.min(minX, c.x - pad); minZ = Math.min(minZ, c.z - pad);
    maxX = Math.max(maxX, c.x + pad); maxZ = Math.max(maxZ, c.z + pad);
  }
  for (const s of slots) {
    const pad = areas.length > 0 ? 30 : 350;
    minX = Math.min(minX, s.x - pad); minZ = Math.min(minZ, s.z - pad);
    maxX = Math.max(maxX, s.x + pad); maxZ = Math.max(maxZ, s.z + pad);
  }
  return {
    minX: Math.max(nav.header.bmin[0], minX), minZ: Math.max(nav.header.bmin[2], minZ),
    maxX: Math.min(nav.header.bmax[0], maxX), maxZ: Math.min(nav.header.bmax[2], maxZ),
  };
}

async function computeSightParallel(
  geoFile: string, stations: readonly Station[], targets: readonly [number, number, number][], p: VantageParams, los: Los,
): Promise<{ sight: Sight; rays: number }> {
  const workers = Math.min(availableParallelism(), 8, Math.ceil(stations.length / 250));
  if (workers <= 1) return { sight: computeSight(stations, targets, p, los), rays: los.stats.rays };
  const workerUrl = new URL('./sight-worker.ts', import.meta.url);
  const chunk = Math.ceil(stations.length / workers);
  const parts = await Promise.all(Array.from({ length: workers }, (_, w) => {
    const slice = stations.slice(w * chunk, Math.min(stations.length, (w + 1) * chunk));
    if (slice.length === 0) return Promise.resolve({ see: [] as Uint8Array[], hull: [] as Uint8Array[], rays: 0 });
    return new Promise<{ see: Uint8Array[]; hull: Uint8Array[]; rays: number }>((resolve, reject) => {
      const wk = new Worker(workerUrl, { workerData: { geoFile, stations: slice, targets, params: p } });
      wk.once('message', resolve);
      wk.once('error', reject);
    });
  }));
  return {
    sight: { see: parts.flatMap((q) => q.see), hull: parts.flatMap((q) => q.hull) },
    rays: parts.reduce((acc, q) => acc + q.rays, 0),
  };
}

const repoRoot = resolve(import.meta.dirname, '../../..');

function variantInputsKey(caps: readonly PoiPoint[], slots: readonly SpawnSlot[], areas: readonly PoiBattleArea[]): string {
  return JSON.stringify({
    c: caps.map((c) => [c.x, c.z, c.radius]),
    s: [...slots].sort((a, b) => (a.army - b.army) || (a.x - b.x) || (a.z - b.z)).map((s) => [s.army, s.x, s.z]),
    a: [...areas].sort((a, b) => (a.minX - b.minX) || (a.minZ - b.minZ)).map((a) => [a.minX, a.minZ, a.maxX, a.maxZ]),
  });
}

async function bakeOne(
  ctx: {
    nav: NavPack; grid: WalkGrid; los: Los; geoFile: string; p: VantageParams;
    pois: { captureZones: PoiPoint[]; spawnSlots: SpawnSlot[]; battleAreas: PoiBattleArea[] };
    level: string; lap: (what: string) => void;
  },
  mission: string,
  variant: string,
  wantJson: boolean,
  wantBin: boolean,
): Promise<{ jsonText: string | undefined; binBytes: Uint8Array | undefined; key: string }> {
  const { nav, grid, los, geoFile, p, pois, level, lap } = ctx;
  const caps = forVariant(pois.captureZones, mission, variant).sort((a, b) => a.name.localeCompare(b.name));
  const slots = forVariant(pois.spawnSlots, mission, variant);
  const areas = forVariant(pois.battleAreas, mission, variant);
  const key = variantInputsKey(caps, slots, areas);
  const box = missionBattleBox(nav, areas, caps, slots, p.battleAreaMarginM);
  const targets = new Targets(los, p.routeSampleM / 2);
  const zones = caps.map((c) => {
    const ids = [targets.add(c.x, c.z, false)];
    for (const frac of [0.5, 0.9]) {
      for (let k = 0; k < p.capRingPoints; k++) {
        const a = (k / p.capRingPoints) * Math.PI * 2;
        ids.push(targets.add(c.x + Math.cos(a) * c.radius * frac, c.z + Math.sin(a) * c.radius * frac, false));
      }
    }
    return { name: c.name, x: c.x, y: los.height(c.x, c.z), z: c.z, radius: c.radius, targets: ids };
  });
  const routes: { army: number; zone: number; lengthM: number; targets: number[]; line: [number, number][]; cells: number[] }[] = [];
  const routePts: [number, number, number][] = [];
  for (const army of [1, 2]) {
    const bases = spawnBases(slots, army);
    caps.forEach((c, zi) => {
      const goal = nearestWalkable(grid, c.x, c.z, c.radius);
      if (goal < 0) return;
      for (const r of armyRoutes(grid, bases, goal, p)) {
        const { ids, line } = sampleRoute(grid, r, targets, p);
        routes.push({ army, zone: zi, lengthM: Math.round(pathLength(grid, r)), targets: ids, line, cells: r });
        for (const id of ids) routePts.push(targets.points[id]!);
      }
    });
  }
  lap(`${mission}.${variant || 'default'}: routes ${routes.length}, targets ${targets.points.length}, area ${Math.round(box.maxX - box.minX)}x${Math.round(box.maxZ - box.minZ)} m`);

  const stations = pickStations(nav, grid, box, caps as readonly Zone[], routePts, p, los);
  lap(`${mission}.${variant || 'default'}: places ${stations.length}`);
  const { sight, rays } = await computeSightParallel(geoFile, stations, targets.points, p, los);
  lap(`${mission}.${variant || 'default'}: sight (${rays} rays)`);
  const retreat = findRetreats(stations, targets.points, sight, grid, p, los);
  lap(`${mission}.${variant || 'default'}: retreats`);

  let jsonText: string | undefined;
  if (wantJson) {
    const b64 = (b: Uint8Array): string => Buffer.from(b).toString('base64');
    const r1 = (v: number): number => Math.round(v * 10) / 10;
    const doc = {
      version: 1, level, mission, variant, params: p,
      area: [r1(box.minX), r1(box.minZ), r1(box.maxX), r1(box.maxZ)],
      zones,
      routes: routes.map(({ army, zone, lengthM, targets: tIds, line }) => ({ army, zone, lengthM, targets: tIds, line })),
      targets: targets.points.map(([x, y, z]) => [r1(x), r1(y), r1(z)]),
      stations: stations.map((s, i) => ({
        x: r1(s.x), y: r1(s.y), z: r1(s.z), kind: s.kind, cover: s.cover,
        see: b64(sight.see[i]!), hull: b64(sight.hull[i]!),
        retreat: retreat.idx[i], retreatM: r1(retreat.dist[i]!),
        ...(retreat.lines[i] ? { retreatLine: retreat.lines[i]!.map(([lx, lz]) => [r1(lx), r1(lz)]) } : {}),
      })),
    };
    jsonText = JSON.stringify(doc);
  }

  let binBytes: Uint8Array | undefined;
  if (wantBin) {
    binBytes = buildWtovant({
      nav, grid, los, params: p, box, slots, zones, routes, targets: targets.points, stations, sight, retreat,
    });
    verifyWtovantBytes(binBytes);
  }
  return { jsonText, binBytes, key };
}

function writeAndSyncBin(mapsDir: string, filename: string, bytes: Uint8Array, lap: (what: string) => void): void {
  const outPath = join(mapsDir, 'vantage', filename);
  mkdirSync(dirname(outPath), { recursive: true });
  writeFileSync(outPath, bytes);
  lap(`wrote ${outPath} (${(bytes.byteLength / 1024).toFixed(0)} KB)`);
  const mapNavMaps = join(repoRoot, 'build/map-nav/maps');
  if (existsSync(mapNavMaps) && resolve(mapNavMaps) !== resolve(mapsDir)) {
    const syncPath = join(mapNavMaps, 'vantage', filename);
    mkdirSync(dirname(syncPath), { recursive: true });
    writeFileSync(syncPath, bytes);
    lap(`synced ${syncPath}`);
  }
}

async function main(): Promise<void> {
  const { values } = parseArgs({ options: {
    maps: { type: 'string' }, geo: { type: 'string' }, pois: { type: 'string' },
    level: { type: 'string' }, mission: { type: 'string' },
    variant: { type: 'string', default: '' }, out: { type: 'string' },
    bin: { type: 'boolean', default: false },
  } });
  const { maps, geo, level, mission, out, bin } = values;
  if (!maps || !geo || !level || !mission || (!out && !bin)) {
    throw new Error('usage: bake-vantage.mts --maps <dir> --geo <dir> --level <l> --mission <m[,m2]|all> [--variant <tag[,tag2]>] [--out <file> | --bin]');
  }
  const p = readParams();
  const t0 = Date.now();
  const lap = (what: string): void => console.log(`${what}: ${((Date.now() - t0) / 1000).toFixed(1)} s`);
  const nav = readNavPack(readFileSync(join(maps, `${level}.wtonav`)));
  const poisFile = values.pois ?? join(maps, `${level}.pois.json`);
  const poisRaw = JSON.parse(readFileSync(poisFile, 'utf8')) as {
    captureZones: PoiPoint[]; spawnSlots?: SpawnSlot[]; battleAreas?: PoiBattleArea[];
  };
  if (!poisRaw.spawnSlots) throw new Error(`${level}.pois.json has no spawnSlots; rerun tools/navgen/mission-bounds.mts`);
  const pois = { captureZones: poisRaw.captureZones, spawnSlots: poisRaw.spawnSlots, battleAreas: poisRaw.battleAreas ?? [] };
  const geoFile = join(geo, `${level}.wtogeo`);
  const los = buildLos(readGeo(readFileSync(geoFile)));
  const grid = buildWalkGrid(nav, 1, p.walkGridCellM);
  keepMainRegion(grid);
  lap('loaded');

  const ctx = { nav, grid, los, geoFile, p, pois, level, lap };

  if (out) {
    const wantBin = bin || out.endsWith('.wtovant');
    const res = await bakeOne(ctx, mission, values.variant!, !wantBin, wantBin);
    mkdirSync(dirname(out), { recursive: true });
    if (wantBin && res.binBytes) {
      writeFileSync(out, res.binBytes);
      lap(`wrote ${out} (${(res.binBytes.byteLength / 1024).toFixed(0)} KB)`);
    } else if (res.jsonText !== undefined) {
      writeFileSync(out, res.jsonText);
      lap(`wrote ${out} (${(res.jsonText.length / 1048576).toFixed(1)} MB)`);
    }
    return;
  }

  const allMissions = [...new Set(pois.captureZones.map((c) => c.mission))].sort();
  const missions = mission === 'all' ? allMissions : mission.split(',').map((m) => m.trim()).filter(Boolean);
  const variants = values.variant
    ? values.variant.split(',').map((v) => v.trim()).filter(Boolean)
    : ['arcade', 'realistic', 'hardcore'];

  for (const m of missions) {
    const cache = new Map<string, Uint8Array>();
    for (const v of variants) {
      const caps = forVariant(pois.captureZones, m, v).sort((a, b) => a.name.localeCompare(b.name));
      const slots = forVariant(pois.spawnSlots, m, v);
      if (caps.length === 0 || slots.length === 0) continue;
      const areas = forVariant(pois.battleAreas ?? [], m, v);
      const key = variantInputsKey(caps, slots, areas);
      let bytes = cache.get(key);
      if (!bytes) {
        const res = await bakeOne(ctx, m, v, false, true);
        bytes = res.binBytes!;
        cache.set(key, bytes);
      } else {
        lap(`${m}.${v}: reused identical variant bake`);
      }
      writeAndSyncBin(maps, `${level}.${m}.${v}.wtovant`, bytes, lap);
    }
  }
}

void main();
