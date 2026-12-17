/**
 * Development script: export the ground AI simulator's vehicle data snapshot from a game folder.
 *
 *   node scripts/build-sim-data.ts --game <game folder> [--out <folder>]
 *
 * Reads the game's own files (aces.vromfs.bin, char.vromfs.bin) the way the local server and the
 * game's AI read them and writes, under <out>/<game version>/ (default build/sim-data):
 *   vehicles.json   every ground vehicle model by the game's unit name: chassis, main gun and
 *                   shells (dataset ground-sim-vehicles), with its catalogue entry (country,
 *                   class, ranks) when it has one
 *   meta.json       game version and when the snapshot was taken
 * and <out>/current.json naming the newest snapshot. Game data stays out of the repository; run
 * this again after a game update. The game folder is the unpatched copy, e.g.
 * J:/GAME/WTLab/client-2.61.0.58/wtoffline/stock.
 */
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import {
  GameFiles, groundSimVehicles, vehicleCatalogue, type CatalogueVehicle, type DatasetSource, type GamePackName,
} from '@wto/server';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const { values } = parseArgs({
  options: {
    game: { type: 'string' },
    out: { type: 'string', default: resolve(root, 'build/sim-data') },
  },
});
if (values.game === undefined) throw new Error('usage: node scripts/build-sim-data.ts --game <game folder> [--out <folder>]');

/** The four version bytes of the pack's extended header, highest part last (2.61.0.64). */
function packVersion(file: string): string {
  const head = readFileSync(file).subarray(0, 24);
  if (head.toString('latin1', 0, 4) !== 'VRFx') return 'unknown';
  return [head[23], head[22], head[21], head[20]].join('.');
}

const files = new GameFiles(values.game);
const source: DatasetSource = {
  readBlk: (pack: GamePackName, path: string) => files.pack(pack).readBlk(path),
  readText: (pack: GamePackName, path: string) => files.pack(pack).readText(path),
  readBytes: (pack: GamePackName, path: string) => files.pack(pack).readBytes(path),
  listFiles: (pack: GamePackName) => files.pack(pack).paths(),
};

const version = packVersion(join(values.game, 'aces.vromfs.bin'));
const models = groundSimVehicles.extract(source);
// Keyed by the game's unit name (its case as in the catalogue), which the game's logs use.
const catalogue = new Map<string, CatalogueVehicle>(vehicleCatalogue.extract(source).map((v) => [v.name.toLowerCase(), v]));
const vehicles = Object.fromEntries(Object.entries(models).map(([file, data]) => {
  const entry = catalogue.get(file);
  const name = entry?.name ?? data.name;
  return [name, { ...data, name, ...(entry ? { catalogue: entry } : {}) }];
}));

const folder = join(values.out, version);
mkdirSync(folder, { recursive: true });
writeFileSync(join(folder, 'vehicles.json'), JSON.stringify({ gameVersion: version, vehicles }));
writeFileSync(join(folder, 'meta.json'), JSON.stringify({ gameVersion: version, createdAt: new Date().toISOString(), game: values.game }, null, 2));
writeFileSync(join(values.out, 'current.json'), JSON.stringify({ gameVersion: version }, null, 2));
const withGun = Object.values(models).filter((v) => v.gun !== undefined).length;
console.log(`game ${version}: ${Object.keys(models).length} ground vehicles (${withGun} with a main gun) -> ${folder}`);
