/**
 * The static 3D map: lit terrain (coloured by height, or draped with the navigation mesh image),
 * the collision shapes of placed objects coloured by kind, and the water plane.
 */
import type { MapScene, SceneTerrain } from '@wto/ground-sim';
import {
  BufferAttribute, BufferGeometry, CanvasTexture, Color, DoubleSide, Group, Mesh, MeshLambertMaterial,
  PlaneGeometry, SRGBColorSpace, type Material,
} from 'three';
import type { MapLayer } from '../mapLayer.ts';

/** Colour and opacity per SCENE_KIND_NAMES entry. */
const KIND_LOOK: readonly (readonly [number, number])[] = [
  [0xb9b2a3, 1], [0x7d7a74, 1], [0x9a7b55, 1], [0xe09a4a, 0.4], [0x4f8a3c, 1], [0x6f8aa0, 1],
];

const LOW = new Color(0x3c4a32);
const HIGH = new Color(0x9b9171);

export interface MapMeshes {
  readonly group: Group;
  readonly terrain: Mesh<BufferGeometry, MeshLambertMaterial>;
  /** Objects per scene kind, to switch kinds on and off. */
  readonly kinds: Group[];
  dispose(): void;
}

function terrainGeometry(t: SceneTerrain, nav: MapLayer | undefined): BufferGeometry {
  const n = t.cols * t.rows;
  const pos = new Float32Array(n * 3);
  const col = new Float32Array(n * 3);
  const uv = new Float32Array(n * 2);
  let lo = Infinity;
  let hi = -Infinity;
  for (const h of t.heights) { lo = Math.min(lo, h); hi = Math.max(hi, h); }
  const c = new Color();
  const navW = nav === undefined ? 1 : nav.canvas.width / nav.pxPerM;
  const navH = nav === undefined ? 1 : nav.canvas.height / nav.pxPerM;
  for (let r = 0; r < t.rows; r++) {
    for (let k = 0; k < t.cols; k++) {
      const i = r * t.cols + k;
      const x = t.origin[0] + k * t.cellM;
      const z = t.origin[1] + r * t.cellM;
      const h = t.heights[i] ?? 0;
      pos.set([x, h, -z], i * 3);
      c.lerpColors(LOW, HIGH, hi > lo ? (h - lo) / (hi - lo) : 0);
      col.set([c.r, c.g, c.b], i * 3);
      if (nav !== undefined) uv.set([(x - nav.x0) / navW, (z - (nav.z1 - navH)) / navH], i * 2);
    }
  }
  const idx = new Uint32Array((t.cols - 1) * (t.rows - 1) * 6);
  let at = 0;
  for (let r = 0; r + 1 < t.rows; r++) {
    for (let k = 0; k + 1 < t.cols; k++) {
      const i = r * t.cols + k;
      idx.set([i, i + 1, i + t.cols, i + 1, i + t.cols + 1, i + t.cols], at);
      at += 6;
    }
  }
  const g = new BufferGeometry();
  g.setAttribute('position', new BufferAttribute(pos, 3));
  g.setAttribute('color', new BufferAttribute(col, 3));
  g.setAttribute('uv', new BufferAttribute(uv, 2));
  g.setIndex(new BufferAttribute(idx, 1));
  g.computeVertexNormals();
  return g;
}

/** Drapes the navigation image over the terrain, or goes back to height colours. */
export function setTerrainImage(m: MapMeshes, nav: MapLayer | undefined): void {
  const mat = m.terrain.material;
  mat.map?.dispose();
  if (nav === undefined) {
    mat.map = null;
    mat.vertexColors = true;
  } else {
    const tex = new CanvasTexture(nav.canvas);
    tex.colorSpace = SRGBColorSpace;
    tex.anisotropy = 8;
    mat.map = tex;
    mat.vertexColors = false;
  }
  mat.needsUpdate = true;
}

function objectKinds(scene: MapScene, materials: Material[]): Group[] {
  const kinds = KIND_LOOK.map(() => new Group());
  const mats = KIND_LOOK.map(([color, opacity]) => new MeshLambertMaterial({
    color, flatShading: true, side: DoubleSide, transparent: opacity < 1, opacity, depthWrite: opacity >= 1,
  }));
  materials.push(...mats);
  for (const m of scene.meshes) {
    const g = new BufferGeometry();
    const pos = new Float32Array(m.positions);
    for (let i = 2; i < pos.length; i += 3) pos[i] = -(pos[i] ?? 0);
    g.setAttribute('position', new BufferAttribute(pos, 3));
    g.setIndex(new BufferAttribute(m.indices, 1));
    g.computeBoundingSphere();
    const mat = mats[m.kind] ?? mats[0];
    if (mat !== undefined) kinds[m.kind]?.add(new Mesh(g, mat));
  }
  return kinds;
}

export function buildMapMeshes(scene: MapScene, nav: MapLayer | undefined): MapMeshes {
  const group = new Group();
  const materials: Material[] = [];
  const terrainMat = new MeshLambertMaterial({ vertexColors: true });
  materials.push(terrainMat);
  const terrain = new Mesh(terrainGeometry(scene.terrain, nav), terrainMat);
  group.add(terrain);
  const kinds = objectKinds(scene, materials);
  for (const k of kinds) group.add(k);
  if (scene.waterLevel !== undefined) {
    const w = scene.boundsMax[0] - scene.boundsMin[0];
    const d = scene.boundsMax[1] - scene.boundsMin[1];
    const waterMat = new MeshLambertMaterial({ color: 0x2d5f8a, transparent: true, opacity: 0.55, depthWrite: false });
    materials.push(waterMat);
    const water = new Mesh(new PlaneGeometry(w, d), waterMat);
    water.rotation.x = -Math.PI / 2;
    water.position.set(scene.boundsMin[0] + w / 2, scene.waterLevel, -(scene.boundsMin[1] + d / 2));
    group.add(water);
  }
  const meshes: MapMeshes = {
    group, terrain, kinds,
    dispose() {
      group.traverse((o) => { if (o instanceof Mesh) (o.geometry as BufferGeometry).dispose(); });
      terrainMat.map?.dispose();
      for (const m of materials) m.dispose();
    },
  };
  if (nav !== undefined) setTerrainImage(meshes, nav);
  return meshes;
}
