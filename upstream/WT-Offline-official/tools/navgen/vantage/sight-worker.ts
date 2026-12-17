/**
 * Worker slice of `computeSight`: loads the level's `.wtogeo` once and traces sight rays for a
 * contiguous slice of candidate stations.
 */
import { readFileSync } from 'node:fs';
import { parentPort, workerData } from 'node:worker_threads';
import { readGeo } from '../../../packages/ground-sim/src/index.ts';
import { buildLos } from './los.ts';
import { computeSight, type Station, type VantageParams } from './stations.ts';

interface SightJob {
  readonly geoFile: string;
  readonly stations: readonly Station[];
  readonly targets: readonly [number, number, number][];
  readonly params: VantageParams;
}

const job = workerData as SightJob;
const los = buildLos(readGeo(readFileSync(job.geoFile)));
const sight = computeSight(job.stations, job.targets, job.params, los);
parentPort?.postMessage({ see: sight.see, hull: sight.hull, rays: los.stats.rays });
