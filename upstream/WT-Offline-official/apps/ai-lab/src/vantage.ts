/**
 * The offline vantage bake (tools/navgen/vantage) in the lab: its places scored for one team and
 * one capture zone, drawn over the navigation image, and the sight lines of a picked place.
 */
import type { MapLayer } from './mapLayer.ts';

export interface VantageZone {
  readonly name: string;
  readonly x: number;
  readonly z: number;
  readonly radius: number;
  readonly targets: readonly number[];
}

export interface VantageRoute {
  readonly army: number;
  readonly zone: number;
  readonly lengthM: number;
  readonly targets: readonly number[];
  readonly line: readonly [number, number][];
}

export interface VantagePlace {
  readonly x: number;
  readonly y: number;
  readonly z: number;
  /** 0 open ground, 1 cover, 2 hull-down cover, 3 peek spot. */
  readonly kind: number;
  readonly see: Uint8Array;
  readonly hull: Uint8Array;
  readonly retreat: number;
  readonly retreatM: number;
  readonly retreatLine?: readonly [number, number][];
}

export interface Vantage {
  readonly level: string;
  readonly mission: string;
  readonly variant: string;
  readonly maxSightM: number;
  readonly area?: readonly [number, number, number, number];
  readonly zones: readonly VantageZone[];
  readonly routes: readonly VantageRoute[];
  readonly targets: readonly [number, number, number][];
  readonly places: readonly VantagePlace[];
}

export const PLACE_KIND_ZH = ['空地', '掩体', '车体掩蔽', '探头点'] as const;

function bits(b64: string): Uint8Array {
  const raw = atob(b64);
  const out = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) out[i] = raw.charCodeAt(i);
  return out;
}

export function has(b: Uint8Array, t: number): boolean {
  return ((b[t >> 3] ?? 0) >> (t & 7) & 1) === 1;
}

interface RawPlace {
  x: number; y: number; z: number; kind: number; see: string; hull: string;
  retreat: number; retreatM: number; retreatLine?: [number, number][];
}
interface RawVantage {
  level: string; mission: string; variant: string; params: { maxSightM: number };
  area?: [number, number, number, number];
  zones: VantageZone[]; routes: VantageRoute[]; targets: [number, number, number][]; stations: RawPlace[];
}

export function parseVantage(raw: unknown): Vantage {
  const v = raw as RawVantage;
  return {
    level: v.level, mission: v.mission, variant: v.variant, maxSightM: v.params.maxSightM,
    ...(v.area ? { area: v.area } : {}),
    zones: v.zones, routes: v.routes, targets: v.targets,
    places: v.stations.map((s) => ({ ...s, see: bits(s.see), hull: bits(s.hull) })),
  };
}

export type VantageMetric = 'zone' | 'routes' | 'hidden' | 'exposed';

export const METRIC_ZH: Readonly<Record<VantageMetric, string>> = {
  zone: '看得到点内', routes: '看得到敌方来路', hidden: '只露炮塔', exposed: '被敌方来路看到',
};

export interface VantageView {
  /** The team the places are for; the enemy routes are the other team's. */
  readonly army: number;
  readonly zone: number;
  readonly metric: VantageMetric;
}

/** The enemy's route targets to the zone, each once. */
export function enemyTargets(v: Vantage, view: VantageView): number[] {
  const set = new Set<number>();
  for (const r of v.routes) if (r.army !== view.army && r.zone === view.zone) for (const t of r.targets) set.add(t);
  return [...set];
}

export interface PlaceScore {
  /** Share of the zone's points seen. */
  readonly zone: number;
  /** Share of the enemy route points within sight range that are seen. */
  readonly routes: number;
  /** Of the zone and enemy route points seen, the share that do not see the hull. */
  readonly hidden: number;
  /** Share of the enemy route points within sight range that see the hull. */
  readonly exposed: number;
}

export function scorePlace(v: Vantage, p: VantagePlace, zoneTargets: readonly number[], enemy: readonly number[]): PlaceScore {
  const zoneSeen = zoneTargets.filter((t) => has(p.see, t));
  const maxSq = v.maxSightM * v.maxSightM;
  const inRange = enemy.filter((t) => { const q = v.targets[t]!; return (q[0] - p.x) ** 2 + (q[2] - p.z) ** 2 <= maxSq; });
  const routeSeen = inRange.filter((t) => has(p.see, t));
  const seen = [...zoneSeen, ...routeSeen];
  const hullSeen = seen.filter((t) => has(p.hull, t)).length;
  return {
    zone: zoneTargets.length ? zoneSeen.length / zoneTargets.length : 0,
    routes: inRange.length ? routeSeen.length / inRange.length : 0,
    hidden: seen.length ? 1 - hullSeen / seen.length : 0,
    exposed: inRange.length ? inRange.filter((t) => has(p.hull, t)).length / inRange.length : 0,
  };
}

