/**
 * The navigation image draped over the 3D terrain, drawn once into an offscreen canvas: walkable polygons of one mesh tier coloured
 * by surface, optionally the tactical grid's exposure and the baked cover points.
 */
import { NAV_AREA_NAMES, type NavPack } from '@wto/ground-sim';

export interface MapLayer {
  readonly canvas: HTMLCanvasElement;
  /** World x of the canvas's left edge and world z of its top edge. */
  readonly x0: number;
  readonly z1: number;
  readonly pxPerM: number;
}

export interface MapLayerOptions {
  readonly tier: number;
  readonly exposure: boolean;
  readonly covers: boolean;
}

const AREA_COLORS: Readonly<Record<string, string>> = {
  road: '#77786a', bridge: '#a0a090', ground: '#3d4a33', rough: '#5a4d34', forest: '#29402a',
  crushable: '#4f5f35', shallowWater: '#35607a', chokepoint: '#7a6a35', exposed: '#5f5f33',
  deepWater: '#1d3a66', noGo: '#3a2626',
};

export function buildMapLayer(pack: NavPack, opts: MapLayerOptions): MapLayer {
  const [x0, , z0] = pack.header.bmin;
  const [x1, , z1] = pack.header.bmax;
  const pxPerM = Math.min(2, 4096 / Math.max(x1 - x0, z1 - z0));
  const canvas = document.createElement('canvas');
  canvas.width = Math.ceil((x1 - x0) * pxPerM);
  canvas.height = Math.ceil((z1 - z0) * pxPerM);
  const ctx = canvas.getContext('2d');
  if (ctx === null) return { canvas, x0, z1, pxPerM };
  // Off the mesh (buildings, steep or blocked ground) when draped over the 3D terrain.
  ctx.fillStyle = '#55584f';
  ctx.fillRect(0, 0, canvas.width, canvas.height);
  const tier = pack.tiers[opts.tier] ?? pack.tiers[1];
  if (tier !== undefined) {
    for (let area = 1; area < NAV_AREA_NAMES.length; area++) {
      ctx.beginPath();
      for (let i = 0; i < tier.polyCount; i++) {
        if (tier.areas[i] !== area) continue;
        const ring = tier.rings[i];
        if (ring === undefined) continue;
        for (let k = 0; k < ring.length; k += 2) {
          const px = ((ring[k] ?? 0) - x0) * pxPerM;
          const py = (z1 - (ring[k + 1] ?? 0)) * pxPerM;
          if (k === 0) ctx.moveTo(px, py);
          else ctx.lineTo(px, py);
        }
        ctx.closePath();
      }
      ctx.fillStyle = AREA_COLORS[NAV_AREA_NAMES[area] ?? ''] ?? '#444';
      ctx.fill();
    }
  }
  if (opts.exposure) drawExposure(ctx, pack, x0, z1, pxPerM);
  if (opts.covers) drawCovers(ctx, pack, x0, z1, pxPerM);
  return { canvas, x0, z1, pxPerM };
}

function drawExposure(ctx: CanvasRenderingContext2D, pack: NavPack, x0: number, z1: number, pxPerM: number): void {
  const g = pack.tactical;
  const cell = g.cellM * pxPerM;
  for (let r = 0; r < g.rows; r++) {
    for (let c = 0; c < g.cols; c++) {
      const e = g.exposure[r * g.cols + c] ?? 0;
      if (e < 16) continue;
      ctx.fillStyle = `rgba(255, 80, 40, ${(e / 255) * 0.45})`;
      const wx = g.origin[0] + c * g.cellM;
      const wz = g.origin[1] + r * g.cellM;
      ctx.fillRect((wx - x0) * pxPerM, (z1 - wz - g.cellM) * pxPerM, cell, cell);
    }
  }
}

function drawCovers(ctx: CanvasRenderingContext2D, pack: NavPack, x0: number, z1: number, pxPerM: number): void {
  for (const cv of pack.covers) {
    const px = (cv.pos[0] - x0) * pxPerM;
    const py = (z1 - cv.pos[2]) * pxPerM;
    ctx.strokeStyle = cv.kind === 1 ? 'rgba(120, 220, 255, 0.8)' : 'rgba(255, 230, 120, 0.8)';
    ctx.beginPath();
    ctx.moveTo(px, py);
    ctx.lineTo(px + cv.coverDir[0] * 6 * pxPerM, py - cv.coverDir[1] * 6 * pxPerM);
    ctx.stroke();
  }
}
