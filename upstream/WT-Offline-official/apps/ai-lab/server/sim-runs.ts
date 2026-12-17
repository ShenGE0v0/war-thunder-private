/**
 * Simulated battles started from the page: which levels and missions can be simulated, the
 * scenario file of a run (sim/sim_scenario.das reads it) and the run itself, open-source daScript
 * running native/wto-ai-sim/das/run_battle.das. Each run leaves <stamp>-<mission>-<seed>.simlog
 * (the trace) and .scenario.json next to it in simDir.
 *
 * Problem scenarios (revision plan 3.6) are templates in apps/ai-lab/scenarios/<id>.json: a run
 * request with a title and description whose vehicles may also carry a placement and control
 * ("spawn", "control", "route", "speedMps", "loop", "fire"; see sim_scenario.das).
 */
import { execFile } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { parsePois } from '@wto/ground-sim';
import type { Snapshot, SnapshotVehicle, TeamLineup } from './sim-lineups.ts';

export interface SimPaths {
  readonly repo: string;
  readonly mapsDir: string;
  readonly geoDir: string;
  readonly simDir: string;
}

export interface SimMission {
  readonly name: string;
  /** Point name tags with spawns for both teams, e.g. arcade, hardcore. */
  readonly variants: readonly string[];
  readonly caps: number;
}

export interface SimLevel {
  readonly level: string;
  readonly missions: readonly SimMission[];
}

export interface SimRunRequest {
  readonly level: string;
  readonly mission: string;
  readonly variant: string;
  readonly seed: number;
  readonly timeLimit: number;
  readonly teams: readonly TeamLineup[];
}

/** A vehicle of a problem scenario: its model name plus placement and control. */
export interface ScenarioVehicle {
  readonly name: string;
  readonly [field: string]: unknown;
}

export interface ScenarioTemplate {
  readonly title: string;
  readonly description: string;
  readonly level: string;
  readonly mission: string;
  readonly variant: string;
  readonly seed: number;
  readonly timeLimit: number;
  readonly teams: readonly { readonly army: number; readonly vehicles: readonly ScenarioVehicle[] }[];
}

export interface ScenarioEntry {
  readonly id: string;
  readonly title: string;
  readonly description: string;
}

const VARIANT_TAGS = ['arcade', 'realistic', 'hardcore'] as const;

function pickVariantPoints<T extends { name: string; mission: string }>(list: readonly T[], mission: string, tag: string): T[] {
  const all = list.filter((p) => p.mission === mission);
  const match = (name: string, round: number): boolean => {
    const lower = name.toLowerCase();
    const isSim = lower.includes('hardcore') || lower.includes('_sim_');
    const isRb = lower.includes('realistic');
    const isAb = lower.includes('arcade');
    if (tag === 'hardcore') return round === 0 ? isSim : (round === 1 ? isAb : !isRb);
    if (tag === 'realistic') return round === 0 ? isRb : (round === 1 ? isAb : !isSim);
    return round === 0 ? isAb : (round === 1 ? (!isSim && !isRb) : true);
  };
  for (let round = 0; round < 3; round++) {
    const picked = all.filter((p) => match(p.name, round));
    if (picked.length > 0) return picked;
  }
  return all;
}

/** Levels with a navigation pack, points and geometry, and their missions with spawns for both teams. */
export function simLevels(paths: SimPaths): SimLevel[] {
  if (!existsSync(paths.mapsDir)) return [];
  return readdirSync(paths.mapsDir)
    .filter((f) => f.endsWith('.pois.json'))
    .map((f) => f.slice(0, -'.pois.json'.length))
    .filter((level) => existsSync(path.join(paths.mapsDir, `${level}.wtonav`)) && existsSync(path.join(paths.geoDir, `${level}.wtogeo`)))
    .map((level) => {
      const pois = parsePois(readFileSync(path.join(paths.mapsDir, `${level}.pois.json`), 'utf8'));
      const missions = pois.missions.flatMap((name): SimMission[] => {
        const t1 = pois.team1Spawns.filter((p) => p.mission === name);
        const t2 = pois.team2Spawns.filter((p) => p.mission === name);
        if (t1.length === 0 || t2.length === 0) return [];
        const caps = pickVariantPoints(pois.captureZones, name, 'arcade').length;
        return [{ name, variants: [...VARIANT_TAGS], caps }];
      });
      return { level, missions };
    })
    .filter((l) => l.missions.length > 0);
}

/** A vehicle's entry in the scenario: its model data without the catalogue, plus country and light tag. */
function scenarioVehicle(v: SnapshotVehicle): Record<string, unknown> {
  const { catalogue, ...data } = v;
  return { ...data, country: (catalogue?.country ?? '').replace(/^country_/, ''), isLightTank: catalogue?.isLightTank === true };
}

