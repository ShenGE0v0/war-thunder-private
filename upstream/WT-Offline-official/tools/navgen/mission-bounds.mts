/**
 * Extract union battle-area bounds, tank spawn points, and capture zones for ground
 * levels from `char.vromfs.bin` (`config/mislist.blk`) and `mis.vromfs.bin` (recursively
 * resolving `imports/import_record` mission templates).
 *
 * Usage:
 *   node --experimental-strip-types tools/navgen/mission-bounds.mts \
 *     --game "J:\GAME\WTLab\client-2.61.0.58" \
 *     --out "build\nav-work" \
 *     --levels avg_berlin,avg_poland,avg_hurtgen
 */
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { TuningReader } from '../../apps/server/src/tuning/tuning-reader.ts';
import { parseJsonc } from '../../packages/jsonc/src/index.ts';
import { readArchive, getFile, NAME_MAP_PATH } from '../../packages/vromfs/src/index.ts';
import { decodeBlk, parseSharedNameMap, findBlock, findParam, type BlkBlock, type SharedNameContext } from '../../packages/blk/src/index.ts';

interface PoiPoint {
  readonly name: string;
  readonly x: number;
  readonly y: number;
  readonly z: number;
  readonly radius: number;
  readonly mission: string;
}

/**
 * One vehicle spawn place of a mission as the mission file holds it (each `tN_tankSpawnNN_zoneMM`
 * area), with the heading of its x axis. `team1Spawns` / `team2Spawns` merge these within 90 m for
 * the bake; the simulator places one vehicle on each.
 */
interface SpawnSlot {
  readonly mission: string;
  readonly army: 1 | 2;
  readonly name: string;
  readonly x: number;
  readonly y: number;
  readonly z: number;
  readonly yawDeg: number;
}

interface BattleArea {
  readonly mission: string;
  readonly name: string;
  readonly minX: number;
  readonly minZ: number;
  readonly maxX: number;
  readonly maxZ: number;
}

interface LevelPois {
  readonly level: string;
  readonly levelPath: string;
  readonly missions: readonly string[];
  readonly boundsMin: readonly [number, number];
  readonly boundsMax: readonly [number, number];
  readonly team1Spawns: readonly PoiPoint[];
  readonly team2Spawns: readonly PoiPoint[];
  readonly captureZones: readonly PoiPoint[];
  readonly spawnSlots: readonly SpawnSlot[];
  readonly battleAreas: readonly BattleArea[];
  readonly coverBake: ReturnType<typeof readCoverBake>;
  readonly navBake: ReturnType<typeof readNavBake>;
  readonly mapBake?: NonNullable<ReturnType<typeof readMapBake>>;
}

function parseArgs(argv: string[]) {
  let gameDir = '';
  let outDir = '';
  let levelsFilter: Set<string> | null = null;
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i]!;
    if (a === '--game') gameDir = argv[++i] ?? '';
    else if (a === '--out') outDir = argv[++i] ?? '';
    else if (a === '--levels') {
      const raw = argv[++i] ?? '';
      levelsFilter = new Set(raw.split(',').map((s) => s.trim().toLowerCase()).filter(Boolean));
    }
  }
  if (!gameDir || !outDir) {
    throw new Error('Usage: --game <clientDir> --out <workDir> [--levels avg_berlin,avg_poland,avg_hurtgen]');
  }
  return { gameDir: resolve(gameDir), outDir: resolve(outDir), levelsFilter };
}

