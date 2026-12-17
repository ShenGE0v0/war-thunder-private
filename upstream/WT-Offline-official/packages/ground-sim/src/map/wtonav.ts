/**
 * Reader for the baked `.wtonav` navigation pack (native/wto-nav/wto_nav_format.h): the header,
 * the walkable polygons of each mesh tier (upstream Detour tile data), the cover points and the
 * 8 m tactical grid. Only plain views over the bytes, so it runs in Node and in the browser.
 */

export const NAV_TIER_NAMES = ['narrow', 'standard', 'wide'] as const;

/** Detour polygon area ids written by the baker (WtoPolyArea). */
export const NAV_AREA_NAMES = [
  'unwalkable', 'road', 'bridge', 'ground', 'rough', 'forest', 'crushable',
  'shallowWater', 'chokepoint', 'exposed', 'deepWater', 'noGo',
] as const;

/** Detour polygon flags (WtoPolyFlag). */
export const NAV_FLAG = {
  walk: 0x01, shallowWater: 0x02, deepWater: 0x04, chokepoint: 0x08,
  blocked: 0x10, road: 0x20, downhill: 0x40, platform: 0x80,
} as const;

export interface NavHeader {
  readonly version: number;
  readonly flags: number;
  readonly everSha1: string;
  readonly bmin: readonly [number, number, number];
  readonly bmax: readonly [number, number, number];
  readonly waterLevel: number;
  readonly coverCount: number;
  readonly tacCols: number;
  readonly tacRows: number;
  readonly tacCellM: number;
  readonly tacOrigin: readonly [number, number];
}

/**
 * Every ground polygon of one tier. `ring[i]` is the polygon's outline as x, z pairs in world
 * metres; `y[i]` the mean height of its corners.
 */
export interface NavTier {
  readonly polyCount: number;
  readonly rings: Float32Array[];
  readonly heights: Float32Array;
  readonly areas: Uint8Array;
  readonly flags: Uint16Array;
}

export interface NavCover {
  readonly pos: readonly [number, number, number];
  readonly coverDir: readonly [number, number];
  readonly retreatDir: readonly [number, number];
  readonly halfAngleDeg: number;
  readonly heightM: number;
  readonly widthM: number;
  /** 1 full cover, 2 hull-down. */
  readonly kind: number;
  /** Corner spots to look past the cover from, left and right of coverDir, when the bake found one. */
  readonly peekLeft: readonly [number, number, number] | undefined;
  readonly peekRight: readonly [number, number, number] | undefined;
}

/** Tactical grid, row-major from tacOrigin: each cell is exposure, clearance, team 1 and 2 priors. */
export interface NavTactical {
  readonly cols: number;
  readonly rows: number;
  readonly cellM: number;
  readonly origin: readonly [number, number];
  readonly exposure: Uint8Array;
  readonly clearanceHalfM: Uint8Array;
}

export interface NavPack {
  readonly header: NavHeader;
  readonly tiers: NavTier[];
  readonly covers: NavCover[];
  readonly tactical: NavTactical;
}

export class NavPackError extends Error {}

const NAV_MAGIC = 'WTONAV\0\x01';
const NAV_VERSION = 1;
const TIER_COUNT = 3;
const HEADER_BYTES = 124;
const COVER_BYTES = 68;
const NAV_PARAMS_BYTES = 28;
const TILE_HEADER_BYTES = 100;
const POLY_BYTES = 32;
const VERTS_PER_POLY = 6;
const DT_NULL_IDX = 0xffff;
const DT_POLYTYPE_GROUND = 0;

function align4(n: number): number {
  return (n + 3) & ~3;
}

function readHeader(view: DataView): NavHeader & { tierOffsets: number[]; tierSizes: number[]; coverOffset: number; tacOffset: number } {
  if (view.byteLength < HEADER_BYTES) throw new NavPackError('file shorter than the pack header');
  let magic = '';
  for (let i = 0; i < 8; i++) magic += String.fromCharCode(view.getUint8(i));
  const version = view.getUint32(8, true);
  if (magic !== NAV_MAGIC || version !== NAV_VERSION || view.getUint32(64, true) !== TIER_COUNT) {
    throw new NavPackError(`not a version ${NAV_VERSION} navigation pack`);
  }
  let sha = '';
  for (let i = 0; i < 20; i++) sha += view.getUint8(16 + i).toString(16).padStart(2, '0');
  const f = (at: number): number => view.getFloat32(at, true);
  const u = (at: number): number => view.getUint32(at, true);
  return {
    version,
    flags: u(12),
    everSha1: sha,
    bmin: [f(36), f(40), f(44)],
    bmax: [f(48), f(52), f(56)],
    waterLevel: f(60),
    tierOffsets: [u(68), u(72), u(76)],
    tierSizes: [u(80), u(84), u(88)],
    coverOffset: u(92),
    coverCount: u(96),
    tacOffset: u(100),
    tacCols: u(104),
    tacRows: u(108),
    tacCellM: f(112),
    tacOrigin: [f(116), f(120)],
  };
}

interface TierBuilder {
  rings: Float32Array[];
  heights: number[];
  areas: number[];
  flags: number[];
}

