/**
 * Compact little-endian binary `.wtovant` format (`magic = "WTOV"`, `version = 2`) for runtime
 * tactical route and vantage-post queries (`native/wto-nav/wto_nav_format.h`).
 */
import type { NavPack } from '../../../packages/ground-sim/src/index.ts';
import { cellOf, centreOf, nearestWalkable, type WalkGrid } from './grid.ts';
import type { Los } from './los.ts';
import {
  STATION_COVER,
  STATION_GROUND,
  STATION_HULL_DOWN,
  STATION_PEEK,
  type BattleBox,
  type Retreats,
  type Sight,
  type Station,
  type VantageParams,
} from './stations.ts';

export const WTOVANT_MAGIC = 'WTOV';
export const WTOVANT_VERSION = 2;
export const WTOVANT_MAX_ROUTE_PTS = 24;
export const WTOVANT_MAX_RETREAT_PTS = 4;
const WTOVANT_METRIC_BYTES = 16;

export interface BakeZoneInfo {
  readonly name: string;
  readonly x: number;
  readonly y: number;
  readonly z: number;
  readonly radius: number;
  readonly targets: readonly number[];
}

export interface BakeRouteInfo {
  readonly army: number;
  readonly zone: number;
  readonly lengthM: number;
  readonly targets: readonly number[];
  readonly cells: readonly number[];
}

export interface BakeSpawnSlot {
  readonly army: number;
  readonly x: number;
  readonly z: number;
}

export interface WtovantBuildInput {
  readonly nav: NavPack;
  readonly grid: WalkGrid;
  readonly los: Los;
  readonly params: VantageParams;
  readonly box: BattleBox;
  readonly slots: readonly BakeSpawnSlot[];
  readonly zones: readonly BakeZoneInfo[];
  readonly routes: readonly BakeRouteInfo[];
  readonly targets: readonly [number, number, number][];
  readonly stations: readonly Station[];
  readonly sight: Sight;
  readonly retreat: Retreats;
}

function rdp2d(pts: readonly [number, number][], tolM: number): [number, number][] {
  if (pts.length <= 2) return [...pts];
  const keep = new Uint8Array(pts.length);
  keep[0] = 1;
  keep[pts.length - 1] = 1;
  const tolSq = tolM * tolM;
  const stack: [number, number][] = [[0, pts.length - 1]];
  while (stack.length > 0) {
    const [a, b] = stack.pop()!;
    const [ax, az] = pts[a]!;
    const [bx, bz] = pts[b]!;
    const dx = bx - ax;
    const dz = bz - az;
    const lenSq = dx * dx + dz * dz;
    let bestSq = -1;
    let split = -1;
    for (let i = a + 1; i < b; i++) {
      const [px, pz] = pts[i]!;
      const t = lenSq > 0 ? Math.max(0, Math.min(1, ((px - ax) * dx + (pz - az) * dz) / lenSq)) : 0;
      const dSq = (px - (ax + t * dx)) ** 2 + (pz - (az + t * dz)) ** 2;
      if (dSq > bestSq) {
        bestSq = dSq;
        split = i;
      }
    }
    if (bestSq > tolSq && split > a) {
      keep[split] = 1;
      stack.push([a, split], [split, b]);
    }
  }
  return pts.filter((_, i) => keep[i] === 1);
}

/** Simplifies a grid route to `<= 24` ground `(x, y, z)` points while preserving turns and intermediate corridor anchors. */
export function simplifyRoute3D(
  grid: WalkGrid,
  cells: readonly number[],
  los: Los,
  maxPts = WTOVANT_MAX_ROUTE_PTS,
): [number, number, number][] {
  if (cells.length === 0) return [];
  const raw: [number, number][] = cells.map((c) => centreOf(grid, c));
  if (raw.length === 1) {
    const [x, z] = raw[0]!;
    return [[x, los.height(x, z), z]];
  }
  let tol = 2.5;
  let simp = rdp2d(raw, tol);
  while (simp.length > maxPts && tol < 512) {
    tol *= 1.35;
    simp = rdp2d(raw, tol);
  }
  if (simp.length > maxPts) {
    const picked: [number, number][] = [];
    for (let k = 0; k < maxPts; k++) {
      const idx = Math.round((k * (simp.length - 1)) / (maxPts - 1));
      picked.push(simp[idx]!);
    }
    simp = picked;
  }
  return simp.map(([x, z]) => [x, los.height(x, z), z]);
}

