/**
 * What is drawn over the map for one moment, rebuilt every update: goal, target and look lines,
 * the aim (the barrel's actual heading in white, the wished one in yellow, as long as the target is
 * far, so the angle between them is the aim error), the gun's view cone, recent shots and hits,
 * deaths so far, and the capture zones. A target line takes the colour of the trigger's verdict
 * (the deny legend: green fires, orange and yellow still aiming, red hit chance too low).
 */
import type { TraceBattle } from '@wto/ground-sim';
import {
  AdditiveBlending, BufferAttribute, BufferGeometry, Color, DoubleSide, Group, LineBasicMaterial,
  LineSegments, Mesh, MeshBasicMaterial, Points, PointsMaterial,
} from 'three';
import { eventsBetween, type SceneAt, type UnitAt } from '../frames.ts';
import { DENY_COLORS } from '../labels.ts';
import { DEG } from './coords.ts';
import { ARMY_HEX, type TankPool } from './tanks.ts';

export interface Layers {
  readonly goals: boolean;
  readonly links: boolean;
  readonly cones: boolean;
  readonly labels: boolean;
  readonly events: boolean;
  /** Barrel and wished heading for every bot (always for the selected one). */
  readonly aim: boolean;
}

const GUN_FOV_HALF_DEG = 30;
const CONE_M = 120;
const CONE_STEPS = 12;
const EVENT_WINDOW_SEC = 2;
const CAP_STEPS = 64;
const AIM_MIN_M = 25;
const AIM_MAX_M = 400;

/** Line segments with per-vertex colour, refilled from scratch on every update. */
class Lines {
  readonly obj: LineSegments;
  private pos: number[] = [];
  private col: number[] = [];

  constructor(opacity: number, additive = false) {
    const mat = new LineBasicMaterial({ vertexColors: true, transparent: true, opacity, depthTest: !additive });
    if (additive) mat.blending = AdditiveBlending;
    this.obj = new LineSegments(new BufferGeometry(), mat);
    this.obj.frustumCulled = false;
  }

  add(ax: number, ay: number, az: number, bx: number, by: number, bz: number, c: Color): void {
    this.pos.push(ax, ay, -az, bx, by, -bz);
    this.col.push(c.r, c.g, c.b, c.r, c.g, c.b);
  }

  flush(): void {
    const g = this.obj.geometry;
    g.setAttribute('position', new BufferAttribute(Float32Array.from(this.pos), 3));
    g.setAttribute('color', new BufferAttribute(Float32Array.from(this.col), 3));
    g.computeBoundingSphere();
    this.pos = [];
    this.col = [];
  }
}

const C = {
  goal: new Color(0x9aa4ad), targetLost: new Color(0x803030),
  look: new Color(0xffa028), wish: new Color(0xffe14a), barrel: new Color(0xffffff), shot: new Color(0xffff78), dead1: new Color(ARMY_HEX[1]),
  dead2: new Color(ARMY_HEX[2]), cap: new Color(0xdddddd), observe: new Color(0x4dd0e1), hold: new Color(0x9575cd),
};
/** Length of the observation (free look) and held threat direction lines. */
const OBSERVE_M = 60;
const HOLD_M = 120;

export class Overlays {
  readonly group = new Group();
  private readonly faint = new Lines(0.35);
  private readonly bold = new Lines(0.9);
  private readonly shots = new Lines(1, true);
  private readonly cones: Mesh;
  private readonly hits: Points;

  constructor(private readonly tanks: TankPool) {
    this.cones = new Mesh(new BufferGeometry(), new MeshBasicMaterial({
      color: 0xffffc8, transparent: true, opacity: 0.08, side: DoubleSide, depthWrite: false,
    }));
    this.cones.frustumCulled = false;
    this.hits = new Points(new BufferGeometry(), new PointsMaterial({ size: 6, sizeAttenuation: false, vertexColors: true }));
    this.hits.frustumCulled = false;
    this.group.add(this.faint.obj, this.bold.obj, this.shots.obj, this.cones, this.hits);
  }

  /** Height where lines leave a vehicle: its turret top. */
  private eye(u: UnitAt): number {
    return this.tanks.groundY(u.x, u.y, u.z) + (this.tanks.get(u.unit.eid)?.eyeY ?? 2);
  }

  update(battle: TraceBattle, scene: SceneAt, layers: Layers, selected: string | undefined): void {
    const cone: number[] = [];
    for (const u of scene.units.values()) this.botLines(u, scene, layers, cone, u.unit.eid === selected);
    if (layers.events) this.events(battle, scene);
    this.deaths(battle, scene.t);
    this.caps(scene);
    const g = this.cones.geometry;
    g.setAttribute('position', new BufferAttribute(Float32Array.from(cone), 3));
    this.faint.flush();
    this.bold.flush();
    this.shots.flush();
  }

