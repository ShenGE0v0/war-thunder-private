/**
 * The standard tier of a level's navigation mesh as a walkable XZ grid, with shortest paths and
 * a set of mutually distinct approach routes. Used offline only: the routes are where an enemy
 * team can come from, not paths a bot drives (bots keep using the navigation mesh).
 */
import { NAV_FLAG, type NavPack } from '../../../packages/ground-sim/src/index.ts';

export interface WalkGrid {
  readonly cellM: number;
  readonly cols: number;
  readonly rows: number;
  readonly ox: number;
  readonly oz: number;
  readonly walk: Uint8Array;
  /** 1 where open-ground posts should not stand (roads, bridges, chokepoints, shallow water). */
  readonly noStand: Uint8Array;
}

/** Squared XZ distance from (x, z) to a polygon ring (0 when inside). */
function distSqToRing(ring: Float32Array, x: number, z: number): number {
  let inside = false;
  let minSq = Infinity;
  for (let i = 0, j = ring.length - 2; i < ring.length; j = i, i += 2) {
    const xi = ring[i]!, zi = ring[i + 1]!, xj = ring[j]!, zj = ring[j + 1]!;
    if ((zi > z) !== (zj > z) && x < ((xj - xi) * (z - zi)) / (zj - zi) + xi) inside = !inside;
    const dx = xj - xi, dz = zj - zi;
    const lenSq = dx * dx + dz * dz;
    const t = lenSq > 0 ? Math.max(0, Math.min(1, ((x - xi) * dx + (z - zi) * dz) / lenSq)) : 0;
    const dSq = (x - (xi + t * dx)) ** 2 + (z - (zi + t * dz)) ** 2;
    if (dSq < minSq) minSq = dSq;
  }
  return inside ? 0 : minSq;
}

export function buildWalkGrid(nav: NavPack, tier: number, cellM: number): WalkGrid {
  const t = nav.tiers[tier]!;
  const ox = nav.header.bmin[0];
  const oz = nav.header.bmin[2];
  const cols = Math.ceil((nav.header.bmax[0] - ox) / cellM);
  const rows = Math.ceil((nav.header.bmax[2] - oz) / cellM);
  const walk = new Uint8Array(cols * rows);
  const noStand = new Uint8Array(cols * rows);
  // 0.36 * cellM keeps even hairline diagonal streets 4-connected while bridging at most
  // 1.72 * cellM (3.44 m at 2 m cells), strictly narrower than the 4.10 m erosion across a wall.
  const walkMargin = cellM * 0.36;
  const walkMarginSq = walkMargin * walkMargin;
  const standMargin = Math.max(walkMargin, 1.5);
  const standMarginSq = standMargin * standMargin;
  for (let p = 0; p < t.polyCount; p++) {
    const fl = t.flags[p]!;
    if ((fl & NAV_FLAG.walk) === 0 || (fl & (NAV_FLAG.blocked | NAV_FLAG.deepWater)) !== 0) continue;
    const area = t.areas[p]!;
    const badStand = area === 1 || area === 2 || area === 7 || area === 8
      || (fl & (NAV_FLAG.road | NAV_FLAG.chokepoint | NAV_FLAG.shallowWater)) !== 0;
    const pad = badStand ? standMargin : walkMargin;
    const ring = t.rings[p]!;
    let x0 = Infinity, x1 = -Infinity, z0 = Infinity, z1 = -Infinity;
    for (let i = 0; i < ring.length; i += 2) {
      x0 = Math.min(x0, ring[i]!); x1 = Math.max(x1, ring[i]!); z0 = Math.min(z0, ring[i + 1]!); z1 = Math.max(z1, ring[i + 1]!);
    }
    const c0 = Math.max(0, Math.floor((x0 - pad - ox) / cellM));
    const c1 = Math.min(cols - 1, Math.floor((x1 + pad - ox) / cellM));
    const r0 = Math.max(0, Math.floor((z0 - pad - oz) / cellM));
    const r1 = Math.min(rows - 1, Math.floor((z1 + pad - oz) / cellM));
    for (let r = r0; r <= r1; r++) {
      const z = oz + (r + 0.5) * cellM;
      for (let c = c0; c <= c1; c++) {
        const idx = r * cols + c;
        if (walk[idx] && (!badStand || noStand[idx])) continue;
        const dSq = distSqToRing(ring, ox + (c + 0.5) * cellM, z);
        if (dSq <= walkMarginSq) walk[idx] = 1;
        if (badStand && dSq <= standMarginSq) noStand[idx] = 1;
      }
    }
  }
  return { cellM, cols, rows, ox, oz, walk, noStand };
}

