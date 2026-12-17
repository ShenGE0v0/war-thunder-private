/**
 * Points of interest written next to each navigation pack (`<level>.pois.json`, tools/navgen):
 * battle bounds, and per mission the team spawns and the capture zones.
 */

export interface MapPoint {
  readonly name: string;
  readonly x: number;
  readonly y: number;
  readonly z: number;
  readonly radius: number;
  readonly mission: string;
}

export interface MapPois {
  readonly level: string;
  readonly missions: string[];
  readonly boundsMin: readonly [number, number];
  readonly boundsMax: readonly [number, number];
  readonly team1Spawns: MapPoint[];
  readonly team2Spawns: MapPoint[];
  readonly captureZones: MapPoint[];
}

function points(value: unknown): MapPoint[] {
  if (!Array.isArray(value)) return [];
  return value.flatMap((p: unknown): MapPoint[] => {
    if (typeof p !== 'object' || p === null) return [];
    const r = p as Record<string, unknown>;
    const n = (k: string): number => (typeof r[k] === 'number' ? (r[k] as number) : 0);
    return [{ name: String(r['name'] ?? ''), x: n('x'), y: n('y'), z: n('z'), radius: n('radius'), mission: String(r['mission'] ?? '') }];
  });
}

function pair(value: unknown): readonly [number, number] {
  return Array.isArray(value) && typeof value[0] === 'number' && typeof value[1] === 'number' ? [value[0], value[1]] : [0, 0];
}

/** Parses the text of a `.pois.json` file. */
export function parsePois(text: string): MapPois {
  const raw = JSON.parse(text) as Record<string, unknown>;
  return {
    level: String(raw['level'] ?? ''),
    missions: Array.isArray(raw['missions']) ? raw['missions'].map(String) : [],
    boundsMin: pair(raw['boundsMin']),
    boundsMax: pair(raw['boundsMax']),
    team1Spawns: points(raw['team1Spawns']),
    team2Spawns: points(raw['team2Spawns']),
    captureZones: points(raw['captureZones']),
  };
}