function openPack(packPath: string) {
  const arc = readArchive(readFileSync(packPath));
  const dicts = [...arc.files.keys()].filter((k) => k.endsWith('.dict'));
  const dictionary = dicts.length ? arc.files.get(dicts[0]!) : undefined;
  const names = arc.files.has(NAME_MAP_PATH) ? parseSharedNameMap(getFile(arc, NAME_MAP_PATH), dictionary).names : [];
  const shared: SharedNameContext = dictionary === undefined ? { names } : { names, dictionary };
  const lowerMap = new Map<string, string>();
  for (const k of arc.files.keys()) lowerMap.set(k.toLowerCase(), k);
  return {
    arc,
    lowerMap,
    has(rel: string): boolean { return lowerMap.has(rel.toLowerCase()); },
    readBlk(rel: string): BlkBlock {
      const actual = lowerMap.get(rel.toLowerCase());
      if (!actual) throw new Error(`missing ${rel} in ${packPath}`);
      return decodeBlk(getFile(arc, actual), shared);
    },
  };
}

function val(b: BlkBlock | undefined, name: string): any {
  const p = b ? findParam(b, name) : undefined;
  return p ? (p.value as any).value : undefined;
}

function listParams(b: BlkBlock | undefined, name: string): any[] {
  if (!b) return [];
  return b.params.filter((p) => p.name === name).map((p) => (p.value as any).value);
}

function collectAreasRecursive(
  misPack: ReturnType<typeof openPack>,
  blkPath: string,
  visited: Set<string>,
  outAreas: BlkBlock[],
) {
  const key = blkPath.toLowerCase();
  if (visited.has(key) || !misPack.has(key)) return;
  visited.add(key);
  let blk: BlkBlock;
  try { blk = misPack.readBlk(key); } catch { return; }

  const areas = findBlock(blk, 'areas');
  if (areas) {
    for (const sub of areas.blocks) outAreas.push(sub);
  }
  const imports = findBlock(blk, 'imports');
  if (imports) {
    for (const rec of imports.blocks) {
      if (rec.name !== 'import_record') continue;
      const impAreas = val(rec, 'importAreas');
      if (impAreas === false) continue;
      const file = String(val(rec, 'file') ?? '').replace(/\\/g, '/').replace(/^\/+/, '');
      if (file) collectAreasRecursive(misPack, file, visited, outAreas);
    }
  }
}

function areaCornersXZ(area: BlkBlock): { minX: number; maxX: number; minZ: number; maxZ: number; cx: number; cy: number; cz: number; rad: number } | null {
  const tm = val(area, 'tm');
  if (Array.isArray(tm) && tm.length === 12) {
    const cx = Number(tm[9]);
    const cy = Number(tm[10]);
    const cz = Number(tm[11]);
    // Box extents in Dagor area tm: half-axes are 0.5 * axis vector length for Box, full radius for Sphere/Cylinder
    const typeStr = String(val(area, 'type') ?? '');
    const axX = Math.abs(tm[0]) + Math.abs(tm[3]) + Math.abs(tm[6]);
    const axZ = Math.abs(tm[2]) + Math.abs(tm[5]) + Math.abs(tm[8]);
    const halfX = typeStr === 'Sphere' || typeStr === 'Cylinder' ? Math.hypot(tm[0], tm[1], tm[2]) : 0.5 * axX;
    const halfZ = typeStr === 'Sphere' || typeStr === 'Cylinder' ? Math.hypot(tm[6], tm[7], tm[8]) : 0.5 * axZ;
    const rad = Math.max(8, 0.5 * (halfX + halfZ));
    return { minX: cx - halfX, maxX: cx + halfX, minZ: cz - halfZ, maxZ: cz + halfZ, cx, cy, cz, rad };
  }
  const obj = findBlock(area, 'props');
  const pos = val(area, 'pos') ?? val(obj, 'pos');
  if (Array.isArray(pos) && pos.length >= 3) {
    const rad = Number(val(area, 'radius') ?? 15);
    return { minX: pos[0] - rad, maxX: pos[0] + rad, minZ: pos[2] - rad, maxZ: pos[2] + rad, cx: pos[0], cy: pos[1], cz: pos[2], rad };
  }
  return null;
}

