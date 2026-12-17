/**
 * The 3D map of the AI lab: the level's terrain and the collision shapes of its placed objects,
 * made from the `.wtogeo` geometry that the simulator's line of sight also uses. Building it
 * thins the heightmap to a display size, drops object faces buried under the terrain, cuts the
 * objects into square tiles by kind and welds shared vertices, so the browser can draw them in a
 * few large meshes. `.wtoscene` is that result as one binary file.
 */
import { geoHeightAt, type GeoData } from './wtogeo.ts';

/** How the viewer colours the objects; several obstacle classes share a kind. */
export const SCENE_KIND_NAMES = ['solid', 'noCover', 'bridge', 'crushable', 'tree', 'platform'] as const;

/** Obstacle class (GEO_CLASS_NAMES) to scene kind. */
const KIND_OF_CLASS = [0, 2, 3, 4, 4, 1, 5, 5] as const;

export interface SceneTerrain {
  readonly cols: number;
  readonly rows: number;
  readonly cellM: number;
  readonly origin: readonly [number, number];
  /** `heights[row * cols + col]` at origin + (col, row) * cellM. */
  readonly heights: Float32Array;
}

export interface SceneMesh {
  /** SCENE_KIND_NAMES index. */
  readonly kind: number;
  /** x, y, z triples in world metres. */
  readonly positions: Float32Array;
  readonly indices: Uint32Array;
}

export interface MapScene {
  readonly boundsMin: readonly [number, number];
  readonly boundsMax: readonly [number, number];
  readonly waterLevel: number | undefined;
  readonly terrain: SceneTerrain;
  readonly meshes: SceneMesh[];
}

export interface SceneBuildOptions {
  /** Most terrain samples kept; the heightmap is thinned by a whole stride to fit. */
  readonly maxTerrainSamples: number;
  readonly tileM: number;
  /** Vertices closer than this are welded into one. */
  readonly weldM: number;
  /** A face whose corners all lie this far under the terrain is dropped. */
  readonly buriedM: number;
}

export const SCENE_BUILD_DEFAULTS: SceneBuildOptions = { maxTerrainSamples: 1_200_000, tileM: 256, weldM: 0.05, buriedM: 0.3 };

function thinTerrain(geo: GeoData, maxSamples: number): SceneTerrain {
  const stride = Math.max(1, Math.ceil(Math.sqrt((geo.hmCols * geo.hmRows) / maxSamples)));
  const cols = Math.floor((geo.hmCols - 1) / stride) + 1;
  const rows = Math.floor((geo.hmRows - 1) / stride) + 1;
  const heights = new Float32Array(cols * rows);
  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < cols; c++) heights[r * cols + c] = geo.heights[r * stride * geo.hmCols + c * stride] ?? 0;
  }
  return { cols, rows, cellM: geo.hmCellM * stride, origin: geo.hmOrigin, heights };
}

function buried(geo: GeoData, v: Float32Array, i: number, depth: number): boolean {
  const x = v[i * 3] ?? 0;
  const z = v[i * 3 + 2] ?? 0;
  return (v[i * 3 + 1] ?? 0) < geoHeightAt(geo, x, z) - depth;
}

/** Triangle ids per tile and kind, after dropping buried faces. */
function bucketTriangles(geo: GeoData, opts: SceneBuildOptions): Map<number, number[]> {
  const { verts, tris, triClass } = geo;
  const tilesX = Math.ceil((geo.boundsMax[0] - geo.boundsMin[0]) / opts.tileM) + 1;
  const buckets = new Map<number, number[]>();
  for (let t = 0; t < triClass.length; t++) {
    const a = tris[t * 3] ?? 0;
    const b = tris[t * 3 + 1] ?? 0;
    const c = tris[t * 3 + 2] ?? 0;
    if (buried(geo, verts, a, opts.buriedM) && buried(geo, verts, b, opts.buriedM) && buried(geo, verts, c, opts.buriedM)) continue;
    const cx = ((verts[a * 3] ?? 0) + (verts[b * 3] ?? 0) + (verts[c * 3] ?? 0)) / 3;
    const cz = ((verts[a * 3 + 2] ?? 0) + (verts[b * 3 + 2] ?? 0) + (verts[c * 3 + 2] ?? 0)) / 3;
    const tx = Math.max(0, Math.floor((cx - geo.boundsMin[0]) / opts.tileM));
    const tz = Math.max(0, Math.floor((cz - geo.boundsMin[1]) / opts.tileM));
    const kind = KIND_OF_CLASS[triClass[t] ?? 0] ?? 0;
    const key = (tz * tilesX + tx) * SCENE_KIND_NAMES.length + kind;
    let list = buckets.get(key);
    if (list === undefined) { list = []; buckets.set(key, list); }
    list.push(t);
  }
  return buckets;
}

/** One tile's triangles as an indexed mesh with welded, snapped vertices; degenerate faces dropped. */
function weldTile(geo: GeoData, kind: number, triIds: readonly number[], weldM: number): SceneMesh | undefined {
  const [bx, bz] = geo.boundsMin;
  const slot = new Map<number, number>();
  const pos: number[] = [];
  const idx: number[] = [];
  const corner = [0, 0, 0];
  for (const t of triIds) {
    for (let k = 0; k < 3; k++) {
      const v = geo.tris[t * 3 + k] ?? 0;
      const qx = Math.round(((geo.verts[v * 3] ?? 0) - bx) / weldM);
      const qy = Math.round(((geo.verts[v * 3 + 1] ?? 0) + 1000) / weldM);
      const qz = Math.round(((geo.verts[v * 3 + 2] ?? 0) - bz) / weldM);
      const key = (qx * 65536 + qy) * 131072 + qz;
      let at = slot.get(key);
      if (at === undefined) {
        at = pos.length / 3;
        slot.set(key, at);
        pos.push(bx + qx * weldM, qy * weldM - 1000, bz + qz * weldM);
      }
      corner[k] = at;
    }
    const [a, b, c] = corner as [number, number, number];
    if (a !== b && b !== c && a !== c) idx.push(a, b, c);
  }
  if (idx.length === 0) return undefined;
  return { kind, positions: Float32Array.from(pos), indices: Uint32Array.from(idx) };
}

