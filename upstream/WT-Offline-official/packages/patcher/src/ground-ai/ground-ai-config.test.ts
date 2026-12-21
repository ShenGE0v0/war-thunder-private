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

describe('compileGroundAiConfigDas split SAM constants', () => {
  it('emits every shipped split SAM constant exactly once with its daScript type', () => {
    const das = compileGroundAiConfigDas(shippedConfig());
    const expected: ReadonlyArray<readonly [string, string]> = [
      ['WTO_AI_SPLIT_SAM_ENABLED', 'let public WTO_AI_SPLIT_SAM_ENABLED : bool = true'],
      ['WTO_AI_SPLIT_SAM_MAX_RANGE_M', 'let public WTO_AI_SPLIT_SAM_MAX_RANGE_M : float = 11000.0'],
      ['WTO_AI_SPLIT_SAM_MISSILE_CHANNELS', 'let public WTO_AI_SPLIT_SAM_MISSILE_CHANNELS : int = 2'],
      ['WTO_AI_SPLIT_SAM_TARGET_CHANNELS', 'let public WTO_AI_SPLIT_SAM_TARGET_CHANNELS : int = 2'],
      ['WTO_AI_SPLIT_SAM_MAX_ATTACKERS', 'let public WTO_AI_SPLIT_SAM_MAX_ATTACKERS : int = 1'],
      ['WTO_AI_SPLIT_SAM_REACTION_SEC', 'let public WTO_AI_SPLIT_SAM_REACTION_SEC : float = 3.0'],
      ['WTO_AI_SPLIT_SAM_RELAUNCH_CD_SEC', 'let public WTO_AI_SPLIT_SAM_RELAUNCH_CD_SEC : float = 10.0'],
      ['WTO_AI_SPLIT_SAM_REARM_SEC', 'let public WTO_AI_SPLIT_SAM_REARM_SEC : float = 40.0'],
      ['WTO_AI_SPLIT_SAM_SITE_MIN_M', 'let public WTO_AI_SPLIT_SAM_SITE_MIN_M : float = 100.0'],
      ['WTO_AI_SPLIT_SAM_SITE_MAX_M', 'let public WTO_AI_SPLIT_SAM_SITE_MAX_M : float = 320.0'],
      ['WTO_AI_SPLIT_SAM_TRAVEL_TIMEOUT_SEC', 'let public WTO_AI_SPLIT_SAM_TRAVEL_TIMEOUT_SEC : float = 45.0'],
      ['WTO_AI_SPLIT_SAM_LAUNCHER_MIN_M', 'let public WTO_AI_SPLIT_SAM_LAUNCHER_MIN_M : float = 15.0'],
      ['WTO_AI_SPLIT_SAM_LAUNCHER_MAX_M', 'let public WTO_AI_SPLIT_SAM_LAUNCHER_MAX_M : float = 35.0'],
    ];
    for (const [name, line] of expected) {
      assert.equal(dasLine(das, name), line);
      const count = das.split('\n').filter((entry) => entry.startsWith(`let public ${name} :`)).length;
      assert.equal(count, 1, name);
    }
  });
});