function variantTagOf(name: string): string {
  const lower = name.toLowerCase();
  if (lower.includes('arcade')) return 'arcade';
  if (lower.includes('realistic')) return 'realistic';
  if (lower.includes('hardcore') || lower.includes('_sim_')) return 'hardcore';
  return '';
}

function dedupePois(pts: PoiPoint[], minDistM: number): PoiPoint[] {
  const out: PoiPoint[] = [];
  const d2 = minDistM * minDistM;
  for (const p of pts) {
    const tag = variantTagOf(p.name);
    if (out.some((o) => o.mission === p.mission && variantTagOf(o.name) === tag && (o.x - p.x) ** 2 + (o.z - p.z) ** 2 < d2)) continue;
    out.push(p);
  }
  return out;
}

const groundAiTuningPath = join(import.meta.dirname, '../../apps/server/tuning/ground-ai.jsonc');

function readGroundAiTuning() {
  return new TuningReader(groundAiTuningPath, parseJsonc(readFileSync(groundAiTuningPath, 'utf8')));
}

function readNavBake() {
  const nav = readGroundAiTuning().object('navBake');
  return {
    crushableMaxImpulse: nav.number('crushableMaxImpulse', { min: 0 }),
    crushableMaxRiExtraHp: nav.number('crushableMaxRiExtraHp', { min: 0 }),
    chokepointMaxWidthVehicles: nav.number('chokepointMaxWidthVehicles', { min: 1, max: 4 }),
    maxFordDepthM: nav.number('maxFordDepthM', { min: 0.1, max: 3 }),
    deepWaterMarginM: nav.number('deepWaterMarginM', { min: 0, max: 10 }),
    deepWaterBankHeightM: nav.number('deepWaterBankHeightM', { min: 0, max: 10 }),
  };
}

function readCoverBake() {
  const cover = readGroundAiTuning().object('coverMap');
  const peekMinM = cover.number('peekMinM', { min: 0.5 });
  return {
    minCoverHeightM: cover.number('minCoverHeightM', { min: 0.5 }),
    peekMinM,
    peekMaxM: cover.number('peekMaxM', { min: peekMinM }),
    retreatMinM: cover.number('retreatMinM', { min: 0.5 }),
    excludedCoverRendinst: cover.stringList('excludedCoverRendinst'),
  };
}

function readMapBake(level: string) {
  const path = join(import.meta.dirname, '..', '..', 'apps', 'server', 'tuning', 'maps', level + '.jsonc');
  if (!existsSync(path)) return undefined;
  const map = new TuningReader(path, parseJsonc(readFileSync(path, 'utf8')));
  if (map.string('level') !== level) throw new Error('Mismatched level in ' + path);
  map.int('version', { min: 1, max: 1 });
  if (!map.has('bake')) return undefined;
  const bake = map.object('bake');
  const point = (r: TuningReader) => [r.number('x'), r.number('y'), r.number('z')] as const;
  const downhillLinks = bake.has('downhillLinks') ? bake.list('downhillLinks', (link) => {
    const from = point(link.object('from'));
    const to = point(link.object('to'));
    const widthTiers = link.intList('widthTiers', { min: 0, max: 2 });
    if (!widthTiers.length || from[1] <= to[1] || (from[0] === to[0] && from[2] === to[2])) {
      throw new Error('Invalid downhill link in ' + path);
    }
    return { from, to, radiusM: link.number('radiusM', { min: 0.01 }), widthTiers };
  }) : [];
  return {
    roadMaterials: bake.has('roadMaterials') ? bake.stringList('roadMaterials') : [],
    walkableRendinst: bake.has('walkableRendinst') ? bake.stringList('walkableRendinst') : [],
    downhillLinks,
  };
}

