/**
 * Line-of-sight queries over a level's `.wtogeo` for the offline vantage bake: a segment is blocked
 * by the terrain or by a triangle of a sight-blocking obstacle class (hard objects and thick tree
 * trunks; crushable objects and thin trees only conceal and are not counted here).
 *
 * Triangles are bucketed on an XZ grid (compressed rows) and pre-split into origin and edges; a
 * segment walks the buckets it crosses (2D DDA) and tests each triangle once (mailbox stamp). The
 * terrain is marched along the segment at the heightmap's cell size, skipped where a coarse block
 * maximum shows the segment is above everything.
 */
import type { GeoData } from '../../../packages/ground-sim/src/index.ts';

/** Obstacle classes (WtoObstacleClass) that block sight: hardSolid, treeThick, hardNoCover. */
const BLOCKING_CLASSES = new Set([0, 3, 5]);
const BUCKET_M = 8;
const BLOCK_CELLS = 16;

export interface Los {
  /** Whether nothing blocks the segment from a to b (x, y, z each). */
  clear(ax: number, ay: number, az: number, bx: number, by: number, bz: number): boolean;
  /** Terrain height at x, z (bilinear). */
  height(x: number, z: number): number;
  readonly stats: { rays: number; triTests: number };
}

export function buildLos(g: GeoData): Los {
  const cols = Math.ceil((g.boundsMax[0] - g.boundsMin[0]) / BUCKET_M) + 1;
  const rows = Math.ceil((g.boundsMax[1] - g.boundsMin[1]) / BUCKET_M) + 1;
  const ox = g.boundsMin[0];
  const oz = g.boundsMin[1];
  const triIds: number[] = [];
  for (let t = 0; t < g.triClass.length; t++) if (BLOCKING_CLASSES.has(g.triClass[t]!)) triIds.push(t);
  const n = triIds.length;
  const tri = new Float32Array(n * 9);
  const box = new Int32Array(n * 4);
  const counts = new Uint32Array(cols * rows + 1);
  for (let k = 0; k < n; k++) {
    const t = triIds[k]!;
    const i0 = g.tris[t * 3]! * 3; const i1 = g.tris[t * 3 + 1]! * 3; const i2 = g.tris[t * 3 + 2]! * 3;
    const v = g.verts;
    tri[k * 9] = v[i0]!; tri[k * 9 + 1] = v[i0 + 1]!; tri[k * 9 + 2] = v[i0 + 2]!;
    tri[k * 9 + 3] = v[i1]! - v[i0]!; tri[k * 9 + 4] = v[i1 + 1]! - v[i0 + 1]!; tri[k * 9 + 5] = v[i1 + 2]! - v[i0 + 2]!;
    tri[k * 9 + 6] = v[i2]! - v[i0]!; tri[k * 9 + 7] = v[i2 + 1]! - v[i0 + 1]!; tri[k * 9 + 8] = v[i2 + 2]! - v[i0 + 2]!;
    const x0 = Math.min(v[i0]!, v[i1]!, v[i2]!); const x1 = Math.max(v[i0]!, v[i1]!, v[i2]!);
    const z0 = Math.min(v[i0 + 2]!, v[i1 + 2]!, v[i2 + 2]!); const z1 = Math.max(v[i0 + 2]!, v[i1 + 2]!, v[i2 + 2]!);
    const c0 = Math.max(0, Math.floor((x0 - ox) / BUCKET_M)); const c1 = Math.min(cols - 1, Math.floor((x1 - ox) / BUCKET_M));
    const r0 = Math.max(0, Math.floor((z0 - oz) / BUCKET_M)); const r1 = Math.min(rows - 1, Math.floor((z1 - oz) / BUCKET_M));
    box[k * 4] = c0; box[k * 4 + 1] = c1; box[k * 4 + 2] = r0; box[k * 4 + 3] = r1;
    for (let r = r0; r <= r1; r++) for (let c = c0; c <= c1; c++) counts[r * cols + c + 1]!++;
  }
  for (let i = 1; i < counts.length; i++) counts[i]! += counts[i - 1]!;
  const start = counts;
  const fill = new Uint32Array(cols * rows);
  const items = new Uint32Array(start[cols * rows]!);
  for (let k = 0; k < n; k++) {
    for (let r = box[k * 4 + 2]!; r <= box[k * 4 + 3]!; r++) {
      for (let c = box[k * 4]!; c <= box[k * 4 + 1]!; c++) {
        const b = r * cols + c;
        items[start[b]! + fill[b]!++] = k;
      }
    }
  }
  const stamp = new Int32Array(n).fill(-1);

  // Heightmap and its coarse block maxima.
  const hc = g.hmCols; const hr = g.hmRows; const cell = g.hmCellM; const hox = g.hmOrigin[0]; const hoz = g.hmOrigin[1];
  const bc = Math.ceil(hc / BLOCK_CELLS); const br = Math.ceil(hr / BLOCK_CELLS);
  const blockMax = new Float32Array(bc * br).fill(-1e9);
  for (let r = 0; r < hr; r++) for (let c = 0; c < hc; c++) {
    const b = Math.floor(r / BLOCK_CELLS) * bc + Math.floor(c / BLOCK_CELLS);
    const h = g.heights[r * hc + c]!;
    if (h > blockMax[b]!) blockMax[b] = h;
  }
  const height = (x: number, z: number): number => {
    const fx = Math.min(Math.max((x - hox) / cell, 0), hc - 1.001); const fz = Math.min(Math.max((z - hoz) / cell, 0), hr - 1.001);
    const c = Math.floor(fx); const r = Math.floor(fz); const tx = fx - c; const tz = fz - r;
    const h00 = g.heights[r * hc + c]!; const h10 = g.heights[r * hc + c + 1]!;
    const h01 = g.heights[(r + 1) * hc + c]!; const h11 = g.heights[(r + 1) * hc + c + 1]!;
    return (h00 * (1 - tx) + h10 * tx) * (1 - tz) + (h01 * (1 - tx) + h11 * tx) * tz;
  };
  const stats = { rays: 0, triTests: 0 };

  const terrainClear = (ax: number, ay: number, az: number, bx: number, by: number, bz: number, len: number): boolean => {
    const steps = Math.max(1, Math.ceil(len / cell));
    for (let s = 1; s < steps; s++) {
      const f = s / steps;
      const x = ax + (bx - ax) * f; const z = az + (bz - az) * f; const y = ay + (by - ay) * f;
      const bIdx = Math.floor(Math.min(Math.max((z - hoz) / cell, 0), hr - 1) / BLOCK_CELLS) * bc + Math.floor(Math.min(Math.max((x - hox) / cell, 0), hc - 1) / BLOCK_CELLS);
      if (y > blockMax[bIdx]!) continue;
      if (y < height(x, z)) return false;
    }
    return true;
  };

  const objectsClear = (ax: number, ay: number, az: number, bx: number, by: number, bz: number, ray: number): boolean => {
    const dx = bx - ax; const dy = by - ay; const dz = bz - az;
    let c = Math.floor((ax - ox) / BUCKET_M); let r = Math.floor((az - oz) / BUCKET_M);
    const ce = Math.floor((bx - ox) / BUCKET_M); const re = Math.floor((bz - oz) / BUCKET_M);
    const sc = dx > 0 ? 1 : -1; const sr = dz > 0 ? 1 : -1;
    const tdx = dx !== 0 ? Math.abs(BUCKET_M / dx) : Infinity; const tdz = dz !== 0 ? Math.abs(BUCKET_M / dz) : Infinity;
    let tmx = dx !== 0 ? ((dx > 0 ? (c + 1) * BUCKET_M + ox - ax : ax - (c * BUCKET_M + ox)) / Math.abs(dx)) : Infinity;
    let tmz = dz !== 0 ? ((dz > 0 ? (r + 1) * BUCKET_M + oz - az : az - (r * BUCKET_M + oz)) / Math.abs(dz)) : Infinity;
    for (let guard = 0; guard < 4096; guard++) {
      if (c >= 0 && c < cols && r >= 0 && r < rows) {
        const b = r * cols + c;
        for (let i = start[b]!; i < start[b + 1]!; i++) {
          const k = items[i]!;
          if (stamp[k] === ray) continue;
          stamp[k] = ray;
          stats.triTests++;
          const o = k * 9;
          const e1x = tri[o + 3]!, e1y = tri[o + 4]!, e1z = tri[o + 5]!, e2x = tri[o + 6]!, e2y = tri[o + 7]!, e2z = tri[o + 8]!;
          const px = dy * e2z - dz * e2y, py = dz * e2x - dx * e2z, pz = dx * e2y - dy * e2x;
          const det = e1x * px + e1y * py + e1z * pz;
          if (det > -1e-9 && det < 1e-9) continue;
          const inv = 1 / det;
          const tx = ax - tri[o]!, ty = ay - tri[o + 1]!, tz = az - tri[o + 2]!;
          const u = (tx * px + ty * py + tz * pz) * inv;
          if (u < 0 || u > 1) continue;
          const qx = ty * e1z - tz * e1y, qy = tz * e1x - tx * e1z, qz = tx * e1y - ty * e1x;
          const v = (dx * qx + dy * qy + dz * qz) * inv;
          if (v < 0 || u + v > 1) continue;
          const t = (e2x * qx + e2y * qy + e2z * qz) * inv;
          if (t > 1e-4 && t < 1 - 1e-4) return false;
        }
      }
      if (c === ce && r === re) break;
      if (tmx < tmz) { if (tmx > 1) break; c += sc; tmx += tdx; } else { if (tmz > 1) break; r += sr; tmz += tdz; }
    }
    return true;
  };

  return {
    stats,
    height,
    clear(ax, ay, az, bx, by, bz) {
      const ray = stats.rays++;
      const len = Math.hypot(bx - ax, bz - az);
      if (!terrainClear(ax, ay, az, bx, by, bz, len)) return false;
      return objectsClear(ax, ay, az, bx, by, bz, ray);
    },
  };
}
