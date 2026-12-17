/** Loading maps and logs through the lab's dev-server API (server/lab-api.ts). */
import {
  decodeMapScene, parsePois, parseTraceLog, readNavPack, type MapPois, type MapScene, type NavPack, type TraceBattle,
} from '@wto/ground-sim';

export interface LogEntry {
  readonly name: string;
  readonly size: number;
  readonly mtime: number;
}

export interface MapEntry {
  readonly level: string;
  readonly pois: boolean;
  /** The level's geometry is there, so it has a 3D map. */
  readonly scene: boolean;
}

export interface MapData {
  readonly pack: NavPack;
  readonly pois: MapPois | undefined;
  readonly scene: MapScene | undefined;
}

async function get(url: string): Promise<Response> {
  const res = await fetch(url);
  if (!res.ok) {
    const body = await res.text();
    throw new Error(`${url}: ${res.status} ${body}`);
  }
  return res;
}

export async function fetchMaps(): Promise<MapEntry[]> {
  return (await (await get('/api/maps')).json()) as MapEntry[];
}

export async function fetchLogs(): Promise<LogEntry[]> {
  return (await (await get('/api/logs')).json()) as LogEntry[];
}

export async function loadLog(name: string): Promise<TraceBattle[]> {
  const text = await (await get(`/api/logs/text?name=${encodeURIComponent(name)}`)).text();
  return parseTraceLog(text);
}

export async function loadMap(entry: MapEntry): Promise<MapData> {
  const bytes = new Uint8Array(await (await get(`/api/maps/file?name=${encodeURIComponent(`${entry.level}.wtonav`)}`)).arrayBuffer());
  const pois = entry.pois
    ? parsePois(await (await get(`/api/maps/file?name=${encodeURIComponent(`${entry.level}.pois.json`)}`)).text())
    : undefined;
  const scene = entry.scene
    ? decodeMapScene(new Uint8Array(await (await get(`/api/scene?name=${encodeURIComponent(entry.level)}`)).arrayBuffer()))
    : undefined;
  return { pack: readNavPack(bytes), pois, scene };
}

/** A vehicle model the simulator knows (server/sim-lineups.ts VehicleListEntry). */
export interface SimVehicle {
  readonly name: string;
  readonly country: string;
  readonly role: string;
  readonly br: number;
  readonly wheeled: boolean;
  readonly turret: boolean;
  readonly autocannon: boolean;
}

export interface SimMission {
  readonly name: string;
  readonly variants: readonly string[];
  readonly caps: number;
}

export interface SimOptions {
  readonly snapshot: string | null;
  readonly levels: readonly { readonly level: string; readonly missions: readonly SimMission[] }[];
  readonly countries: readonly string[];
  readonly vehicles: readonly SimVehicle[];
  /** Problem scenarios (apps/ai-lab/scenarios). */
  readonly scenarios: readonly SimScenarioEntry[];
}

export interface SimScenarioEntry {
  readonly id: string;
  readonly title: string;
  readonly description: string;
}

export interface TeamLineup {
  readonly army: 1 | 2;
  readonly vehicles: readonly string[];
}

export interface SimRunRequest {
  readonly level: string;
  readonly mission: string;
  readonly variant: string;
  readonly seed: number;
  readonly timeLimit: number;
  readonly teams: readonly TeamLineup[];
}

async function post<T>(url: string, body: unknown): Promise<T> {
  const res = await fetch(url, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
  const text = await res.text();
  if (!res.ok) {
    let message = text;
    try { message = (JSON.parse(text) as { error?: string }).error ?? text; } catch { /* plain text */ }
    throw new Error(message);
  }
  return JSON.parse(text) as T;
}

export async function fetchSimOptions(): Promise<SimOptions> {
  return (await (await get('/api/sim/options')).json()) as SimOptions;
}

export async function matchLineup(req: { countries1: string[]; countries2: string[]; br: number; size: number; seed: number }): Promise<TeamLineup[]> {
  return (await post<{ teams: TeamLineup[] }>('/api/sim/lineup', { source: 'match', ...req })).teams;
}

export async function logLineup(log: string): Promise<TeamLineup[]> {
  return (await post<{ teams: TeamLineup[] }>('/api/sim/lineup', { source: 'log', log })).teams;
}

/** Runs a simulated battle; resolves to the name of its trace in the log list. */
export async function runSim(req: SimRunRequest): Promise<string> {
  return (await post<{ log: string }>('/api/sim/run', req)).log;
}

/** Runs a problem scenario with the given seed; resolves to the name of its trace. */
export async function runScenario(id: string, seed: number): Promise<string> {
  return (await post<{ log: string }>('/api/sim/run', { scenario: id, seed })).log;
}

/** A vantage bake file (tools/navgen/vantage) in the lab's vantageDir. */
export async function fetchVantages(): Promise<LogEntry[]> {
  return (await (await get('/api/vantage')).json()) as LogEntry[];
}

export async function loadVantage(name: string): Promise<unknown> {
  return (await get(`/api/vantage/file?name=${encodeURIComponent(name)}`)).json();
}