function main() {
  const { gameDir, outDir, levelsFilter } = parseArgs(process.argv.slice(2));
  const coverBake = readCoverBake();
  const navBake = readNavBake();
  mkdirSync(outDir, { recursive: true });

  const charPack = openPack(join(gameDir, 'char.vromfs.bin'));
  const misPack = openPack(join(gameDir, 'mis.vromfs.bin'));

  const mislist = charPack.readBlk('config/mislist.blk');
  const skirmish = findBlock(mislist, 'skirmish');
  if (!skirmish) throw new Error('config/mislist.blk missing skirmish');

  const pathByLowerName = new Map<string, string>();
  for (const k of misPack.arc.files.keys()) {
    if (!k.toLowerCase().startsWith('gamedata/missions/') || !k.toLowerCase().endsWith('.blk')) continue;
    const base = k.slice(k.lastIndexOf('/') + 1, -4).toLowerCase();
    pathByLowerName.set(base, k);
  }

  const targetCats = new Set(['air_ground_Dom', 'air_ground_Conq', 'air_ground_Bttl']);
  const missionNames = new Set<string>();
  for (const cat of skirmish.blocks) {
    if (targetCats.has(cat.name)) {
      for (const m of listParams(cat, 'm')) {
        if (!String(m).toLowerCase().includes('newbie')) missionNames.add(String(m));
      }
    } else if (cat.name === 'test') {
      for (const m of listParams(cat, 'm')) {
        if (/^great_war_/i.test(String(m))) missionNames.add(String(m));
      }
    }
  }

  interface Acc {
    levelPath: string;
    missions: string[];
    minX: number; maxX: number; minZ: number; maxZ: number;
    hasBattleBox: boolean;
    t1Spawns: PoiPoint[];
    t2Spawns: PoiPoint[];
    slots: SpawnSlot[];
    battleAreas: BattleArea[];
    caps: PoiPoint[];
  }
  const byLevel = new Map<string, Acc>();

  for (const mName of missionNames) {
    const mPath = pathByLowerName.get(mName.toLowerCase());
    if (!mPath) continue;
    const doc = misPack.readBlk(mPath);
    const ms = findBlock(doc, 'mission_settings');
    const mis = ms ? findBlock(ms, 'mission') : undefined;
    if (val(mis, 'isTanksAllowed') === false) continue;
    const levelPath = String(val(mis, 'level') ?? '');
    if (!levelPath) continue;
    const levelKey = levelPath.replace(/^levels\//i, '').replace(/\.bin$/i, '').toLowerCase();
    if (levelsFilter && !levelsFilter.has(levelKey)) continue;

    let acc = byLevel.get(levelKey);
    if (!acc) {
      acc = {
        levelPath, missions: [],
        minX: Infinity, maxX: -Infinity, minZ: Infinity, maxZ: -Infinity,
        hasBattleBox: false, t1Spawns: [], t2Spawns: [], slots: [], battleAreas: [], caps: [],
      };
      byLevel.set(levelKey, acc);
    }
    acc.missions.push(mName);

    const areas: BlkBlock[] = [];
    collectAreasRecursive(misPack, mPath, new Set<string>(), areas);

    for (const a of areas) {
      const n = a.name.toLowerCase();
      // Ignore aircraft/heli spawns & zones
      if (/air|heli|bomber|fighter|carrier|ship|boat|naval|sea/.test(n)) continue;
      const box = areaCornersXZ(a);
      if (!box) continue;

      if (n.includes('battle_area') && !n.includes('air') && !n.includes('ship')) {
        const w = box.maxX - box.minX;
        const h = box.maxZ - box.minZ;
        if (w >= 300 && w <= 8000 && h >= 300 && h <= 8000) {
          acc.minX = Math.min(acc.minX, box.minX);
          acc.maxX = Math.max(acc.maxX, box.maxX);
          acc.minZ = Math.min(acc.minZ, box.minZ);
          acc.maxZ = Math.max(acc.maxZ, box.maxZ);
          acc.hasBattleBox = true;
          acc.battleAreas.push({
            mission: mName,
            name: a.name,
            minX: Math.round(box.minX * 10) / 10,
            minZ: Math.round(box.minZ * 10) / 10,
            maxX: Math.round(box.maxX * 10) / 10,
            maxZ: Math.round(box.maxZ * 10) / 10,
          });
        }
      } else if (n.includes('capture_area') || n.includes('capture_zone') || n.includes('cap_zone')) {
        if (!n.includes('brief') && box.rad >= 5 && box.rad <= 250) {
          acc.caps.push({ name: a.name, x: box.cx, y: box.cy, z: box.cz, radius: box.rad, mission: mName });
        }
      } else if (n.includes('spawn') && !n.includes('brief')) {
        const tm = val(a, 'tm');
        const yawDeg = Array.isArray(tm) && tm.length === 12 ? (Math.atan2(Number(tm[2]), Number(tm[0])) * 180) / Math.PI : 0;
        if (n.includes('t1_') || n.includes('team1') || n.includes('_t1') || n.startsWith('teama_spawn_')) {
          acc.t1Spawns.push({ name: a.name, x: box.cx, y: box.cy, z: box.cz, radius: box.rad, mission: mName });
          acc.slots.push({ mission: mName, army: 1, name: a.name, x: box.cx, y: box.cy, z: box.cz, yawDeg });
        } else if (n.includes('t2_') || n.includes('team2') || n.includes('_t2') || n.startsWith('teamb_spawn_')) {
          acc.t2Spawns.push({ name: a.name, x: box.cx, y: box.cy, z: box.cz, radius: box.rad, mission: mName });
          acc.slots.push({ mission: mName, army: 2, name: a.name, x: box.cx, y: box.cy, z: box.cz, yawDeg });
        }
      }
    }
  }

  for (const [levelKey, acc] of byLevel) {
    const t1 = dedupePois(acc.t1Spawns, 90);
    const t2 = dedupePois(acc.t2Spawns, 90);
    const caps = dedupePois(acc.caps, 30);
    // Ensure all spawns & caps are covered inside bounds (with 160m margin)
    for (const p of [...t1, ...t2, ...caps]) {
      acc.minX = Math.min(acc.minX, p.x - 160);
      acc.maxX = Math.max(acc.maxX, p.x + 160);
      acc.minZ = Math.min(acc.minZ, p.z - 160);
      acc.maxZ = Math.max(acc.maxZ, p.z + 160);
    }
    // Expand battle-area union by 120m safety padding
    const margin = 120;
    const mapBake = readMapBake(levelKey);
    const out: LevelPois = {
      level: levelKey,
      levelPath: acc.levelPath,
      missions: acc.missions.sort(),
      boundsMin: [Math.floor(acc.minX - margin), Math.floor(acc.minZ - margin)],
      boundsMax: [Math.ceil(acc.maxX + margin), Math.ceil(acc.maxZ + margin)],
      team1Spawns: t1,
      team2Spawns: t2,
      captureZones: caps,
      spawnSlots: [...acc.slots].sort((a, b) => a.mission.localeCompare(b.mission) || a.army - b.army || a.name.localeCompare(b.name)),
      battleAreas: [...acc.battleAreas].sort((a, b) => a.mission.localeCompare(b.mission) || a.name.localeCompare(b.name)),
      coverBake,
      navBake,
      ...(mapBake && { mapBake }),
    };
    const outPath = join(outDir, `${levelKey}.pois.json`);
    writeFileSync(outPath, `${JSON.stringify(out, null, 2)}\n`, 'utf8');
    console.log(`${levelKey}: missions=${out.missions.length} bounds=[${out.boundsMin[0]}..${out.boundsMax[0]}] x [${out.boundsMin[1]}..${out.boundsMax[1]}] (${out.boundsMax[0] - out.boundsMin[0]}m x ${out.boundsMax[1] - out.boundsMin[1]}m) t1Spawns=${t1.length} t2Spawns=${t2.length} caps=${caps.length}`);
  }
}

main();
