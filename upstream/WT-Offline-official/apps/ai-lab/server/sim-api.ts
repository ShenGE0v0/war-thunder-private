/**
 * The lab's simulator endpoints (local only):
 *   GET  /api/sim/options  snapshot version, simulable levels and missions, countries and the
 *                          vehicle list (also what the replay uses to draw each model)
 *   POST /api/sim/lineup   { source: "match", countries1, countries2, br, size, seed }
 *                          or { source: "log", log } -> both teams' vehicle names
 *   POST /api/sim/run      { level, mission, variant, seed, timeLimit, teams } -> { log }
 *                          or { scenario: id, seed? } for a problem scenario (apps/ai-lab/scenarios)
 */
import type { IncomingMessage, ServerResponse } from 'node:http';
import { loadSnapshot, logLineup, matchLineup, vehicleList, type MatchLineupRequest, type Snapshot } from './sim-lineups.ts';
import { listScenarios, runScenario, runSimBattle, simLevels, type SimPaths, type SimRunRequest } from './sim-runs.ts';

export interface SimApiConfig extends SimPaths {
  /** Folder of the vehicle data snapshots (scripts/build-sim-data.ts). */
  readonly simData: string;
  /** The local server's data folder, whose tuning overrides the line-up rules read. */
  readonly serverData: string;
}

function sendJson(res: ServerResponse, status: number, body: unknown): void {
  res.statusCode = status;
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.end(JSON.stringify(body));
}

function readBody(req: IncomingMessage): Promise<Record<string, unknown>> {
  return new Promise((resolve, reject) => {
    let text = '';
    req.setEncoding('utf8');
    req.on('data', (chunk: string) => { text += chunk; });
    req.on('end', () => {
      try { resolve(text === '' ? {} : (JSON.parse(text) as Record<string, unknown>)); } catch (err) { reject(err as Error); }
    });
    req.on('error', reject);
  });
}

function needSnapshot(cfg: SimApiConfig): Snapshot {
  const snapshot = loadSnapshot(cfg.simData);
  if (snapshot === undefined) throw new Error(`no vehicle data snapshot in ${cfg.simData}: run node scripts/build-sim-data.ts --game <game folder>`);
  return snapshot;
}

function options(cfg: SimApiConfig): unknown {
  const snapshot = loadSnapshot(cfg.simData);
  const vehicles = snapshot ? vehicleList(snapshot) : [];
  return {
    snapshot: snapshot?.gameVersion ?? null,
    levels: simLevels(cfg),
    countries: [...new Set(vehicles.map((v) => v.country))].sort(),
    vehicles,
    scenarios: listScenarios(cfg),
  };
}

/** Handles /api/sim/*; false for other paths. `logText` reads a game log or simulator run. */
export async function handleSim(cfg: SimApiConfig, url: URL, req: IncomingMessage, res: ServerResponse,
  logText: (name: string) => Promise<string>): Promise<boolean> {
  if (url.pathname === '/api/sim/options') {
    sendJson(res, 200, options(cfg));
    return true;
  }
  if (url.pathname === '/api/sim/lineup' && req.method === 'POST') {
    const body = await readBody(req);
    const snapshot = needSnapshot(cfg);
    if (body['source'] === 'log') {
      sendJson(res, 200, { teams: logLineup(await logText(String(body['log'] ?? ''))) });
    } else {
      sendJson(res, 200, { teams: matchLineup(snapshot, cfg.serverData, body as unknown as MatchLineupRequest) });
    }
    return true;
  }
  if (url.pathname === '/api/sim/run' && req.method === 'POST') {
    const body = await readBody(req);
    const log = typeof body['scenario'] === 'string'
      ? await runScenario(cfg, needSnapshot(cfg), body['scenario'], typeof body['seed'] === 'number' ? body['seed'] : undefined)
      : await runSimBattle(cfg, needSnapshot(cfg), body as unknown as SimRunRequest);
    sendJson(res, 200, { log });
    return true;
  }
  return false;
}