export function cellOf(g: WalkGrid, x: number, z: number): number {
  const c = Math.floor((x - g.ox) / g.cellM); const r = Math.floor((z - g.oz) / g.cellM);
  return c < 0 || r < 0 || c >= g.cols || r >= g.rows ? -1 : r * g.cols + c;
}

export function centreOf(g: WalkGrid, cell: number): [number, number] {
  return [g.ox + ((cell % g.cols) + 0.5) * g.cellM, g.oz + (Math.floor(cell / g.cols) + 0.5) * g.cellM];
}

/**
 * Keeps only the largest 4-connected walkable region (matching `findPath`, which forbids diagonal
 * corner cutting); disconnected islands are cleared.
 */
export function keepMainRegion(g: WalkGrid): void {
  const n = g.cols * g.rows;
  const label = new Int32Array(n).fill(-1);
  const sizes: number[] = [];
  const stack: number[] = [];
  for (let s = 0; s < n; s++) {
    if (!g.walk[s] || label[s]! >= 0) continue;
    const id = sizes.length; let size = 0;
    label[s] = id; stack.push(s);
    while (stack.length) {
      const cell = stack.pop()!; size++;
      const c = cell % g.cols; const r = Math.floor(cell / g.cols);
      if (c > 0 && g.walk[cell - 1] && label[cell - 1]! < 0) { label[cell - 1] = id; stack.push(cell - 1); }
      if (c + 1 < g.cols && g.walk[cell + 1] && label[cell + 1]! < 0) { label[cell + 1] = id; stack.push(cell + 1); }
      if (r > 0 && g.walk[cell - g.cols] && label[cell - g.cols]! < 0) { label[cell - g.cols] = id; stack.push(cell - g.cols); }
      if (r + 1 < g.rows && g.walk[cell + g.cols] && label[cell + g.cols]! < 0) { label[cell + g.cols] = id; stack.push(cell + g.cols); }
    }
    sizes.push(size);
  }
  let main = 0;
  for (let i = 1; i < sizes.length; i++) if (sizes[i]! > sizes[main]!) main = i;
  for (let k = 0; k < n; k++) if (label[k] !== main) { g.walk[k] = 0; g.noStand[k] = 0; }
}

/** The walkable cell nearest to x, z within `radiusM`, or -1. */
export function nearestWalkable(g: WalkGrid, x: number, z: number, radiusM: number): number {
  const c0 = Math.floor((x - g.ox) / g.cellM); const r0 = Math.floor((z - g.oz) / g.cellM);
  const reach = Math.ceil(radiusM / g.cellM);
  let best = -1; let bestD = Infinity;
  for (let r = r0 - reach; r <= r0 + reach; r++) for (let c = c0 - reach; c <= c0 + reach; c++) {
    if (c < 0 || r < 0 || c >= g.cols || r >= g.rows || !g.walk[r * g.cols + c]) continue;
    const [cx, cz] = centreOf(g, r * g.cols + c);
    const d = (cx - x) ** 2 + (cz - z) ** 2;
    if (d <= radiusM * radiusM && d < bestD) { bestD = d; best = r * g.cols + c; }
  }
  return best;
}

/**
 * A* over the walkable grid, 8-connected (no corner cutting), each step costing its length times
 * the destination cell's multiplier (1 where `mul` is absent). Returns the cells from start to goal,
 * empty when unreachable.
 */
