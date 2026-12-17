/**
 * Every vehicle as simple shapes that tell its kind at a glance:
 * - hull tilted by its pitch and roll, with a light sloped front plate and a dark engine deck at the
 *   rear, so front and back differ;
 * - tracks along the sides, or wheels for wheeled vehicles;
 * - a turret box and barrel turned to the gun's heading and pitch; a casemate with the gun in the
 *   hull for vehicles without a turret; an open ring with twin thin barrels for automatic guns;
 * - a muzzle flash for a moment after each shot.
 * Size and kind come from the unit's model (WTO_AI|UNIT and the simulator's vehicle list), else
 * from the bot's vehicle class.
 */
import { sceneHeightAt, type SceneTerrain } from '@wto/ground-sim';
import {
  BoxGeometry, Color, CylinderGeometry, Group, Mesh, MeshBasicMaterial, MeshLambertMaterial, SphereGeometry, type Object3D,
} from 'three';
import { CSS2DObject } from 'three/addons/renderers/CSS2DRenderer.js';
import type { UnitAt } from '../frames.ts';
import { DEG } from './coords.ts';

/** A unit's model: hull length and width (m) and what kind of vehicle it is. */
export interface ModelInfo {
  readonly name: string;
  readonly length: number;
  readonly width: number;
  readonly wheeled: boolean;
  readonly turret: boolean;
  readonly autocannon: boolean;
}

/** Length, width, hull height per vehicle class (medium, light, heavy, tank destroyer, SPAA). */
const SIZES: readonly (readonly [number, number, number])[] = [
  [7, 3.4, 1.3], [6, 3, 1.1], [7.6, 3.6, 1.4], [7, 3.3, 1.2], [6.5, 3.1, 1.2],
];

export const ARMY_HEX: Readonly<Record<number, number>> = { 1: 0x4aa3ff, 2: 0xff5c5c };
const DEAD = new Color(0x4a4a4a);
const SELECTED = new Color(0x6a5200);
const NONE = new Color(0);
const RUNNING_GEAR = 0x2b2b2b;
const ENGINE_DECK = 0x1d2022;
/** Tints of the hull, front plate and turret over the army colour. */
const TINTS = [1, 1.6, 0.8] as const;

/** A trace height further than this from the terrain is kept (bridge, building, platform). */
const OFF_GROUND_M = 1.5;

export interface Tank {
  readonly root: Group;
  readonly turret: Group;
  readonly barrel: Group;
  readonly flash: Mesh;
  readonly label: CSS2DObject;
  /** Hull, front plate, turret, running gear and deck materials (the first three are tinted by army). */
  readonly mats: MeshLambertMaterial[];
  /** Turret top above the hull origin, where lines and the gun camera start. */
  readonly eyeY: number;
  readonly length: number;
  readonly modelKey: string;
}

interface Shape {
  readonly len: number;
  readonly wid: number;
  readonly hh: number;
  readonly wheeled: boolean;
  readonly turret: boolean;
  readonly autocannon: boolean;
}

function shapeOf(u: UnitAt, model: ModelInfo | undefined): Shape {
  const cls = u.bot?.vehicleClass ?? (u.unit.light ? 1 : 0);
  const [len, wid, hh] = SIZES[cls] ?? SIZES[0] ?? [7, 3.4, 1.3];
  if (model === undefined) return { len, wid, hh, wheeled: false, turret: cls !== 3, autocannon: cls === 4 };
  return {
    len: model.length, wid: model.width, hh: Math.min(1.5, Math.max(0.9, model.length * 0.18)),
    wheeled: model.wheeled, turret: model.turret, autocannon: model.autocannon,
  };
}

function box(w: number, h: number, d: number, mat: MeshLambertMaterial, x: number, y: number, z: number): Mesh {
  const m = new Mesh(new BoxGeometry(w, h, d), mat);
  m.position.set(x, y, z);
  return m;
}

/** Tracks along both sides, or three axles of wheels. */
function runningGear(s: Shape, mat: MeshLambertMaterial): Mesh[] {
  const side = s.wid / 2 - s.wid * 0.08;
  if (!s.wheeled) {
    return [side, -side].map((z) => box(s.len * 0.96, s.hh * 0.5, s.wid * 0.16, mat, 0, s.hh * 0.25, z));
  }
  const r = s.hh * 0.34;
  const out: Mesh[] = [];
  for (const x of [-0.32, 0, 0.32]) {
    for (const z of [side, -side]) {
      const wheel = new Mesh(new CylinderGeometry(r, r, s.wid * 0.14, 12), mat);
      wheel.rotation.x = Math.PI / 2;
      wheel.position.set(x * s.len, r, z);
      out.push(wheel);
    }
  }
  return out;
}

