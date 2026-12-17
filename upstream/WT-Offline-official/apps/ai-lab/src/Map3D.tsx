/**
 * The battle in 3D: terrain and object collision shapes of the level, vehicles as simple shapes,
 * and the replay's lines and markers. Left drag pans, right drag turns (except top-down), wheel
 * zooms; a click on a vehicle selects it.
 */
import { type MapScene, type TraceBattle } from '@wto/ground-sim';
import { useEffect, useRef } from 'react';
import { AmbientLight, Color, DirectionalLight, HemisphereLight, Raycaster, Scene, Vector2, WebGLRenderer } from 'three';
import { CSS2DRenderer } from 'three/addons/renderers/CSS2DRenderer.js';
import { eventsBetween, type SceneAt, type UnitAt } from './frames.ts';
import { BEHAVIOR_ZH, DENY_ZH, noEid, zh } from './labels.ts';
import type { MapLayer } from './mapLayer.ts';
import { CameraRig, type ViewMode } from './three/cameraRig.ts';
import { buildMapMeshes, setTerrainImage, type MapMeshes } from './three/mapMeshes.ts';
import { Overlays, type Layers } from './three/overlays.ts';
import { TankPool, type ModelInfo } from './three/tanks.ts';

export interface MapLook {
  readonly view: ViewMode;
  /** Drape the navigation mesh image over the terrain instead of height colours. */
  readonly navImage: boolean;
  readonly objects: boolean;
  readonly crushable: boolean;
}

interface Props {
  readonly mapScene: MapScene | undefined;
  readonly nav: MapLayer | undefined;
  readonly battle: TraceBattle | undefined;
  readonly scene: SceneAt | undefined;
  readonly selected: string | undefined;
  readonly layers: Layers;
  readonly look: MapLook;
  /** Each unit's model, by eid (from WTO_AI|UNIT lines). */
  readonly models: ReadonlyMap<string, ModelInfo>;
  readonly onSelect: (eid: string | undefined) => void;
  /** A click on the ground that hit no vehicle, in world x and z. */
  readonly onGround?: (x: number, z: number) => void;
}

interface World {
  readonly renderer: WebGLRenderer;
  readonly labels: CSS2DRenderer;
  readonly scene: Scene;
  readonly rig: CameraRig;
  map: MapMeshes | undefined;
  tanks: TankPool;
  overlays: Overlays;
  selected: string | undefined;
}

const CRUSHABLE_KIND = 3;
const CLICK_PX = 4;
/** How long a muzzle flash lasts after a shot. */
const FLASH_SEC = 0.35;

function shortName(models: ReadonlyMap<string, ModelInfo>, eid: string): string {
  return models.get(eid)?.name.replace(/^[a-z]+_/, '') ?? eid.replace(/^0x/, '');
}

function labelOf(u: UnitAt, models: ReadonlyMap<string, ModelInfo>): string {
  const what = u.bot !== undefined ? zh(BEHAVIOR_ZH, u.bot.behavior) : u.unit.human ? '玩家' : '';
  return `${shortName(models, u.unit.eid)} ${what}`;
}

/** The selected bot's aim in words: target, aim error, hit chance against the threshold, verdict. */
function aimLabelOf(u: UnitAt, scene: SceneAt, models: ReadonlyMap<string, ModelInfo>): string {
  const b = u.bot;
  if (b === undefined) return labelOf(u, models);
  const head = `${shortName(models, u.unit.eid)} ${zh(BEHAVIOR_ZH, b.behavior)}`;
  if (noEid(b.target) || !scene.units.has(b.target)) return `${head}｜无目标`;
  const err = Math.abs(((((b.wishYaw - u.gunYaw) % 360) + 540) % 360) - 180);
  const sight = b.targetInSight ? '' : '（看不见）';
  return `${head}｜瞄准 ${shortName(models, b.target)}${sight}｜偏差 ${err.toFixed(1)}°｜命中 ${(b.hitProb * 100).toFixed(0)}%/门槛 ${(b.threshold * 100).toFixed(0)}%｜${zh(DENY_ZH, b.deny)}`;
}

/** Muzzle flash strength per unit: bots by their SHOT lines, players by the shooting flag. */
function flashesAt(battle: TraceBattle, scene: SceneAt): Map<string, number> {
  const out = new Map<string, number>();
  for (const e of eventsBetween(battle, scene.t - FLASH_SEC, scene.t)) {
    if (e.kind === 'SHOT' && e.eid !== undefined) out.set(e.eid, Math.max(out.get(e.eid) ?? 0, 1 - (scene.t - e.t) / FLASH_SEC));
  }
  for (const u of scene.units.values()) if (u.unit.human && u.unit.shooting) out.set(u.unit.eid, 0.6);
  return out;
}

function createWorld(host: HTMLDivElement): World {
  const renderer = new WebGLRenderer({ antialias: true, logarithmicDepthBuffer: true });
  renderer.setPixelRatio(window.devicePixelRatio);
  host.appendChild(renderer.domElement);
  const labels = new CSS2DRenderer();
  labels.domElement.className = 'labels3d';
  host.appendChild(labels.domElement);
  const scene = new Scene();
  scene.background = new Color(0x0b0c0d);
  scene.add(new HemisphereLight(0xdfe8ff, 0x3a3326, 1.4), new AmbientLight(0xffffff, 0.25));
  const sun = new DirectionalLight(0xffffff, 1.6);
  sun.position.set(0.5, 1, 0.3);
  scene.add(sun);
  const tanks = new TankPool(undefined);
  const overlays = new Overlays(tanks);
  scene.add(tanks.group, overlays.group);
  return { renderer, labels, scene, rig: new CameraRig(renderer.domElement), map: undefined, tanks, overlays, selected: undefined };
}