function pointAlongPolyline(line: readonly [number, number][], targetDistM: number): [number, number] | undefined {
  if (line.length < 2) return undefined;
  let acc = 0;
  for (let i = 1; i < line.length; i++) {
    const [ax, az] = line[i - 1]!;
    const [bx, bz] = line[i]!;
    const seg = Math.hypot(bx - ax, bz - az);
    if (seg <= 1e-4) continue;
    if (acc + seg >= targetDistM) {
      const t = (targetDistM - acc) / seg;
      return [ax + (bx - ax) * t, az + (bz - az) * t];
    }
    acc += seg;
  }
  return line[line.length - 1];
}

function isWalkableStep(grid: WalkGrid, ax: number, az: number, bx: number, bz: number): [number, number] | undefined {
  const midCell = cellOf(grid, (ax + bx) * 0.5, (az + bz) * 0.5);
  if (midCell < 0 || !grid.walk[midCell]) return undefined;
  const endCell = cellOf(grid, bx, bz);
  if (endCell >= 0 && grid.walk[endCell]) return [bx, bz];
  const near = nearestWalkable(grid, bx, bz, grid.cellM * 0.75);
  if (near < 0) return undefined;
  return centreOf(grid, near);
}

/**
 * Diagonal-safe pullback spot `hide[3]`:
 * - Corner-peek (`kind == 3`) or cover (`kind == 1`): shift `cover.pos` ~3.5-4.5 m back along
 *   `-coverDir` when walkable on `WalkGrid` (diagonal ~35-50 deg sidescrape instead of 90 deg broadside),
 *   else fallback to `retreatLine` (~5 m) or `cover.pos`.
 * - Hull-down (`kind == 2`): first retreat waypoint ~7-10 m back along `retreatLine`, else
 *   `cover.pos + retreatDir * 7.5 m` snapped to walkable grid.
 * - Ground (`kind == 0`): ~8 m along `retreatLine`, else `s.pos`.
 */
export function computeStationHide(
  s: Station,
  nav: NavPack,
  grid: WalkGrid,
  los: Los,
  retreatLine: readonly [number, number][] | undefined,
): [number, number, number] {
  if ((s.kind === STATION_PEEK || s.kind === STATION_COVER) && s.cover >= 0 && s.cover < nav.covers.length) {
    const c = nav.covers[s.cover]!;
    const cdx = c.coverDir[0];
    const cdz = c.coverDir[1];
    for (const backM of [4.0, 3.5, 4.5]) {
      const tx = c.pos[0] - cdx * backM;
      const tz = c.pos[2] - cdz * backM;
      const hit = isWalkableStep(grid, c.pos[0], c.pos[2], tx, tz);
      if (hit) return [hit[0], los.height(hit[0], hit[1]), hit[1]];
    }
    if (retreatLine && retreatLine.length >= 2) {
      const pt = pointAlongPolyline(retreatLine, 5.5);
      if (pt) return [pt[0], los.height(pt[0], pt[1]), pt[1]];
    }
    return [c.pos[0], c.pos[1], c.pos[2]];
  }
  if (s.kind === STATION_HULL_DOWN) {
    if (retreatLine && retreatLine.length >= 2) {
      for (const dBack of [8.5, 12.0, 16.0]) {
        const pt = pointAlongPolyline(retreatLine, dBack);
        if (pt && Math.hypot(pt[0] - s.x, pt[1] - s.z) >= 4.0) {
          return [pt[0], los.height(pt[0], pt[1]), pt[1]];
        }
      }
      const last = retreatLine[retreatLine.length - 1]!;
      if (Math.hypot(last[0] - s.x, last[1] - s.z) >= 3.5) {
        return [last[0], los.height(last[0], last[1]), last[1]];
      }
    }
    if (s.cover >= 0 && s.cover < nav.covers.length) {
      const c = nav.covers[s.cover]!;
      const tx = c.pos[0] + c.retreatDir[0] * 7.5;
      const tz = c.pos[2] + c.retreatDir[1] * 7.5;
      const near = nearestWalkable(grid, tx, tz, 4.0);
      if (near >= 0) {
        const [wx, wz] = centreOf(grid, near);
        return [wx, los.height(wx, wz), wz];
      }
      return [tx, los.height(tx, tz), tz];
    }
  }
  if (retreatLine && retreatLine.length >= 2) {
    const pt = pointAlongPolyline(retreatLine, 8.5);
    if (pt) return [pt[0], los.height(pt[0], pt[1]), pt[1]];
  }
  return [s.x, s.y, s.z];
}