  private botLines(u: UnitAt, scene: SceneAt, layers: Layers, cone: number[], selected: boolean): void {
    const bot = u.bot;
    if (bot === undefined || !u.unit.alive) return;
    const y = this.eye(u);
    if (layers.goals && bot.hasOrder) this.faint.add(u.x, y, u.z, bot.goalX, this.tanks.terrainY(bot.goalX, bot.goalZ) + 1, bot.goalZ, C.goal);
    const target = scene.units.get(bot.target);
    if (layers.aim || selected) {
      const reach = target === undefined ? AIM_MIN_M : Math.min(AIM_MAX_M, Math.max(AIM_MIN_M, Math.hypot(target.x - u.x, target.z - u.z)));
      const wy = bot.wishYaw * DEG;
      const gy = u.gunYaw * DEG;
      this.bold.add(u.x, y, u.z, u.x + Math.cos(wy) * reach, y, u.z + Math.sin(wy) * reach, C.wish);
      this.bold.add(u.x, y, u.z, u.x + Math.cos(gy) * reach, y, u.z + Math.sin(gy) * reach, C.barrel);
      if (bot.observeYaw !== undefined) {
        const oy = bot.observeYaw * DEG;
        this.bold.add(u.x, y + 0.5, u.z, u.x + Math.cos(oy) * OBSERVE_M, y + 0.5, u.z + Math.sin(oy) * OBSERVE_M, C.observe);
      }
      if (bot.holdYaw !== undefined) {
        const hy = bot.holdYaw * DEG;
        this.faint.add(u.x, y, u.z, u.x + Math.cos(hy) * HOLD_M, y, u.z + Math.sin(hy) * HOLD_M, C.hold);
      }
    }
    if (layers.cones) {
      for (let i = 0; i < CONE_STEPS; i++) {
        const a = (u.gunYaw - GUN_FOV_HALF_DEG + (2 * GUN_FOV_HALF_DEG * i) / CONE_STEPS) * DEG;
        const b = (u.gunYaw - GUN_FOV_HALF_DEG + (2 * GUN_FOV_HALF_DEG * (i + 1)) / CONE_STEPS) * DEG;
        cone.push(u.x, y, -u.z, u.x + Math.cos(a) * CONE_M, y, -(u.z + Math.sin(a) * CONE_M),
          u.x + Math.cos(b) * CONE_M, y, -(u.z + Math.sin(b) * CONE_M));
      }
    }
    if (!layers.links && !selected) return;
    if (target !== undefined) {
      const verdict = new Color(DENY_COLORS[bot.deny] ?? '#e53935');
      (bot.targetInSight ? this.bold : this.faint).add(u.x, y, u.z, target.x, this.eye(target), target.z,
        bot.targetInSight ? verdict : C.targetLost);
    }
    const look = scene.units.get(bot.lookAt);
    if (look !== undefined && bot.lookAt !== bot.target) this.bold.add(u.x, y, u.z, look.x, this.eye(look), look.z, C.look);
  }

  private events(battle: TraceBattle, scene: SceneAt): void {
    const pos: number[] = [];
    const col: number[] = [];
    const c = new Color();
    for (const e of eventsBetween(battle, scene.t - EVENT_WINDOW_SEC, scene.t)) {
      const fade = 1 - (scene.t - e.t) / EVENT_WINDOW_SEC;
      if (e.kind === 'SHOT' && e.eid !== undefined) {
        const from = scene.units.get(e.eid);
        const to = scene.units.get(e.fields['tgt'] ?? '');
        if (from === undefined || to === undefined) continue;
        this.shots.add(from.x, this.eye(from), from.z, to.x, this.eye(to) - 1, to.z, c.copy(C.shot).multiplyScalar(fade));
      } else if (e.kind === 'HIT') {
        const x = Number(e.fields['x']);
        const z = Number(e.fields['z']);
        pos.push(x, this.tanks.terrainY(x, z) + 1.5, -z);
        c.set(e.fields['drop'] === '1' ? 0xff3c3c : 0xc8c8c8).multiplyScalar(fade);
        col.push(c.r, c.g, c.b);
      }
    }
    this.hits.geometry.setAttribute('position', new BufferAttribute(Float32Array.from(pos), 3));
    this.hits.geometry.setAttribute('color', new BufferAttribute(Float32Array.from(col), 3));
  }

  private deaths(battle: TraceBattle, t: number): void {
    for (const e of eventsBetween(battle, battle.startT, t)) {
      if (e.kind !== 'DEATH') continue;
      const x = Number(e.fields['x']);
      const z = Number(e.fields['z']);
      const y = this.tanks.terrainY(x, z) + 0.5;
      const c = e.fields['army'] === '1' ? C.dead1 : C.dead2;
      this.faint.add(x - 4, y, z - 4, x + 4, y, z + 4, c);
      this.faint.add(x - 4, y, z + 4, x + 4, y, z - 4, c);
    }
  }

  private caps(scene: SceneAt): void {
    for (const cap of scene.caps) {
      const c = new Color(ARMY_HEX[cap.owner] ?? C.cap.getHex());
      for (let i = 0; i < CAP_STEPS; i++) {
        const a = (i / CAP_STEPS) * Math.PI * 2;
        const b = ((i + 1) / CAP_STEPS) * Math.PI * 2;
        const ax = cap.x + Math.cos(a) * cap.r;
        const az = cap.z + Math.sin(a) * cap.r;
        const bx = cap.x + Math.cos(b) * cap.r;
        const bz = cap.z + Math.sin(b) * cap.r;
        this.bold.add(ax, this.tanks.terrainY(ax, az) + 0.8, az, bx, this.tanks.terrainY(bx, bz) + 0.8, bz, c);
      }
    }
  }

  dispose(): void {
    this.group.traverse((o) => {
      if (o instanceof Mesh || o instanceof LineSegments || o instanceof Points) {
        o.geometry.dispose();
        (o.material as { dispose(): void }).dispose();
      }
    });
  }
}