export function findPath(g: WalkGrid, start: number, goal: number, mul?: Float32Array): number[] {
  const n = g.cols * g.rows;
  const cost = new Float32Array(n).fill(Infinity);
  const from = new Int32Array(n).fill(-1);
  const closed = new Uint8Array(n);
  const heap: number[] = []; const keys: number[] = [];
  const push = (cell: number, key: number): void => {
    heap.push(cell); keys.push(key);
    let i = heap.length - 1;
    while (i > 0) {
      const p = (i - 1) >> 1;
      if (keys[p]! <= keys[i]!) break;
      [heap[p], heap[i]] = [heap[i]!, heap[p]!]; [keys[p], keys[i]] = [keys[i]!, keys[p]!]; i = p;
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
  const gc = goal % g.cols; const gr = Math.floor(goal / g.cols);
  const h = (cell: number): number => {
    const dc = Math.abs((cell % g.cols) - gc); const dr = Math.abs(Math.floor(cell / g.cols) - gr);
    return (Math.max(dc, dr) + 0.41421356 * Math.min(dc, dr)) * g.cellM;
  };
  cost[start] = 0;
  push(start, h(start));
  while (heap.length > 0) {
    const cell = pop();
    if (closed[cell]) continue;
    closed[cell] = 1;
    if (cell === goal) break;
    const c = cell % g.cols; const r = Math.floor(cell / g.cols);
    for (let dr = -1; dr <= 1; dr++) for (let dc = -1; dc <= 1; dc++) {
      if (!dc && !dr) continue;
      const nc = c + dc; const nr = r + dr;
      if (nc < 0 || nr < 0 || nc >= g.cols || nr >= g.rows) continue;
      const next = nr * g.cols + nc;
      if (!g.walk[next] || closed[next]) continue;
      if (dc && dr && (!g.walk[r * g.cols + nc] || !g.walk[nr * g.cols + c])) continue;
      const step = (dc && dr ? 1.41421356 : 1) * g.cellM * (mul ? mul[next]! : 1);
      const nextCost = cost[cell]! + step;
      if (nextCost < cost[next]!) {
        cost[next] = nextCost; from[next] = cell;
        push(next, nextCost + h(next));
      }
    }
  }
  if (from[goal]! < 0 && goal !== start) return [];
  const path: number[] = [];
  for (let cell = goal; cell >= 0; cell = from[cell]!) { path.push(cell); if (cell === start) break; }
  return path.reverse();
}

export function pathLength(g: WalkGrid, path: readonly number[]): number {
  let len = 0;
  for (let i = 1; i < path.length; i++) {
    const [ax, az] = centreOf(g, path[i - 1]!); const [bx, bz] = centreOf(g, path[i]!);
    len += Math.hypot(bx - ax, bz - az);
  }
  return len;
}

export interface RouteOptions {
  /** Most routes to return. */
  readonly maxRoutes: number;
  /** Cells this close to an earlier route cost `penaltyMul` times more for later searches. */
  readonly separationM: number;
  readonly penaltyMul: number;
  /** A route longer than this times the shortest one is dropped. */
  readonly maxLengthRatio: number;
  /** A route sharing more than this part of its length (within separationM) with earlier ones is dropped. */
  readonly maxSharedFrac: number;
}

/**
 * Up to maxRoutes mutually distinct routes from start to goal: the shortest, then each next search
 * with the cells near the routes found so far made dearer. Routes that are too long, or that mostly
 * run along an earlier one, are dropped. The part near the goal is shared by all routes and does
 * not count as overlap: the last separationM * 2 of a route is ignored when measuring it.
 */
export function distinctRoutes(g: WalkGrid, start: number, goal: number, o: RouteOptions): number[][] {
  const n = g.cols * g.rows;
  const near = new Uint8Array(n);
  const mul = new Float32Array(n).fill(1);
  const reach = Math.ceil(o.separationM / g.cellM);
  const routes: number[][] = [];
  let shortest = 0;
  for (let attempt = 0; attempt < o.maxRoutes * 3 && routes.length < o.maxRoutes; attempt++) {
    const path = findPath(g, start, goal, attempt === 0 ? undefined : mul);
    if (path.length < 2) break;
    const len = pathLength(g, path);
    if (attempt === 0) shortest = len;
    let shared = 0; let counted = 0; let walked = 0;
    for (let i = 1; i < path.length; i++) {
      const [ax, az] = centreOf(g, path[i - 1]!); const [bx, bz] = centreOf(g, path[i]!);
      const step = Math.hypot(bx - ax, bz - az);
      walked += step;
      if (len - walked < o.separationM * 2) continue;
      counted += step;
      if (near[path[i]!]) shared += step;
    }
    const sharedFrac = counted > 0 ? shared / counted : 1;
    if (len <= shortest * o.maxLengthRatio && (routes.length === 0 || sharedFrac <= o.maxSharedFrac)) routes.push(path);
    for (const cell of path) {
      const c = cell % g.cols; const r = Math.floor(cell / g.cols);
      for (let dr = -reach; dr <= reach; dr++) for (let dc = -reach; dc <= reach; dc++) {
        const nc = c + dc; const nr = r + dr;
        if (nc < 0 || nr < 0 || nc >= g.cols || nr >= g.rows || dc * dc + dr * dr > reach * reach) continue;
        const k = nr * g.cols + nc;
        near[k] = 1; mul[k] = o.penaltyMul;
      }
    }
    if (len > shortest * o.maxLengthRatio) break;
  }
  return routes;
}
