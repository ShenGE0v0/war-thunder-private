/**
 * The 3D view's cameras: a top-down orthographic map view (world +z up the screen, like the old
 * flat map), a free perspective view, a view that follows the selected vehicle, and a view out of
 * its muzzle along the barrel.
 */
import { OrthographicCamera, PerspectiveCamera, Quaternion, Vector3, type Camera } from 'three';
import { MapControls } from 'three/addons/controls/MapControls.js';
import type { Tank } from './tanks.ts';

export type ViewMode = 'top' | 'free' | 'follow' | 'gun';

const TOP_HEIGHT = 3000;
/** Top-down camera sits this far south of its target, so the controls keep north up. */
const TOP_SOUTH = 0.01;
const FREE_MAX_POLAR = Math.PI * 0.49;

export class CameraRig {
  readonly persp = new PerspectiveCamera(50, 1, 0.5, 20000);
  readonly ortho = new OrthographicCamera(-1, 1, 1, -1, 1, 10000);
  readonly controls: MapControls;
  private mode: ViewMode = 'top';
  private aspect = 1;
  private readonly lastFollow = new Vector3();
  private following = false;

  constructor(dom: HTMLElement) {
    this.controls = new MapControls(this.ortho, dom);
    this.controls.enableDamping = true;
    this.controls.dampingFactor = 0.15;
    this.controls.screenSpacePanning = true;
    this.limitTilt();
  }

  /** Top-down stays straight down; the other views may tilt down to just above the horizon. */
  private limitTilt(): void {
    this.controls.maxPolarAngle = this.mode === 'top' ? 0 : FREE_MAX_POLAR;
  }

  get camera(): Camera {
    return this.mode === 'top' ? this.ortho : this.persp;
  }

  resize(w: number, h: number): void {
    this.aspect = w / Math.max(1, h);
    this.persp.aspect = this.aspect;
    this.persp.updateProjectionMatrix();
    const half = (this.ortho.top - this.ortho.bottom) / 2;
    this.ortho.left = -half * this.aspect;
    this.ortho.right = half * this.aspect;
    this.ortho.updateProjectionMatrix();
  }

  /** Frames the world rectangle (x, z) in both cameras. */
  fit(minX: number, minZ: number, maxX: number, maxZ: number, groundY: number): void {
    const cx = (minX + maxX) / 2;
    const cz = -(minZ + maxZ) / 2;
    const half = (Math.max((maxX - minX) / this.aspect, maxZ - minZ) / 2) * 1.05;
    Object.assign(this.ortho, { left: -half * this.aspect, right: half * this.aspect, top: half, bottom: -half, zoom: 1 });
    this.ortho.updateProjectionMatrix();
    this.ortho.position.set(cx, groundY + TOP_HEIGHT, cz + TOP_SOUTH);
    this.persp.position.set(cx, groundY + half * 0.9, cz + half * 1.1);
    this.controls.target.set(cx, groundY, cz);
    this.ortho.lookAt(this.controls.target);
    this.persp.lookAt(this.controls.target);
    this.controls.update();
  }

  setMode(mode: ViewMode): void {
    if (mode === this.mode) return;
    const target = this.controls.target.clone();
    if (this.mode === 'top' && mode !== 'gun') {
      const span = (this.ortho.top - this.ortho.bottom) / this.ortho.zoom;
      this.persp.position.set(target.x, target.y + span * 0.6, target.z + span * 0.6);
    }
    if (mode === 'top') this.ortho.position.set(target.x, target.y + TOP_HEIGHT, target.z + TOP_SOUTH);
    this.mode = mode;
    this.limitTilt();
    this.following = false;
    this.controls.object = this.camera;
    this.controls.enableRotate = mode !== 'top';
    this.controls.enabled = mode !== 'gun';
    this.camera.lookAt(target);
    this.controls.update();
  }

  /** The next follow frame starts over around the (newly) selected vehicle. */
  refollow(): void {
    this.following = false;
  }

  /** Per frame: keeps the followed vehicle centred, or puts the camera at the muzzle. */
  tick(tank: Tank | undefined): void {
    if (this.mode === 'follow' && tank !== undefined && tank.root.visible) {
      const at = tank.root.position;
      if (!this.following) {
        this.controls.target.copy(at);
        this.persp.position.set(at.x - 25, at.y + 15, at.z + 25);
        this.following = true;
      } else {
        const d = at.clone().sub(this.lastFollow);
        this.controls.target.add(d);
        this.persp.position.add(d);
      }
      this.lastFollow.copy(at);
    } else if (this.mode === 'gun' && tank !== undefined && tank.root.visible) {
      const q = tank.barrel.getWorldQuaternion(new Quaternion());
      const dir = new Vector3(1, 0, 0).applyQuaternion(q);
      const tip = tank.barrel.getWorldPosition(new Vector3()).addScaledVector(dir, tank.length * 0.8);
      this.persp.position.copy(tip);
      this.persp.lookAt(tip.clone().add(dir));
      return;
    }
    if (this.controls.enabled) this.controls.update();
  }

  dispose(): void {
    this.controls.dispose();
  }
}