export function buildMapScene(geo: GeoData, opts: SceneBuildOptions = SCENE_BUILD_DEFAULTS): MapScene {
  const meshes: SceneMesh[] = [];
  for (const [key, triIds] of bucketTriangles(geo, opts)) {
    const mesh = weldTile(geo, key % SCENE_KIND_NAMES.length, triIds, opts.weldM);
    if (mesh !== undefined) meshes.push(mesh);
  }
  return {
    boundsMin: geo.boundsMin,
    boundsMax: geo.boundsMax,
    waterLevel: geo.waterLevel,
    terrain: thinTerrain(geo, opts.maxTerrainSamples),
    meshes,
  };
}

/** Bilinear height of the scene's terrain at world (x, z), clamped to its grid. */
export function sceneHeightAt(t: SceneTerrain, x: number, z: number): number {
  const fx = Math.min(t.cols - 1.001, Math.max(0, (x - t.origin[0]) / t.cellM));
  const fz = Math.min(t.rows - 1.001, Math.max(0, (z - t.origin[1]) / t.cellM));
  const x0 = Math.floor(fx);
  const z0 = Math.floor(fz);
  const i = z0 * t.cols + x0;
  const h = t.heights;
  const a = (h[i] ?? 0) + ((h[i + 1] ?? 0) - (h[i] ?? 0)) * (fx - x0);
  const b = (h[i + t.cols] ?? 0) + ((h[i + t.cols + 1] ?? 0) - (h[i + t.cols] ?? 0)) * (fx - x0);
  return a + (b - a) * (fz - z0);
}

const SCENE_MAGIC = 'WTOSCN\0\x01';
const SCENE_VERSION = 1;
const SCENE_HEADER_BYTES = 56;

/**
 * `.wtoscene`: magic, version, bounds, water level (-1e6 when none), terrain grid, mesh count;
 * the terrain heights; then per mesh its kind, vertex and index counts, positions and indices.
 * Little-endian, every block 4-byte aligned.
 */
export function encodeMapScene(s: MapScene): Uint8Array {
  let size = SCENE_HEADER_BYTES + s.terrain.heights.byteLength;
  for (const m of s.meshes) size += 12 + m.positions.byteLength + m.indices.byteLength;
  const out = new Uint8Array(size);
  const dv = new DataView(out.buffer);
  for (let i = 0; i < 8; i++) out[i] = SCENE_MAGIC.charCodeAt(i);
  const head = [SCENE_VERSION, s.meshes.length, s.terrain.cols, s.terrain.rows];
  head.forEach((v, i) => dv.setUint32(8 + i * 4, v, true));
  const floats = [s.boundsMin[0], s.boundsMin[1], s.boundsMax[0], s.boundsMax[1], s.waterLevel ?? -1e6,
    s.terrain.cellM, s.terrain.origin[0], s.terrain.origin[1]];
  floats.forEach((v, i) => dv.setFloat32(24 + i * 4, v, true));
  let at = SCENE_HEADER_BYTES;
  const put = (a: Float32Array | Uint32Array): void => { out.set(new Uint8Array(a.buffer, a.byteOffset, a.byteLength), at); at += a.byteLength; };
  put(s.terrain.heights);
  for (const m of s.meshes) {
    dv.setUint32(at, m.kind, true);
    dv.setUint32(at + 4, m.positions.length / 3, true);
    dv.setUint32(at + 8, m.indices.length, true);
    at += 12;
    put(m.positions);
    put(m.indices);
  }
  return out;
}

export function decodeMapScene(bytes: Uint8Array): MapScene {
  if (String.fromCharCode(...bytes.subarray(0, 8)) !== SCENE_MAGIC) throw new Error('not a .wtoscene file');
  const own = bytes.byteOffset % 4 === 0 ? bytes : bytes.slice();
  const dv = new DataView(own.buffer, own.byteOffset, own.byteLength);
  if (dv.getUint32(8, true) !== SCENE_VERSION) throw new Error('unsupported .wtoscene version');
  const meshCount = dv.getUint32(12, true);
  const cols = dv.getUint32(16, true);
  const rows = dv.getUint32(20, true);
  const f = (i: number): number => dv.getFloat32(24 + i * 4, true);
  let at = own.byteOffset + SCENE_HEADER_BYTES;
  const floats = (n: number): Float32Array => { const a = new Float32Array(own.buffer, at, n); at += n * 4; return a; };
  const uints = (n: number): Uint32Array => { const a = new Uint32Array(own.buffer, at, n); at += n * 4; return a; };
  const heights = floats(cols * rows);
  const meshes: SceneMesh[] = [];
  for (let i = 0; i < meshCount; i++) {
    const base = at - own.byteOffset;
    const kind = dv.getUint32(base, true);
    const verts = dv.getUint32(base + 4, true);
    const count = dv.getUint32(base + 8, true);
    at += 12;
    meshes.push({ kind, positions: floats(verts * 3), indices: uints(count) });
  }
  const water = f(4);
  return {
    boundsMin: [f(0), f(1)],
    boundsMax: [f(2), f(3)],
    waterLevel: water > -1e5 ? water : undefined,
    terrain: { cols, rows, cellM: f(5), origin: [f(6), f(7)], heights },
    meshes,
  };
}