/** Red (0) through yellow to green (1); `exposed` is drawn the other way round. */
function colorOf(value: number, metric: VantageMetric): string {
  const v = metric === 'exposed' ? 1 - value : value;
  const r = Math.round(255 * Math.min(1, 2 * (1 - v)));
  const g = Math.round(255 * Math.min(1, 2 * v));
  return `rgb(${r}, ${g}, 40)`;
}

/** The navigation image with the vantage places, routes and zone, and a picked place's sight lines. */
export function drawVantage(base: MapLayer, v: Vantage, view: VantageView, picked: number | undefined): MapLayer {
  const canvas = document.createElement('canvas');
  canvas.width = base.canvas.width;
  canvas.height = base.canvas.height;
  const ctx = canvas.getContext('2d');
  if (ctx === null) return base;
  ctx.drawImage(base.canvas, 0, 0);
  const k = base.pxPerM;
  const px = (x: number): number => (x - base.x0) * k;
  const py = (z: number): number => (base.z1 - z) * k;
  if (v.area !== undefined) {
    const [ax0, az0, ax1, az1] = v.area;
    ctx.save();
    ctx.strokeStyle = 'rgba(255, 255, 255, 0.45)';
    ctx.lineWidth = Math.max(1, 1.5 * k);
    ctx.setLineDash([Math.max(4, 12 * k), Math.max(3, 8 * k)]);
    ctx.strokeRect(px(ax0), py(az1), (ax1 - ax0) * k, (az1 - az0) * k);
    ctx.restore();
  }
  ctx.lineWidth = Math.max(1, 2.5 * k);
  for (const r of v.routes) {
    if (r.zone !== view.zone) continue;
    ctx.strokeStyle = r.army === view.army ? 'rgba(90, 160, 255, 0.55)' : 'rgba(255, 70, 70, 0.85)';
    ctx.beginPath();
    r.line.forEach(([x, z], i) => { if (i === 0) ctx.moveTo(px(x), py(z)); else ctx.lineTo(px(x), py(z)); });
    ctx.stroke();
  }
  const zone = v.zones[view.zone];
  if (zone !== undefined) {
    ctx.strokeStyle = 'rgba(255, 255, 255, 0.9)';
    ctx.beginPath();
    ctx.arc(px(zone.x), py(zone.z), zone.radius * k, 0, Math.PI * 2);
    ctx.stroke();
  }
  const enemy = enemyTargets(v, view);
  const zoneTargets = zone?.targets ?? [];
  const dot = Math.max(1.5, 2.2 * k);
  v.places.forEach((p) => {
    const s = scorePlace(v, p, zoneTargets, enemy);
    if (view.metric !== 'exposed' && s.zone === 0 && s.routes === 0) return;
    ctx.fillStyle = colorOf(s[view.metric], view.metric);
    ctx.fillRect(px(p.x) - dot, py(p.z) - dot, dot * 2, dot * 2);
  });
  const p = picked === undefined ? undefined : v.places[picked];
  if (p !== undefined) {
    ctx.lineWidth = Math.max(1, 1.2 * k);
    for (const t of [...zoneTargets, ...enemy]) {
      if (!has(p.see, t)) continue;
      const q = v.targets[t]!;
      ctx.strokeStyle = has(p.hull, t) ? 'rgba(255, 160, 40, 0.8)' : 'rgba(80, 255, 120, 0.8)';
      ctx.beginPath(); ctx.moveTo(px(p.x), py(p.z)); ctx.lineTo(px(q[0]), py(q[2])); ctx.stroke();
    }
    const back = v.places[p.retreat];
    if (back !== undefined) {
      const rLine = p.retreatLine && p.retreatLine.length >= 2 ? p.retreatLine : [[p.x, p.z], [back.x, back.z]] as const;
      ctx.strokeStyle = 'rgba(80, 220, 255, 1)';
      ctx.lineWidth = Math.max(1, 3 * k);
      ctx.beginPath();
      rLine.forEach(([x, z], i) => { if (i === 0) ctx.moveTo(px(x), py(z)); else ctx.lineTo(px(x), py(z)); });
      ctx.stroke();
      ctx.fillStyle = 'rgba(80, 220, 255, 1)';
      ctx.beginPath(); ctx.arc(px(back.x), py(back.z), dot * 1.6, 0, Math.PI * 2); ctx.fill();
    }
    ctx.strokeStyle = '#fff';
    ctx.lineWidth = Math.max(1, 1.5 * k);
    ctx.strokeRect(px(p.x) - dot * 2.5, py(p.z) - dot * 2.5, dot * 5, dot * 5);
  }
  return { canvas, x0: base.x0, z1: base.z1, pxPerM: base.pxPerM };
}

/** The place nearest to x, z within `withinM`, or undefined. */
export function nearestPlace(v: Vantage, x: number, z: number, withinM: number): number | undefined {
  let best: number | undefined; let bestD = withinM;
  v.places.forEach((p, i) => { const d = Math.hypot(p.x - x, p.z - z); if (d <= bestD) { bestD = d; best = i; } });
  return best;
}