function replaceMap(w: World, mapScene: MapScene | undefined, nav: MapLayer | undefined): void {
  if (w.map !== undefined) { w.scene.remove(w.map.group); w.map.dispose(); }
  w.scene.remove(w.tanks.group, w.overlays.group);
  w.tanks.dispose();
  w.overlays.dispose();
  w.map = mapScene === undefined ? undefined : buildMapMeshes(mapScene, nav);
  w.tanks = new TankPool(mapScene?.terrain);
  w.overlays = new Overlays(w.tanks);
  if (w.map !== undefined) w.scene.add(w.map.group);
  w.scene.add(w.tanks.group, w.overlays.group);
  if (mapScene !== undefined) {
    const t = mapScene.terrain;
    let sum = 0;
    for (const h of t.heights) sum += h;
    w.rig.fit(mapScene.boundsMin[0], mapScene.boundsMin[1], mapScene.boundsMax[0], mapScene.boundsMax[1], sum / Math.max(1, t.heights.length));
  }
}

export function Map3D({ mapScene, nav, battle, scene, selected, layers, look, models, onSelect, onGround }: Props): React.JSX.Element {
  const hostRef = useRef<HTMLDivElement>(null);
  const worldRef = useRef<World | undefined>(undefined);
  const onSelectRef = useRef(onSelect);
  onSelectRef.current = onSelect;
  const onGroundRef = useRef(onGround);
  onGroundRef.current = onGround;

  useEffect(() => {
    const host = hostRef.current;
    if (host === null) return;
    const w = createWorld(host);
    worldRef.current = w;
    const resize = (): void => {
      const r = host.getBoundingClientRect();
      w.renderer.setSize(r.width, r.height);
      w.labels.setSize(r.width, r.height);
      w.rig.resize(r.width, r.height);
    };
    const obs = new ResizeObserver(resize);
    obs.observe(host);
    resize();
    w.renderer.setAnimationLoop(() => {
      w.rig.tick(w.selected === undefined ? undefined : w.tanks.get(w.selected));
      w.renderer.render(w.scene, w.rig.camera);
      w.labels.render(w.scene, w.rig.camera);
    });
    const down = new Vector2();
    const el = w.renderer.domElement;
    const onDown = (e: PointerEvent): void => { down.set(e.clientX, e.clientY); };
    const onUp = (e: PointerEvent): void => {
      if (e.button !== 0 || Math.hypot(e.clientX - down.x, e.clientY - down.y) > CLICK_PX) return;
      const r = el.getBoundingClientRect();
      const ray = new Raycaster();
      ray.setFromCamera(new Vector2(((e.clientX - r.left) / r.width) * 2 - 1, -((e.clientY - r.top) / r.height) * 2 + 1), w.rig.camera);
      const hit = ray.intersectObjects(w.tanks.pickables(), false)[0];
      onSelectRef.current(hit?.object.userData['eid'] as string | undefined);
      const ground = hit === undefined && w.map !== undefined ? ray.intersectObject(w.map.terrain, false)[0] : undefined;
      if (ground !== undefined) onGroundRef.current?.(ground.point.x, -ground.point.z);
    };
    el.addEventListener('pointerdown', onDown);
    el.addEventListener('pointerup', onUp);
    return () => {
      obs.disconnect();
      el.removeEventListener('pointerdown', onDown);
      el.removeEventListener('pointerup', onUp);
      w.renderer.setAnimationLoop(null);
      replaceMap(w, undefined, undefined);
      w.rig.dispose();
      w.renderer.dispose();
      host.replaceChildren();
      worldRef.current = undefined;
    };
  }, []);

  useEffect(() => {
    const w = worldRef.current;
    if (w !== undefined) replaceMap(w, mapScene, nav);
    // The navigation image is applied by the effect below; only a new level rebuilds the map.
  }, [mapScene]);

  useEffect(() => {
    const w = worldRef.current;
    if (w?.map !== undefined) setTerrainImage(w.map, look.navImage ? nav : undefined);
  }, [nav, look.navImage, mapScene]);

  useEffect(() => {
    const w = worldRef.current;
    if (w?.map === undefined) return;
    w.map.kinds.forEach((g, k) => { g.visible = look.objects && (k !== CRUSHABLE_KIND || look.crushable); });
  }, [look.objects, look.crushable, mapScene]);

  useEffect(() => {
    worldRef.current?.rig.setMode(look.view);
  }, [look.view]);

  useEffect(() => {
    const w = worldRef.current;
    if (w === undefined) return;
    w.selected = selected;
    w.rig.refollow();
  }, [selected]);

  useEffect(() => {
    const w = worldRef.current;
    if (w === undefined || battle === undefined || scene === undefined) return;
    const label = (u: UnitAt): string | undefined => {
      if (u.unit.eid === selected) return aimLabelOf(u, scene, models);
      return layers.labels && u.unit.alive ? labelOf(u, models) : undefined;
    };
    w.tanks.update(scene.units, selected, label, models, flashesAt(battle, scene));
    w.overlays.update(battle, scene, layers, selected);
  }, [battle, scene, selected, layers, mapScene, models]);

  return <div ref={hostRef} className="map3d" />;
}