/** The hull with its sloped light front plate and dark rear deck. */
function hull(s: Shape, hullMat: MeshLambertMaterial, frontMat: MeshLambertMaterial, deckMat: MeshLambertMaterial): Mesh[] {
  const base = s.wheeled ? s.hh * 0.45 : s.hh * 0.3;
  const height = s.hh - base * 0.5;
  const body = box(s.len * 0.86, height, s.wid * 0.74, hullMat, -s.len * 0.04, s.hh - height / 2, 0);
  const plate = box(s.len * 0.16, s.hh * 0.9, s.wid * 0.74, frontMat, s.len * 0.42, base + s.hh * 0.3, 0);
  plate.rotation.z = -35 * DEG;
  const deck = box(s.len * 0.2, s.hh * 0.12, s.wid * 0.6, deckMat, -s.len * 0.36, s.hh + s.hh * 0.02, 0);
  return [body, plate, deck];
}

/** Turret (or casemate) group with its barrel group; the barrel points along +x. */
function gun(s: Shape, turretMat: MeshLambertMaterial): { turret: Group; barrel: Group; flash: Mesh; top: number } {
  const turret = new Group();
  const barrel = new Group();
  let top: number;
  let barrelLen = s.len * 0.7;
  if (!s.turret) {
    // Casemate: a fixed superstructure at the front, the gun from its face.
    turret.position.set(s.len * 0.1, s.hh, 0);
    const th = s.hh * 0.55;
    turret.add(box(s.len * 0.5, th, s.wid * 0.7, turretMat, 0, th / 2, 0));
    barrel.position.set(s.len * 0.25, th * 0.5, 0);
    top = s.hh + th;
  } else if (s.autocannon) {
    turret.position.set(-s.len * 0.05, s.hh, 0);
    const ring = new Mesh(new CylinderGeometry(s.wid * 0.32, s.wid * 0.36, s.hh * 0.45, 16, 1, true), turretMat);
    ring.position.y = s.hh * 0.22;
    turret.add(ring);
    barrel.position.set(0, s.hh * 0.45, 0);
    barrelLen = s.len * 0.45;
    top = s.hh * 1.45;
  } else {
    turret.position.set(-s.len * 0.05, s.hh, 0);
    const th = s.hh * 0.65;
    turret.add(box(s.len * 0.46, th, s.wid * 0.66, turretMat, 0, th / 2, 0));
    barrel.position.set(s.len * 0.2, th * 0.55, 0);
    top = s.hh + th;
  }
  for (const z of s.autocannon ? [-0.18, 0.18] : [0]) {
    const r = s.autocannon ? 0.05 : 0.1;
    const tube = new Mesh(new CylinderGeometry(r, r * 1.2, barrelLen, 8), turretMat);
    tube.rotation.z = -Math.PI / 2;
    tube.position.set(barrelLen / 2, 0, z);
    barrel.add(tube);
  }
  const flash = new Mesh(new SphereGeometry(s.autocannon ? 0.5 : 0.9, 10, 8),
    new MeshBasicMaterial({ color: 0xffb040, transparent: true, depthWrite: false }));
  flash.position.x = barrelLen + 0.4;
  flash.visible = false;
  barrel.add(flash);
  turret.add(barrel);
  return { turret, barrel, flash, top };
}

function makeTank(u: UnitAt, model: ModelInfo | undefined): Tank {
  const s = shapeOf(u, model);
  const hullMat = new MeshLambertMaterial();
  const frontMat = new MeshLambertMaterial();
  const turretMat = new MeshLambertMaterial();
  const gearMat = new MeshLambertMaterial({ color: RUNNING_GEAR });
  const deckMat = new MeshLambertMaterial({ color: ENGINE_DECK });
  const root = new Group();
  root.rotation.order = 'YZX';
  const g = gun(s, turretMat);
  root.add(...runningGear(s, gearMat), ...hull(s, hullMat, frontMat, deckMat), g.turret);
  const div = document.createElement('div');
  div.className = 'tank-label';
  const label = new CSS2DObject(div);
  label.position.y = g.top + 2.5;
  root.add(label);
  root.traverse((o) => { if (o instanceof Mesh && o !== g.flash) o.userData['eid'] = u.unit.eid; });
  return {
    root, turret: g.turret, barrel: g.barrel, flash: g.flash, label, mats: [hullMat, frontMat, turretMat, gearMat, deckMat],
    eyeY: g.top, length: s.len, modelKey: model?.name ?? '',
  };
}