function readTile(view: DataView, at: number, size: number, out: TierBuilder): void {
  if (size < TILE_HEADER_BYTES) throw new NavPackError('Detour tile shorter than its header');
  const polyCount = view.getInt32(at + 24, true);
  const vertCount = view.getInt32(at + 28, true);
  const vertsAt = at + align4(TILE_HEADER_BYTES);
  const polysAt = vertsAt + align4(vertCount * 12);
  if (polysAt + polyCount * POLY_BYTES > at + size) throw new NavPackError('Detour tile polygons truncated');
  for (let p = 0; p < polyCount; p++) {
    const pa = polysAt + p * POLY_BYTES;
    const n = view.getUint8(pa + 30);
    const areaAndType = view.getUint8(pa + 31);
    if (areaAndType >> 6 !== DT_POLYTYPE_GROUND || n < 3) continue;
    const ring = new Float32Array(n * 2);
    let ySum = 0;
    for (let k = 0; k < n && k < VERTS_PER_POLY; k++) {
      const vi = view.getUint16(pa + 4 + k * 2, true);
      if (vi === DT_NULL_IDX || vi >= vertCount) throw new NavPackError('Detour polygon vertex out of range');
      const va = vertsAt + vi * 12;
      ring[k * 2] = view.getFloat32(va, true);
      ySum += view.getFloat32(va + 4, true);
      ring[k * 2 + 1] = view.getFloat32(va + 8, true);
    }
    out.rings.push(ring);
    out.heights.push(ySum / n);
    out.areas.push(areaAndType & 0x3f);
    out.flags.push(view.getUint16(pa + 28, true));
  }
}

function readTier(view: DataView, offset: number, size: number): NavTier {
  if (offset + size > view.byteLength || size < NAV_PARAMS_BYTES + 4) throw new NavPackError('tier outside the file');
  const end = offset + size;
  const tileCount = view.getUint32(offset + NAV_PARAMS_BYTES, true);
  let at = offset + NAV_PARAMS_BYTES + 4;
  const out: TierBuilder = { rings: [], heights: [], areas: [], flags: [] };
  for (let t = 0; t < tileCount; t++) {
    if (at + 4 > end) throw new NavPackError(`tile ${t} header truncated`);
    const tileSize = view.getUint32(at, true);
    at += 4;
    if (tileSize === 0 || at + tileSize > end) throw new NavPackError(`tile ${t} truncated`);
    readTile(view, at, tileSize, out);
    at += tileSize;
  }
  return {
    polyCount: out.rings.length,
    rings: out.rings,
    heights: Float32Array.from(out.heights),
    areas: Uint8Array.from(out.areas),
    flags: Uint16Array.from(out.flags),
  };
}

function readCovers(view: DataView, offset: number, count: number): NavCover[] {
  if (offset + count * COVER_BYTES > view.byteLength) throw new NavPackError('cover points outside the file');
  const covers: NavCover[] = [];
  for (let i = 0; i < count; i++) {
    const a = offset + i * COVER_BYTES;
    const f = (k: number): number => view.getFloat32(a + k * 4, true);
    covers.push({
      pos: [f(0), f(1), f(2)],
      coverDir: [f(3), f(4)],
      retreatDir: [f(5), f(6)],
      halfAngleDeg: f(13),
      heightM: f(14),
      widthM: f(15),
      kind: view.getUint8(a + 64),
      peekLeft: view.getUint8(a + 65) ? [f(7), f(8), f(9)] : undefined,
      peekRight: view.getUint8(a + 66) ? [f(10), f(11), f(12)] : undefined,
    });
  }
  return covers;
}

function readTactical(view: DataView, h: ReturnType<typeof readHeader>): NavTactical {
  const cells = h.tacCols * h.tacRows;
  if (h.tacOffset + cells * 4 > view.byteLength) throw new NavPackError('tactical grid outside the file');
  const exposure = new Uint8Array(cells);
  const clearance = new Uint8Array(cells);
  for (let i = 0; i < cells; i++) {
    exposure[i] = view.getUint8(h.tacOffset + i * 4);
    clearance[i] = view.getUint8(h.tacOffset + i * 4 + 1);
  }
  return { cols: h.tacCols, rows: h.tacRows, cellM: h.tacCellM, origin: h.tacOrigin, exposure, clearanceHalfM: clearance };
}

/** Parses a whole `.wtonav` file. Throws NavPackError when the bytes are not a valid pack. */
export function readNavPack(bytes: Uint8Array): NavPack {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const h = readHeader(view);
  const tiers: NavTier[] = [];
  for (let t = 0; t < TIER_COUNT; t++) tiers.push(readTier(view, h.tierOffsets[t] ?? 0, h.tierSizes[t] ?? 0));
  const header: NavHeader = {
    version: h.version, flags: h.flags, everSha1: h.everSha1, bmin: h.bmin, bmax: h.bmax,
    waterLevel: h.waterLevel, coverCount: h.coverCount, tacCols: h.tacCols, tacRows: h.tacRows,
    tacCellM: h.tacCellM, tacOrigin: h.tacOrigin,
  };
  return { header, tiers, covers: readCovers(view, h.coverOffset, h.coverCount), tactical: readTactical(view, h) };
}
