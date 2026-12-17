/**
 * Reader for the `.wtogeo` intermediate geometry (native/wto-nav/wto_nav_format.h) that the
 * navigation extractor writes from the game's level: the cropped terrain heightmap and every
 * collision triangle of placed objects, each with its obstacle class. Trailers (road mask,
 * downhill links) are not read. Only plain views over the bytes, so it runs in Node and in the
 * browser.
 */

const MAGIC = 'WTOGEO\0\x01';
const HEADER_BYTES = 84;
const TRI_BYTES = 13;

/** WtoObstacleClass. */
export const GEO_CLASS_NAMES = [
  'hardSolid', 'bridgeDeck', 'crushable', 'treeThick', 'treeThin', 'hardNoCover', 'platform', 'platformNoCover',
] as const;

export interface GeoData {
  readonly version: number;
  readonly waterLevel: number | undefined;
  /** World x, z of the crop (battle area union plus margin). */
  readonly boundsMin: readonly [number, number];
  readonly boundsMax: readonly [number, number];
  /** Heightmap: `heights[row * cols + col]` is the height at origin + (col, row) * cellM. */
  readonly hmCols: number;
  readonly hmRows: number;
  readonly hmCellM: number;
  readonly hmOrigin: readonly [number, number];
  readonly heights: Float32Array;
  /** Obstacle vertices as x, y, z triples in world metres. */
  readonly verts: Float32Array;
  /** Three vertex indices per triangle, and its class (GEO_CLASS_NAMES). */
  readonly tris: Uint32Array;
  readonly triClass: Uint8Array;
}

export class GeoError extends Error {}

function floatsAt(bytes: Uint8Array, offset: number, count: number): Float32Array {
  const at = bytes.byteOffset + offset;
  if (at % 4 === 0) return new Float32Array(bytes.buffer, at, count);
  return new Float32Array(bytes.slice(offset, offset + count * 4).buffer);
}

export function readGeo(bytes: Uint8Array): GeoData {
  if (bytes.byteLength < HEADER_BYTES) throw new GeoError('file shorter than its header');
  const magic = String.fromCharCode(...bytes.subarray(0, 8));
  if (magic !== MAGIC) throw new GeoError('not a .wtogeo file');
  const dv = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const u32 = (o: number): number => dv.getUint32(o, true);
  const f32 = (o: number): number => dv.getFloat32(o, true);
  const hmCols = u32(56);
  const hmRows = u32(60);
  const vertCount = u32(76);
  const triCount = u32(80);
  const hOff = HEADER_BYTES;
  const vOff = hOff + hmCols * hmRows * 4;
  const tOff = vOff + vertCount * 12;
  if (tOff + triCount * TRI_BYTES > bytes.byteLength) throw new GeoError('file is truncated');
  const tris = new Uint32Array(triCount * 3);
  const triClass = new Uint8Array(triCount);
  for (let i = 0; i < triCount; i++) {
    const o = tOff + i * TRI_BYTES;
    tris[i * 3] = u32(o);
    tris[i * 3 + 1] = u32(o + 4);
    tris[i * 3 + 2] = u32(o + 8);
    triClass[i] = bytes[o + 12] ?? 0;
  }
  const water = f32(36);
  return {
    version: u32(8),
    waterLevel: water > -1e5 ? water : undefined,
    boundsMin: [f32(40), f32(44)],
    boundsMax: [f32(48), f32(52)],
    hmCols,
    hmRows,
    hmCellM: f32(64),
    hmOrigin: [f32(68), f32(72)],
    heights: floatsAt(bytes, hOff, hmCols * hmRows),
    verts: floatsAt(bytes, vOff, vertCount * 3),
    tris,
    triClass,
  };
}

/** Bilinear terrain height at world (x, z), clamped to the heightmap. */
export function geoHeightAt(geo: GeoData, x: number, z: number): number {
  const fx = Math.min(geo.hmCols - 1.001, Math.max(0, (x - geo.hmOrigin[0]) / geo.hmCellM));
  const fz = Math.min(geo.hmRows - 1.001, Math.max(0, (z - geo.hmOrigin[1]) / geo.hmCellM));
  const x0 = Math.floor(fx);
  const z0 = Math.floor(fz);
  const tx = fx - x0;
  const tz = fz - z0;
  const h = geo.heights;
  const i = z0 * geo.hmCols + x0;
  const a = (h[i] ?? 0) + ((h[i + 1] ?? 0) - (h[i] ?? 0)) * tx;
  const b = (h[i + geo.hmCols] ?? 0) + ((h[i + geo.hmCols + 1] ?? 0) - (h[i + geo.hmCols] ?? 0)) * tx;
  return a + (b - a) * tz;
}