export class TankPool {
  readonly group = new Group();
  private readonly tanks = new Map<string, Tank>();

  constructor(private readonly terrain: SceneTerrain | undefined) {}

  get(eid: string): Tank | undefined {
    return this.tanks.get(eid);
  }

  /** Meshes to pick with a ray. */
  pickables(): Object3D[] {
    const out: Object3D[] = [];
    for (const t of this.tanks.values()) {
      if (t.root.visible) t.root.traverse((o) => { if (o instanceof Mesh && o.userData['eid'] !== undefined) out.push(o); });
    }
    return out;
  }

  terrainY(x: number, z: number): number {
    return this.terrain === undefined ? 0 : sceneHeightAt(this.terrain, x, z);
  }

  /** Ground height for the vehicle: the terrain unless the trace puts it clearly above or below. */
  groundY(x: number, y: number, z: number): number {
    if (this.terrain === undefined) return y;
    const g = sceneHeightAt(this.terrain, x, z);
    return Math.abs(y - g) <= OFF_GROUND_M ? g : y;
  }

  /**
   * Places every unit of the moment. `models` gives each unit's model, `flashes` the muzzle flash
   * strength (0..1) of units that just fired, `labels` the text over each vehicle.
   */
  update(units: ReadonlyMap<string, UnitAt>, selected: string | undefined, labels: (u: UnitAt) => string | undefined,
    models: ReadonlyMap<string, ModelInfo>, flashes: ReadonlyMap<string, number>): void {
    for (const [eid, t] of this.tanks) if (!units.has(eid)) t.root.visible = false;
    for (const u of units.values()) {
      const model = models.get(u.unit.eid);
      let t = this.tanks.get(u.unit.eid);
      if (t !== undefined && t.modelKey !== (model?.name ?? '')) {
        this.remove(t);
        t = undefined;
      }
      if (t === undefined) {
        t = makeTank(u, model);
        this.tanks.set(u.unit.eid, t);
        this.group.add(t.root);
      }
      this.place(t, u, u.unit.eid === selected, labels(u), flashes.get(u.unit.eid) ?? 0);
    }
  }

  private place(t: Tank, u: UnitAt, selected: boolean, label: string | undefined, flash: number): void {
    t.root.visible = true;
    t.root.position.set(u.x, this.groundY(u.x, u.y, u.z), -u.z);
    t.root.rotation.set(u.hullRoll * DEG, u.yaw * DEG, u.hullPitch * DEG);
    const rel = ((((u.gunYaw - u.yaw) % 360) + 540) % 360) - 180;
    t.turret.rotation.y = rel * DEG;
    const hullSlope = u.hullPitch * Math.cos(rel * DEG) + u.hullRoll * Math.sin(rel * DEG);
    t.barrel.rotation.z = (u.gunPitch - hullSlope) * DEG;
    const base = u.unit.alive ? new Color(ARMY_HEX[u.unit.army] ?? 0xcccccc) : DEAD;
    TINTS.forEach((k, i) => {
      const m = t.mats[i];
      if (m === undefined) return;
      m.color.copy(base).multiplyScalar(k);
      m.emissive.copy(selected ? SELECTED : NONE);
    });
    t.flash.visible = flash > 0 && u.unit.alive;
    t.flash.scale.setScalar(0.4 + flash);
    (t.flash.material as MeshBasicMaterial).opacity = flash;
    t.label.visible = label !== undefined;
    if (label !== undefined) t.label.element.textContent = label;
    t.label.element.classList.toggle('human', u.unit.human);
  }

  private remove(t: Tank): void {
    this.group.remove(t.root);
    t.root.traverse((o) => {
      if (!(o instanceof Mesh)) return;
      o.geometry.dispose();
      if (o === t.flash) (o.material as MeshBasicMaterial).dispose();
    });
    for (const m of t.mats) m.dispose();
    t.label.element.remove();
  }

  dispose(): void {
    for (const t of this.tanks.values()) this.remove(t);
    this.tanks.clear();
  }
}
