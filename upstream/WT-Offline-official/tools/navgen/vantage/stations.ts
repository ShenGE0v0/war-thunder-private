/**
 * The vantage bake's places and what they see. Targets are points a place may want to see: inside
 * the capture zones and along the approach routes. For every place the bake records which targets
 * it sees from gun height (`see`), which of those see its hull (`hull`), and the nearest walkable
 * place out of their sight (`retreat`).
 */
import type { NavPack } from '../../../packages/ground-sim/src/index.ts';
import type { Los } from './los.ts';
import { centreOf, nearestWalkable, type WalkGrid } from './grid.ts';

export interface VantageParams {
  readonly walkGridCellM: number;
  readonly maxRoutes: number;
  readonly routeSeparationM: number;
  readonly routePenaltyMul: number;
  readonly routeMaxLengthRatio: number;
  readonly routeMaxSharedFrac: number;
  readonly routeSampleM: number;
  readonly capRingPoints: number;
  readonly battleAreaMarginM: number;
  readonly stationSpacingM: number;
  readonly outerSpacingM: number;
  readonly coreRadiusM: number;
  readonly routeCorridorM: number;
  readonly maxSightM: number;
  readonly gunHeightM: number;
  readonly targetHeightM: number;
  readonly hullHeightM: number;
  readonly retreatSearchM: number;
  readonly retreatMaxDetour: number;
  readonly retreatSeenFrac: number;
}

export const STATION_GROUND = 0;
export const STATION_COVER = 1;
export const STATION_HULL_DOWN = 2;
export const STATION_PEEK = 3;

export interface Station {
  readonly x: number;
  readonly y: number;
  readonly z: number;
  readonly kind: number;
  /** Index into the nav pack's covers for cover and peek places, else -1. */
  readonly cover: number;
  /** Cell on the main walkable grid. */
  readonly cell: number;
}

export interface Zone {
  readonly x: number;
  readonly z: number;
  readonly radius: number;
}

export interface BattleBox {
  readonly minX: number;
  readonly minZ: number;
  readonly maxX: number;
  readonly maxZ: number;
}

/**
 * Inside `box`, all cover points and peek spots on the main walkable mesh, plus open ground (off
 * roads, bridges, chokepoints and shallow water) every `stationSpacingM` near zones/routes and
 * every `outerSpacingM` farther out.
 */