/** Up to 4 retreat waypoints (excluding the starting station itself) with world `y`. */
export function simplifyRetreatPts(
  retreatLine: readonly [number, number][] | undefined,
  los: Los,
  maxPts = WTOVANT_MAX_RETREAT_PTS,
): [number, number, number][] {
  if (!retreatLine || retreatLine.length < 2) return [];
  let simp: [number, number][] = [...retreatLine];
  let tol = 0.8;
  while (simp.length - 1 > maxPts && tol < 128) {
    simp = rdp2d(retreatLine, tol);
    tol *= 1.4;
  }
  let tail = simp.slice(1);
  if (tail.length > maxPts) {
    const picked: [number, number][] = [];
    for (let k = 0; k < maxPts; k++) {
      const idx = Math.round(((k + 1) * tail.length) / maxPts) - 1;
      picked.push(tail[Math.max(0, Math.min(tail.length - 1, idx))]!);
    }
    tail = picked;
  }
  return tail.map(([x, z]) => [x, los.height(x, z), z]);
}

function encodeYaw(rad: number): number {
  const scaled = Math.round((rad / Math.PI) * 32767);
  return Math.max(-32767, Math.min(32767, scaled));
}

function getBit(bits: Uint8Array, idx: number): boolean {
  return (((bits[idx >> 3] ?? 0) >> (idx & 7)) & 1) !== 0;
}

function popcount(bits: Uint8Array): number {
  let n = 0;
  for (const b of bits) {
    let v = b;
    while (v) {
      v &= v - 1;
      n++;
    }
  }
  return n;
}

function meanSpawn(slots: readonly BakeSpawnSlot[], army: number, los: Los): [number, number, number] {
  let sx = 0;
  let sz = 0;
  let n = 0;
  for (const s of slots) {
    if (s.army !== army) continue;
    sx += s.x;
    sz += s.z;
    n++;
  }
  if (n === 0) return [0, 0, 0];
  const mx = sx / n;
  const mz = sz / n;
  return [mx, los.height(mx, mz), mz];
}

