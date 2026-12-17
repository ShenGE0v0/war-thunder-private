/**
 * Development script: write the ground AI tuning constants module for the AI simulator.
 *
 *   node scripts/build-sim-config.ts [--data <local server data folder>] [--out <file>]
 *
 * The game copy build packs the same module (wto_ai_config_common.das) into the game from
 * apps/server/tuning/ground-ai.jsonc, with the data folder's overrides; this writes it where the
 * simulator's module map reads it (default build/wto-ai-sim/wto_ai_config_common.das), so the
 * simulator runs the AI scripts with the same numbers. Without --data only the repository's
 * tuning is read.
 */
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { compileGroundAiConfigDas } from '@wto/patcher';
import { loadGroundAiTuning } from '@wto/server';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const { values } = parseArgs({
  options: {
    data: { type: 'string' },
    out: { type: 'string', default: resolve(root, 'build/wto-ai-sim/wto_ai_config_common.das') },
  },
});

const config = loadGroundAiTuning(values.data ?? null, (line) => console.log(line));
mkdirSync(dirname(values.out), { recursive: true });
writeFileSync(values.out, compileGroundAiConfigDas(config));
console.log(`wrote ${values.out}`);