export function pickStations(
  nav: NavPack, grid: WalkGrid, box: BattleBox, zones: readonly Zone[],
  routePoints: readonly [number, number, number][], p: VantageParams, los: Los,
): Station[] {
  const inBox = (x: number, z: number): boolean => x >= box.minX && x <= box.maxX && z >= box.minZ && z <= box.maxZ;
  const out: Station[] = [];
  const snapM = grid.cellM * 1.5;
  const coverHash = new Map<string, [number, number][]>();
  const hCell = 4;
  const addCover = (x: number, y: number, z: number, kind: number, cover: number): void => {
    if (!inBox(x, z)) return;
    const cell = nearestWalkable(grid, x, z, snapM);
    if (cell < 0) return;
    out.push({ x, y, z, kind, cover, cell });
    const k = `${Math.floor(x / hCell)},${Math.floor(z / hCell)}`;
    const list = coverHash.get(k);
    if (list) list.push([x, z]); else coverHash.set(k, [[x, z]]);
  };
  nav.covers.forEach((c, i) => {
    addCover(c.pos[0], c.pos[1], c.pos[2], c.kind === 2 ? STATION_HULL_DOWN : STATION_COVER, i);
    for (const peek of [c.peekLeft, c.peekRight]) if (peek) addCover(peek[0], peek[1], peek[2], STATION_PEEK, i);
  });
  const nearCover = (x: number, z: number): boolean => {
    const cx = Math.floor(x / hCell); const cz = Math.floor(z / hCell);
    for (let dz = -1; dz <= 1; dz++) for (let dx = -1; dx <= 1; dx++) {
      for (const [px, pz] of coverHash.get(`${cx + dx},${cz + dz}`) ?? []) {
        if ((px - x) ** 2 + (pz - z) ** 2 < 16) return true;
      }
    }
    return false;
  };
  const rCell = Math.max(16, p.routeCorridorM);
  const routeHash = new Map<string, [number, number][]>();
  for (const [rx, , rz] of routePoints) {
    const k = `${Math.floor(rx / rCell)},${Math.floor(rz / rCell)}`;
    const list = routeHash.get(k);
    if (list) list.push([rx, rz]); else routeHash.set(k, [[rx, rz]]);
  }
  const corrSq = p.routeCorridorM * p.routeCorridorM;
  const inCore = (x: number, z: number): boolean => {
    if (zones.some((c) => (c.x - x) ** 2 + (c.z - z) ** 2 <= p.coreRadiusM * p.coreRadiusM)) return true;
    const cx = Math.floor(x / rCell); const cz = Math.floor(z / rCell);
    for (let dz = -1; dz <= 1; dz++) for (let dx = -1; dx <= 1; dx++) {
      for (const [rx, rz] of routeHash.get(`${cx + dx},${cz + dz}`) ?? []) {
        if ((rx - x) ** 2 + (rz - z) ** 2 <= corrSq) return true;
      }
    }
    return false;
  };
  const step = Math.max(1, Math.round(p.stationSpacingM / grid.cellM));
  const outerMul = Math.max(1, Math.round(p.outerSpacingM / p.stationSpacingM));
  for (let gr = 0, r = 0; r < grid.rows; gr++, r += step) {
    for (let gc = 0, c = 0; c < grid.cols; gc++, c += step) {
      const cell = r * grid.cols + c;
      if (!grid.walk[cell] || grid.noStand[cell]) continue;
      const [x, z] = centreOf(grid, cell);
      if (!inBox(x, z) || nearCover(x, z)) continue;
      if (inCore(x, z) || (gr % outerMul === 0 && gc % outerMul === 0)) {
        out.push({ x, y: los.height(x, z), z, kind: STATION_GROUND, cover: -1, cell });
      }
    }
  }
  return out;
}

export interface Sight {
  /** Per place, a bit per target: seen from gun height. */
  readonly see: Uint8Array[];
  /** Per place, a bit per target: the target sees the hull. */
  readonly hull: Uint8Array[];
}

/** Sight between every place and every target within maxSightM. */
export function computeSight(stations: readonly Station[], targets: readonly [number, number, number][], p: VantageParams, los: Los): Sight {
  const bytes = Math.ceil(targets.length / 8);
  const see: Uint8Array[] = []; const hull: Uint8Array[] = [];
  const maxSq = p.maxSightM * p.maxSightM;
  for (const s of stations) {
    const sb = new Uint8Array(bytes); const hb = new Uint8Array(bytes);
    for (let t = 0; t < targets.length; t++) {
      const [tx, ty, tz] = targets[t]!;
      if ((tx - s.x) ** 2 + (tz - s.z) ** 2 > maxSq) continue;
      if (!los.clear(s.x, s.y + p.gunHeightM, s.z, tx, ty + p.targetHeightM, tz)) continue;
      sb[t >> 3]! |= 1 << (t & 7);
      if (los.clear(tx, ty + p.gunHeightM, tz, s.x, s.y + p.hullHeightM, s.z)) hb[t >> 3]! |= 1 << (t & 7);
    }
    see.push(sb); hull.push(hb);
  }
  return { see, hull };
}

function popcount(bits: Uint8Array): number {
  let n = 0;
  for (const b of bits) { let v = b; while (v) { v &= v - 1; n++; } }
  return n;
}

function shared(a: Uint8Array, b: Uint8Array): number {
  let n = 0;
  for (let i = 0; i < a.length; i++) { let v = a[i]! & b[i]!; while (v) { v &= v - 1; n++; } }
  return n;
}