export function buildWtovant(input: WtovantBuildInput): Uint8Array {
  const { nav, grid, los, params, box, slots, zones, routes, targets, stations, sight, retreat } = input;
  const zoneCount = zones.length;
  const routeCount = routes.length;

  // Group routes by (army, zone) to assign localRank 0..K-1 and distinct target lists.
  const routesByArmyZone = new Map<string, { localRank: number; route: BakeRouteInfo }[]>();
  const localRanks = new Uint8Array(routeCount);
  routes.forEach((r, idx) => {
    const key = `${r.army}:${r.zone}`;
    const list = routesByArmyZone.get(key) ?? [];
    const localRank = list.length;
    localRanks[idx] = localRank;
    list.push({ localRank, route: r });
    routesByArmyZone.set(key, list);
  });

  const distinctRouteTargetsByArmyZone = new Map<string, number[]>();
  const routeTangentsByArmyZone = new Map<string, Map<number, [number, number][]>>();
  for (const [key, list] of routesByArmyZone.entries()) {
    const set = new Set<number>();
    const tanMap = new Map<number, [number, number][]>();
    for (const item of list) {
      const tids = item.route.targets;
      let fallbackDir: [number, number] = [1, 0];
      if (item.route.cells.length >= 2) {
        const [sx0, sz0] = centreOf(grid, item.route.cells[0]!);
        const [sx1, sz1] = centreOf(grid, item.route.cells[item.route.cells.length - 1]!);
        const fl = Math.hypot(sx1 - sx0, sz1 - sz0);
        if (fl > 1e-3) fallbackDir = [(sx1 - sx0) / fl, (sz1 - sz0) / fl];
      }
      for (let k = 0; k < tids.length; k++) {
        const tid = tids[k]!;
        set.add(tid);
        const prevTid = tids[Math.max(0, k - 1)]!;
        const nextTid = tids[Math.min(tids.length - 1, k + 1)]!;
        const [ax, , az] = targets[prevTid]!;
        const [bx, , bz] = targets[nextTid]!;
        const tl = Math.hypot(bx - ax, bz - az);
        const dir: [number, number] = tl > 1e-3 ? [(bx - ax) / tl, (bz - az) / tl] : fallbackDir;
        const arr = tanMap.get(tid);
        if (arr) arr.push(dir);
        else tanMap.set(tid, [dir]);
      }
    }
    distinctRouteTargetsByArmyZone.set(key, [...set]);
    routeTangentsByArmyZone.set(key, tanMap);
  }
  const allArmyRouteTargets = new Map<number, number[]>();
  for (const army of [1, 2]) {
    const set = new Set<number>();
    for (const r of routes) if (r.army === army) for (const t of r.targets) set.add(t);
    allArmyRouteTargets.set(army, [...set]);
  }
  const unionTargetsByZoneEnemy = new Map<string, number[]>();
  for (let zi = 0; zi < zoneCount; zi++) {
    for (const ea of [1, 2]) {
      const set = new Set<number>(zones[zi]!.targets);
      for (const t of distinctRouteTargetsByArmyZone.get(`${ea}:${zi}`) ?? []) set.add(t);
      unionTargetsByZoneEnemy.set(`${zi}:${ea}`, [...set]);
    }
  }

  // Keep all cover/hull-down/peek stations plus any ground station that sees at least 1 target.
  const keptIndices: number[] = [];
  const totalSeeCounts = sight.see.map(popcount);
  stations.forEach((s, i) => {
    if (s.kind !== STATION_GROUND || totalSeeCounts[i]! > 0) keptIndices.push(i);
  });

  const stationCount = keptIndices.length;
  const retreatPool: [number, number, number][] = [];
  const stationRecords: {
    s: Station;
    origIdx: number;
    hide: [number, number, number];
    retreatFirst: number;
    retreatLen: number;
    seenYaw: number;
  }[] = [];

  for (const origIdx of keptIndices) {
    const rawS = stations[origIdx]!;
    const cnt = totalSeeCounts[origIdx]!;
    let s = rawS;
    if (rawS.kind === STATION_GROUND && cnt >= 3) {
      const sb = sight.see[origIdx]!;
      const hb = sight.hull[origIdx]!;
      let hidden = 0;
      for (let t = 0; t < targets.length; t++) {
        if (getBit(sb, t) && !getBit(hb, t)) hidden++;
      }
      if (hidden / cnt >= 0.65) {
        s = { ...rawS, kind: STATION_HULL_DOWN };
      }
    }
    const rLine = retreat.lines[origIdx];
    const hide = computeStationHide(s, nav, grid, los, rLine);
    const rPts = simplifyRetreatPts(rLine, los, WTOVANT_MAX_RETREAT_PTS);
    const retreatFirst = retreatPool.length;
    for (const pt of rPts) retreatPool.push(pt);

    let seenYaw = -32768;
    if (cnt > 0) {
      const sb = sight.see[origIdx]!;
      let mx = 0;
      let mz = 0;
      for (let t = 0; t < targets.length; t++) {
        if (!getBit(sb, t)) continue;
        const [tx, , tz] = targets[t]!;
        const d = Math.hypot(tx - s.x, tz - s.z);
        if (d > 1e-3) {
          mx += (tx - s.x) / d;
          mz += (tz - s.z) / d;
        }
      }
      if (Math.hypot(mx / cnt, mz / cnt) >= 0.25) {
        seenYaw = encodeYaw(Math.atan2(mz, mx));
      }
    }
    stationRecords.push({ s, origIdx, hide, retreatFirst, retreatLen: rPts.length, seenYaw });
  }

  const retreatPointCount = retreatPool.length;
  const headerBytes = 64;
  const zonesBytes = zoneCount * 20;
  const routesBytes = routeCount * 296;
  const stationsBytes = stationCount * 36;
  const metricsCount = stationCount * zoneCount * 2;
  const metricsBytes = metricsCount * WTOVANT_METRIC_BYTES;
  const retreatBytes = retreatPointCount * 12;
  const totalBytes = headerBytes + zonesBytes + routesBytes + stationsBytes + metricsBytes + retreatBytes;

  const buf = new ArrayBuffer(totalBytes);
  const view = new DataView(buf);
  const u8 = new Uint8Array(buf);
  let off = 0;

  // 1. WtoVantHeader (64 bytes)
  for (let i = 0; i < 4; i++) u8[off + i] = WTOVANT_MAGIC.charCodeAt(i);
  off += 4;
  view.setUint32(off, WTOVANT_VERSION, true); off += 4;
  view.setFloat32(off, box.minX, true); off += 4;
  view.setFloat32(off, box.minZ, true); off += 4;
  view.setFloat32(off, box.maxX, true); off += 4;
  view.setFloat32(off, box.maxZ, true); off += 4;
  for (const army of [1, 2]) {
    const sp = meanSpawn(slots, army, los);
    view.setFloat32(off, sp[0], true); off += 4;
    view.setFloat32(off, sp[1], true); off += 4;
    view.setFloat32(off, sp[2], true); off += 4;
  }
  view.setUint32(off, zoneCount, true); off += 4;
  view.setUint32(off, routeCount, true); off += 4;
  view.setUint32(off, stationCount, true); off += 4;
  view.setUint32(off, retreatPointCount, true); off += 4;

  // 2. WtoVantZone[zoneCount] (20 bytes each)
  for (const z of zones) {
    view.setFloat32(off, z.x, true); off += 4;
    view.setFloat32(off, z.y, true); off += 4;
    view.setFloat32(off, z.z, true); off += 4;
    view.setFloat32(off, z.radius, true); off += 4;
    view.setUint16(off, Math.min(65535, z.targets.length), true); off += 2;
    view.setUint16(off, 0, true); off += 2;
  }

  // 3. WtoVantRoute[routeCount] (296 bytes each)
  routes.forEach((r, ri) => {
    const pts = simplifyRoute3D(grid, r.cells, los, WTOVANT_MAX_ROUTE_PTS);
    view.setUint8(off, r.army); off += 1;
    view.setUint8(off, r.zone); off += 1;
    view.setUint8(off, pts.length); off += 1;
    view.setUint8(off, localRanks[ri]!); off += 1;
    view.setFloat32(off, r.lengthM, true); off += 4;
    for (let k = 0; k < WTOVANT_MAX_ROUTE_PTS; k++) {
      const pt = pts[k] ?? [0, 0, 0];
      view.setFloat32(off, pt[0], true); off += 4;
      view.setFloat32(off, pt[1], true); off += 4;
      view.setFloat32(off, pt[2], true); off += 4;
    }
  });

  // 4. WtoVantStation[stationCount] (36 bytes each)
  for (const rec of stationRecords) {
    view.setFloat32(off, rec.s.x, true); off += 4;
    view.setFloat32(off, rec.s.y, true); off += 4;
    view.setFloat32(off, rec.s.z, true); off += 4;
    view.setFloat32(off, rec.hide[0], true); off += 4;
    view.setFloat32(off, rec.hide[1], true); off += 4;
    view.setFloat32(off, rec.hide[2], true); off += 4;
    view.setUint8(off, rec.s.kind); off += 1;
    view.setUint8(off, rec.retreatLen); off += 1;
    view.setInt16(off, rec.seenYaw, true); off += 2;
    view.setInt32(off, rec.s.cover, true); off += 4;
    view.setUint32(off, rec.retreatFirst, true); off += 4;
  }

  // 5. WtoVantMetric[stationCount * zoneCount * 2] (12 bytes each)
  const exposeRangeSq = Math.min(params.maxSightM, 1200) ** 2;
  const maxSightSq = params.maxSightM ** 2;

  for (const rec of stationRecords) {
    const sb = sight.see[rec.origIdx]!;
    const hb = sight.hull[rec.origIdx]!;
    const sx = rec.s.x;
    const sz = rec.s.z;

    // Precompute exposedFrac per enemyArmy (1 and 2) against in-range enemy route points.
    const exposedByArmy: [number, number] = [0, 0];
    for (const ea of [1, 2] as const) {
      const allT = allArmyRouteTargets.get(ea) ?? [];
      let inRange = 0;
      let hullExposed = 0;
      for (const tid of allT) {
        const [tx, , tz] = targets[tid]!;
        const dSq = (tx - sx) ** 2 + (tz - sz) ** 2;
        if (dSq <= exposeRangeSq) {
          inRange++;
          if (getBit(hb, tid)) hullExposed++;
        }
      }
      if (inRange === 0) {
        for (const tid of allT) {
          const [tx, , tz] = targets[tid]!;
          if ((tx - sx) ** 2 + (tz - sz) ** 2 <= maxSightSq) {
            inRange++;
            if (getBit(hb, tid)) hullExposed++;
          }
        }
      }
      exposedByArmy[ea - 1] = inRange > 0 ? Math.min(255, Math.round((hullExposed * 255) / inRange)) : 0;
    }

    for (let zi = 0; zi < zoneCount; zi++) {
      const z = zones[zi]!;
      let seenCap = 0;
      for (const tid of z.targets) if (getBit(sb, tid)) seenCap++;
      const zoneSeeFrac = z.targets.length > 0 ? Math.min(255, Math.round((seenCap * 255) / z.targets.length)) : 0;

      for (const ea of [1, 2] as const) {
        const rList = routesByArmyZone.get(`${ea}:${zi}`) ?? [];
        let bestEnemyRouteIdx = -1;
        let bestRouteSee = 0;
        let routeMask = 0;
        let routeSeeNibbles = 0;

        for (const item of rList) {
          let cnt = 0;
          for (const tid of item.route.targets) if (getBit(sb, tid)) cnt++;
          if (cnt > bestRouteSee) {
            bestRouteSee = cnt;
            bestEnemyRouteIdx = item.localRank;
          }
          if (cnt >= 2 && item.localRank < 8) routeMask |= 1 << item.localRank;
          if (item.localRank < 4) {
            routeSeeNibbles |= Math.min(15, cnt) << (item.localRank * 4);
          }
        }

        const rTargets = distinctRouteTargetsByArmyZone.get(`${ea}:${zi}`) ?? [];
        const rTangents = routeTangentsByArmyZone.get(`${ea}:${zi}`);
        let routeSeeCount = 0;
        let distSum = 0;
        let routeYsum = 0;
        const seenSins: number[] = [];
        for (const tid of rTargets) {
          if (!getBit(sb, tid)) continue;
          routeSeeCount++;
          const [tx, ty, tz] = targets[tid]!;
          const dist = Math.hypot(tx - sx, tz - sz);
          distSum += dist;
          routeYsum += ty;
          if (dist > 1e-3 && rTangents) {
            const ux = (tx - sx) / dist;
            const uz = (tz - sz) / dist;
            let bestSin = 0;
            for (const [rx, rz] of rTangents.get(tid) ?? []) {
              const sinVal = Math.min(1, Math.abs(ux * rz - uz * rx));
              if (sinVal > bestSin) bestSin = sinVal;
            }
            seenSins.push(bestSin);
          }
        }
        const routeMeanDistM = routeSeeCount > 0 ? Math.min(65535, Math.round(distSum / routeSeeCount)) : 0;
        let crossfireSin = 0;
        if (seenSins.length > 0) {
          if (seenSins.length >= 4) seenSins.sort((a, b) => b - a);
          const topK = seenSins.length >= 4 ? Math.ceil(seenSins.length * 0.5) : seenSins.length;
          let sinSum = 0;
          for (let k = 0; k < topK; k++) sinSum += seenSins[k]!;
          crossfireSin = Math.min(255, Math.round((sinSum / topK) * 255));
        }

        const unionT = unionTargetsByZoneEnemy.get(`${zi}:${ea}`) ?? [];
        let seenUnion = 0;
        let hiddenHull = 0;
        let cx = 0;
        let cy = 0;
        let cz = 0;
        for (const tid of unionT) {
          if (!getBit(sb, tid)) continue;
          seenUnion++;
          if (!getBit(hb, tid)) hiddenHull++;
          const [tx, ty, tz] = targets[tid]!;
          cx += tx;
          cy += ty;
          cz += tz;
        }
        const hullDownFrac = seenUnion > 0 ? Math.min(255, Math.round((hiddenHull * 255) / seenUnion)) : 0;
        const watchDx = seenUnion > 0 ? cx / seenUnion - sx : z.x - sx;
        const watchDz = seenUnion > 0 ? cz / seenUnion - sz : z.z - sz;
        const watchYaw = Math.hypot(watchDx, watchDz) > 1e-3 ? encodeYaw(Math.atan2(watchDz, watchDx)) : 0;
        let elevAdvHalfM = 0;
        if (routeSeeCount > 0) {
          elevAdvHalfM = Math.max(-120, Math.min(120, Math.round((rec.s.y - routeYsum / routeSeeCount) * 2.0)));
        } else if (seenUnion > 0) {
          elevAdvHalfM = Math.max(-120, Math.min(120, Math.round((rec.s.y - cy / seenUnion) * 2.0)));
        }

        view.setUint8(off, zoneSeeFrac); off += 1;
        view.setInt8(off, bestEnemyRouteIdx); off += 1;
        view.setUint8(off, Math.min(255, routeSeeCount)); off += 1;
        view.setUint8(off, routeMask); off += 1;
        view.setUint8(off, hullDownFrac); off += 1;
        view.setUint8(off, exposedByArmy[ea - 1]!); off += 1;
        view.setUint16(off, routeMeanDistM, true); off += 2;
        view.setInt16(off, watchYaw, true); off += 2;
        view.setUint16(off, routeSeeNibbles, true); off += 2;
        view.setUint8(off, crossfireSin); off += 1;
        view.setInt8(off, elevAdvHalfM); off += 1;
        view.setUint16(off, 0, true); off += 2;
      }
    }
  }

  // 6. Retreat waypoint pool (12 bytes per float3)
  for (const [rx, ry, rz] of retreatPool) {
    view.setFloat32(off, rx, true); off += 4;
    view.setFloat32(off, ry, true); off += 4;
    view.setFloat32(off, rz, true); off += 4;
  }

  if (off !== totalBytes) throw new Error(`wtovant size mismatch: wrote ${off} vs expected ${totalBytes}`);
  return u8;
}

export function verifyWtovantBytes(bytes: Uint8Array): {
  zoneCount: number;
  routeCount: number;
  stationCount: number;
  retreatPointCount: number;
} {
  if (bytes.byteLength < 64) throw new Error('Truncated .wtovant header');
  const magic = String.fromCharCode(bytes[0]!, bytes[1]!, bytes[2]!, bytes[3]!);
  if (magic !== WTOVANT_MAGIC) throw new Error(`Invalid .wtovant magic: ${magic}`);
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const version = view.getUint32(4, true);
  if (version !== WTOVANT_VERSION) throw new Error(`Unsupported .wtovant version: ${version}`);
  const zoneCount = view.getUint32(48, true);
  const routeCount = view.getUint32(52, true);
  const stationCount = view.getUint32(56, true);
  const retreatPointCount = view.getUint32(60, true);
  const expected = 64 + zoneCount * 20 + routeCount * 296 + stationCount * 36 + stationCount * zoneCount * 2 * WTOVANT_METRIC_BYTES + retreatPointCount * 12;
  if (bytes.byteLength !== expected) {
    throw new Error(`Corrupt .wtovant length: got ${bytes.byteLength}, expected ${expected}`);
  }
  return { zoneCount, routeCount, stationCount, retreatPointCount };
}
