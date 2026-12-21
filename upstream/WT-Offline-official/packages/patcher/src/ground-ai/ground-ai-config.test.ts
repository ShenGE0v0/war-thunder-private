import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { describe, it } from 'node:test';
import { parseJsonc } from '@wto/jsonc';
import { compileGroundAiConfigDas, type GroundAiConfig } from './ground-ai-config.ts';

const shippedPath = fileURLToPath(new URL('../../../../apps/server/tuning/ground-ai.jsonc', import.meta.url));

function shippedConfig(): GroundAiConfig {
  return parseJsonc(readFileSync(shippedPath, 'utf8')) as GroundAiConfig;
}

function dasLine(das: string, name: string): string | undefined {
  return das.split('\n').find((line) => line.startsWith(`let public ${name} :`));
}

function withFireControl(patch: Partial<GroundAiConfig['fireControl']>): GroundAiConfig {
  const config = shippedConfig();
  return { ...config, fireControl: { ...config.fireControl, ...patch } };
}

describe('compileGroundAiConfigDas weak point constants', () => {
  it('emits the shipped weak point defaults with their daScript types', () => {
    const das = compileGroundAiConfigDas(shippedConfig());
    assert.equal(dasLine(das, 'WTO_AI_FC_WEAK_POINT_AIM'), 'let public WTO_AI_FC_WEAK_POINT_AIM : bool = true');
    assert.equal(dasLine(das, 'WTO_AI_FC_WEAK_POINT_REFRESH_SEC'), 'let public WTO_AI_FC_WEAK_POINT_REFRESH_SEC : float = 1.5');
    assert.equal(dasLine(das, 'WTO_AI_FC_WEAK_POINT_MAX_CANDIDATES'), 'let public WTO_AI_FC_WEAK_POINT_MAX_CANDIDATES : int = 16');
    assert.equal(dasLine(das, 'WTO_AI_FC_WEAK_POINT_MAX_RANGE_M'), 'let public WTO_AI_FC_WEAK_POINT_MAX_RANGE_M : float = 2000.0');
  });

  it('follows non-default values and formats integer-valued floats', () => {
    const das = compileGroundAiConfigDas(withFireControl({
      weakPointAim: false,
      weakPointRefreshSec: 0.25,
      weakPointMaxCandidates: 32,
      weakPointMaxRangeM: 3000,
    }));
    assert.equal(dasLine(das, 'WTO_AI_FC_WEAK_POINT_AIM'), 'let public WTO_AI_FC_WEAK_POINT_AIM : bool = false');
    assert.equal(dasLine(das, 'WTO_AI_FC_WEAK_POINT_REFRESH_SEC'), 'let public WTO_AI_FC_WEAK_POINT_REFRESH_SEC : float = 0.25');
    assert.equal(dasLine(das, 'WTO_AI_FC_WEAK_POINT_MAX_CANDIDATES'), 'let public WTO_AI_FC_WEAK_POINT_MAX_CANDIDATES : int = 32');
    assert.equal(dasLine(das, 'WTO_AI_FC_WEAK_POINT_MAX_RANGE_M'), 'let public WTO_AI_FC_WEAK_POINT_MAX_RANGE_M : float = 3000.0');
  });

  it('rejects a non-integer weak point candidate cap', () => {
    assert.throws(
      () => compileGroundAiConfigDas(withFireControl({ weakPointMaxCandidates: 4.5 as never })),
      /WTO_AI_FC_WEAK_POINT_MAX_CANDIDATES must be a 32-bit integer/,
    );
  });

  it('rejects a non-boolean weak point switch and a non-finite refresh interval', () => {
    assert.throws(
      () => compileGroundAiConfigDas(withFireControl({ weakPointAim: 1 as never })),
      /WTO_AI_FC_WEAK_POINT_AIM must be boolean/,
    );
    assert.throws(
      () => compileGroundAiConfigDas(withFireControl({ weakPointRefreshSec: Number.NaN })),
      /WTO_AI_FC_WEAK_POINT_REFRESH_SEC must be finite/,
    );
  });

  it('declares each weak point constant exactly once', () => {
    const das = compileGroundAiConfigDas(shippedConfig());
    for (const name of [
      'WTO_AI_FC_WEAK_POINT_AIM',
      'WTO_AI_FC_WEAK_POINT_REFRESH_SEC',
      'WTO_AI_FC_WEAK_POINT_MAX_CANDIDATES',
      'WTO_AI_FC_WEAK_POINT_MAX_RANGE_M',
    ]) {
      const count = das.split('\n').filter((line) => line.startsWith(`let public ${name} :`)).length;
      assert.equal(count, 1, name);
    }
  });
});