/** Ramer-Douglas-Peucker simplification so straight segments collapse to endpoints and corners stay. */
function simplifyLine(pts: readonly [number, number][], tolM: number): [number, number][] {
  if (pts.length <= 2) return [...pts];
  const keep = new Uint8Array(pts.length);
  keep[0] = 1; keep[pts.length - 1] = 1;
  const tolSq = tolM * tolM;
  const stack: [number, number][] = [[0, pts.length - 1]];
  while (stack.length > 0) {
    const [a, b] = stack.pop()!;
    const [ax, az] = pts[a]!; const [bx, bz] = pts[b]!;
    const dx = bx - ax; const dz = bz - az; const lenSq = dx * dx + dz * dz;
    let bestSq = -1; let split = -1;
    for (let i = a + 1; i < b; i++) {
      const [px, pz] = pts[i]!;
      const t = lenSq > 0 ? Math.max(0, Math.min(1, ((px - ax) * dx + (pz - az) * dz) / lenSq)) : 0;
      const dSq = (px - (ax + t * dx)) ** 2 + (pz - (az + t * dz)) ** 2;
      if (dSq > bestSq) { bestSq = dSq; split = i; }
    }
    if (bestSq > tolSq && split > a) { keep[split] = 1; stack.push([a, split], [split, b]); }
  }
  return pts.filter((_, i) => keep[i] === 1);
}

/** Mean unit direction from a station toward the targets it sees, or [0, 0] when surrounded. */
function seenDirection(s: Station, seeBits: Uint8Array, targets: readonly [number, number, number][], count: number): [number, number] {
  if (count === 0) return [0, 0];
  let mx = 0; let mz = 0;
  for (let t = 0; t < targets.length; t++) {
    if (((seeBits[t >> 3] ?? 0) >> (t & 7) & 1) === 0) continue;
    const [tx, , tz] = targets[t]!;
    const d = Math.hypot(tx - s.x, tz - s.z);
    if (d > 1e-3) { mx += (tx - s.x) / d; mz += (tz - s.z) / d; }
  }
  const len = Math.hypot(mx / count, mz / count);
  return len >= 0.35 ? [mx / (count * len), mz / (count * len)] : [0, 0];
}

export interface Retreats {
  readonly idx: Int32Array;
  readonly dist: Float32Array;
  readonly lines: ([number, number][] | undefined)[];
}

/**
 * For each place that sees anything: the nearest walkable place within `retreatSearchM` of actual
 * travel (without wrapping around a building block or advancing toward the seen targets) that sees
 * at most `retreatSeenFrac` of the same targets, its travel distance, and the walkable polyline.
 * Open ground stations (`STATION_GROUND`) seeing >= 2 targets fall back to a reverse-slope spot
 * within 8..35 m away from the mean seen target direction where hull-seen count drops by >= 65%
 * (or elevation drops >= 1.2 m behind the crest blocking >= 65% of hull rays).
 */