type RunTeams = readonly { readonly army: number; readonly vehicles: readonly (string | ScenarioVehicle)[] }[];

/** Writes the scenario of a run; throws when a vehicle is not in the snapshot. */
export function writeScenario(paths: SimPaths, snapshot: Snapshot, req: Omit<SimRunRequest, 'teams'> & { teams: RunTeams },
  file: string): void {
  const teams = req.teams.map((team) => ({
    army: team.army,
    vehicles: team.vehicles.map((entry) => {
      const { name, ...control } = typeof entry === 'string' ? { name: entry } : entry;
      const v = snapshot.vehicles[name];
      if (v === undefined) throw new Error(`vehicle ${name} is not in the ${snapshot.gameVersion} snapshot`);
      return { ...scenarioVehicle(v), ...control };
    }),
  }));
  const scenario = {
    level: req.level, mission: req.mission, variant: req.variant === 'all' ? '' : req.variant,
    seed: req.seed, timeLimit: req.timeLimit, maps: paths.mapsDir, geo: paths.geoDir, gameVersion: snapshot.gameVersion, teams,
  };
  writeFileSync(file, JSON.stringify(scenario, null, 1));
}

function run(file: string, args: readonly string[], cwd: string, timeoutMs: number): Promise<string> {
  return new Promise((resolve, reject) => {
    execFile(file, [...args], { cwd, timeout: timeoutMs, maxBuffer: 512 * 1024 * 1024 }, (err, stdout, stderr) => {
      if (err !== null) reject(new Error(`${path.basename(file)} failed: ${stderr || err.message}`));
      else resolve(stdout);
    });
  });
}

function scenariosDir(paths: SimPaths): string {
  return path.join(paths.repo, 'apps', 'ai-lab', 'scenarios');
}

/** The problem scenarios, by file name. */
export function listScenarios(paths: SimPaths): ScenarioEntry[] {
  const dir = scenariosDir(paths);
  if (!existsSync(dir)) return [];
  return readdirSync(dir).filter((f) => f.endsWith('.json')).sort().map((f) => {
    const t = JSON.parse(readFileSync(path.join(dir, f), 'utf8')) as ScenarioTemplate;
    return { id: f.slice(0, -'.json'.length), title: t.title, description: t.description };
  });
}

/** Runs a problem scenario, with another seed when given; resolves to the name of its trace. */
export async function runScenario(paths: SimPaths, snapshot: Snapshot, id: string, seed: number | undefined): Promise<string> {
  if (!/^[\w-]+$/.test(id)) throw new Error(`bad scenario id ${id}`);
  const t = JSON.parse(readFileSync(path.join(scenariosDir(paths), `${id}.json`), 'utf8')) as ScenarioTemplate;
  return runSimBattle(paths, snapshot, { ...t, seed: seed ?? t.seed }, id);
}

/** Runs one simulated battle; resolves to the name of its trace in simDir. */
export async function runSimBattle(paths: SimPaths, snapshot: Snapshot, req: Omit<SimRunRequest, 'teams'> & { teams: RunTeams },
  label?: string): Promise<string> {
  const build = path.join(paths.repo, 'build');
  const daslang = path.join(build, 'daslang', 'bin', 'daslang.exe');
  if (!existsSync(daslang)) throw new Error('daslang is missing: run native/wto-ai-sim/build.ps1');
  if (!existsSync(path.join(build, 'wto-ai-sim', 'wto_ai_config_common.das'))) {
    await run(process.execPath, [path.join(paths.repo, 'scripts', 'build-sim-config.ts')], paths.repo, 60_000);
  }
  mkdirSync(paths.simDir, { recursive: true });
  const stamp = new Date().toISOString().replace(/[-:]/g, '').replace('T', '-').slice(0, 15);
  const base = `${stamp}-${label ?? req.mission}-${req.seed}`;
  const scenarioFile = path.join(paths.simDir, `${base}.scenario.json`);
  writeScenario(paths, snapshot, req, scenarioFile);
  const das = path.join(paths.repo, 'native', 'wto-ai-sim', 'das');
  const trace = await run(daslang, ['-v1syntax', '-project', path.join(das, 'sim.das_project'), path.join(das, 'run_battle.das'),
    '--', '--scenario', scenarioFile], build, 600_000);
  const failed = /WTO_SIM\|FAILED\|reason=([^\r\n]*)/.exec(trace);
  if (failed !== null) throw new Error(failed[1]);
  writeFileSync(path.join(paths.simDir, `${base}.simlog`), trace);
  return `${base}.simlog`;
}