export function findRetreats(
  stations: readonly Station[], targets: readonly [number, number, number][], sight: Sight, grid: WalkGrid, p: VantageParams,
  los?: Los,
): Retreats {
  const idx = new Int32Array(stations.length).fill(-1);
  const dist = new Float32Array(stations.length).fill(-1);
  const lines: ([number, number][] | undefined)[] = new Array(stations.length);
  const nCells = grid.cols * grid.rows;
  const head = new Int32Array(nCells).fill(-1);
  const next = new Int32Array(stations.length).fill(-1);
  stations.forEach((s, i) => { next[i] = head[s.cell]!; head[s.cell] = i; });
  const counts = sight.see.map(popcount);

  const gDist = new Float32Array(nCells).fill(Infinity);
  const prev = new Int32Array(nCells).fill(-1);
  const closed = new Uint8Array(nCells);
  const touched: number[] = [];
  const heap: number[] = []; const keys: number[] = [];
  const push = (cell: number, key: number): void => {
    heap.push(cell); keys.push(key);
    let i = heap.length - 1;
    while (i > 0) {
      const q = (i - 1) >> 1;
      if (keys[q]! <= keys[i]!) break;
      [heap[q], heap[i]] = [heap[i]!, heap[q]!]; [keys[q], keys[i]] = [keys[i]!, keys[q]!]; i = q;
    }
  };
  const pop = (): number => {
    const top = heap[0]!; const lastH = heap.pop()!; const lastK = keys.pop()!;
    if (heap.length > 0) {
      heap[0] = lastH; keys[0] = lastK;
      let i = 0;
      for (;;) {
        const l = 2 * i + 1; const r = l + 1; let m = i;
        if (l < heap.length && keys[l]! < keys[m]!) m = l;
        if (r < heap.length && keys[r]! < keys[m]!) m = r;
        if (m === i) break;
        [heap[m], heap[i]] = [heap[i]!, heap[m]!]; [keys[m], keys[i]] = [keys[i]!, keys[m]!]; i = m;
      }
    }
    return top;
  };

  const buildPathLine = (s: Station, endCell: number, endX: number, endZ: number): [number, number][] => {
    const cells: number[] = [];
    for (let c = endCell; c >= 0; c = prev[c]!) { cells.push(c); if (c === s.cell) break; }
    cells.reverse();
    const raw: [number, number][] = [[s.x, s.z]];
    for (let k = 1; k + 1 < cells.length; k++) raw.push(centreOf(grid, cells[k]!));
    raw.push([endX, endZ]);
    return simplifyLine(raw, 0.6);
  };

  const revMaxM = Math.min(35, p.retreatSearchM);

  stations.forEach((s, i) => {
    const seeCnt = counts[i]!;
    if (seeCnt === 0) return;
    const sb = sight.see[i]!;
    const [ux, uz] = seenDirection(s, sb, targets, seeCnt);
    const wantRev = s.kind === STATION_GROUND && seeCnt >= 2 && (ux !== 0 || uz !== 0) && revMaxM >= 8;
    const sHull = wantRev ? shared(sb, sight.hull[i]!) : 0;
    const maxHullDrop = Math.floor(sHull * 0.35);
    const maxCrestHull = Math.floor(seeCnt * 0.35);
    const checkPullOut = (cell: number, px: number, pz: number, maxCos: number): boolean => {
      let stepCell = cell;
      while (prev[stepCell]! >= 0 && gDist[prev[stepCell]!]! >= 6) stepCell = prev[stepCell]!;
      const [ix, iz] = stepCell === cell ? [px, pz] : centreOf(grid, stepCell);
      const id = Math.hypot(ix - s.x, iz - s.z);
      return !(id > 1 && ((ix - s.x) * ux + (iz - s.z) * uz) / id > maxCos);
    };

    heap.length = 0; keys.length = 0;
    gDist[s.cell] = 0; touched.push(s.cell); push(s.cell, 0);
    let best = -1; let bestD = -1;
    let revIdx = -1; let revCell = -1; let revX = 0; let revZ = 0; let revD = -1;
    const crestProbes: { cell: number; x: number; y: number; z: number; d: number }[] = [];
    let nextCrestM = 10;

    while (heap.length > 0) {
      const cell = pop();
      if (closed[cell]) continue;
      closed[cell] = 1;
      const dGrid = gDist[cell]!;
      if (dGrid > p.retreatSearchM) break;
      for (let j = head[cell]!; j >= 0; j = next[j]!) {
        if (j === i) continue;
        const sj = stations[j]!;
        const dx = sj.x - s.x; const dz = sj.z - s.z;
        const dDirect = Math.hypot(dx, dz);
        if (dDirect < 2) continue;
        const dPath = Math.max(dDirect, dGrid);
        if (dPath > p.retreatSearchM || dPath > dDirect * p.retreatMaxDetour + 6) continue;
        const cosDir = (ux !== 0 || uz !== 0) ? (dx * ux + dz * uz) / dDirect : 0;
        if ((ux !== 0 || uz !== 0) && cosDir > 0.35) continue;
        if (shared(sb, sight.see[j]!) <= p.retreatSeenFrac * seeCnt) {
          if ((ux === 0 && uz === 0) || checkPullOut(cell, sj.x, sj.z, 0.35)) {
            best = j; bestD = dPath; break;
          }
        }
        if (wantRev && revIdx < 0 && dDirect >= 6 && dPath >= 8 && dPath <= revMaxM && cosDir <= -0.25) {
          const jHull = shared(sb, sight.hull[j]!);
          if (((sHull > 0 && jHull <= maxHullDrop) || (s.y - sj.y >= 1.2 && jHull <= maxCrestHull))
              && checkPullOut(cell, sj.x, sj.z, 0.15)) {
            revIdx = j; revCell = sj.cell; revX = sj.x; revZ = sj.z; revD = dPath;
          }
        }
      }
      if (best >= 0) break;
      if (wantRev && los && revIdx < 0 && dGrid >= nextCrestM && dGrid <= revMaxM && !grid.noStand[cell] && crestProbes.length < 4) {
        const [cx, cz] = centreOf(grid, cell);
        const dx = cx - s.x; const dz = cz - s.z;
        const dDirect = Math.hypot(dx, dz);
        const dPath = Math.max(dDirect, dGrid);
        if (dDirect >= 8 && dPath <= revMaxM && dPath <= dDirect * p.retreatMaxDetour + 6 && (dx * ux + dz * uz) / dDirect <= -0.6) {
          const cy = los.height(cx, cz);
          if (s.y - cy >= 1.2 && checkPullOut(cell, cx, cz, 0.15)) {
            crestProbes.push({ cell, x: cx, y: cy, z: cz, d: dPath });
            nextCrestM = dGrid + 6;
          }
        }
      }
      const c = cell % grid.cols; const r = Math.floor(cell / grid.cols);
      for (let dr = -1; dr <= 1; dr++) for (let dc = -1; dc <= 1; dc++) {
        if (!dc && !dr) continue;
        const nc = c + dc; const nr = r + dr;
        if (nc < 0 || nr < 0 || nc >= grid.cols || nr >= grid.rows) continue;
        const nk = nr * grid.cols + nc;
        if (!grid.walk[nk] || closed[nk]) continue;
        if (dc && dr && (!grid.walk[r * grid.cols + nc] || !grid.walk[nr * grid.cols + c])) continue;
        const nd = dGrid + (dc && dr ? 1.41421356 : 1) * grid.cellM;
        if (nd <= p.retreatSearchM && nd < gDist[nk]!) {
          if (gDist[nk] === Infinity) touched.push(nk);
          gDist[nk] = nd; prev[nk] = cell; push(nk, nd);
        }
      }
    }
    if (best >= 0) {
      const sj = stations[best]!;
      idx[i] = best; dist[i] = bestD; lines[i] = buildPathLine(s, sj.cell, sj.x, sj.z);
    } else if (revCell >= 0) {
      idx[i] = revIdx; dist[i] = revD; lines[i] = buildPathLine(s, revCell, revX, revZ);
    } else if (los && crestProbes.length > 0) {
      const seenTids: number[] = [];
      for (let t = 0; t < targets.length; t++) {
        if (((sb[t >> 3] ?? 0) >> (t & 7) & 1) !== 0) seenTids.push(t);
      }
      const stride = Math.max(1, Math.floor(seenTids.length / 16));
      const sampled = stride > 1 ? seenTids.filter((_, k) => k % stride === 0) : seenTids;
      const cap = Math.floor(sampled.length * 0.35);
      for (const pr of crestProbes) {
        let hits = 0;
        for (const tid of sampled) {
          const [tx, ty, tz] = targets[tid]!;
          if (los.clear(tx, ty + p.gunHeightM, tz, pr.x, pr.y + p.hullHeightM, pr.z) && ++hits > cap) break;
        }
        if (hits <= cap) {
          dist[i] = pr.d; lines[i] = buildPathLine(s, pr.cell, pr.x, pr.z); break;
        }
      }
    }
    for (const c of touched) { gDist[c] = Infinity; prev[c] = -1; closed[c] = 0; }
    touched.length = 0;
  });
  return { idx, dist, lines };
}
