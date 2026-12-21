import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { compileGroundAiConfigDas } from '@wto/patcher';
import { loadGroundAiTuning, readGroundAiTuning } from './ground-ai-tuning.ts';
import { TuningReader } from './tuning-reader.ts';

const shipped = loadGroundAiTuning(null, () => {});

function readWithFireControl(patch: Record<string, unknown>) {
  const raw = { ...shipped, fireControl: { ...shipped.fireControl, ...patch } };
  return readGroundAiTuning(new TuningReader('ground-ai.jsonc', raw));
}

describe('ground AI weak point tuning', () => {
  it('reads the shipped weak point defaults', () => {
    assert.equal(shipped.fireControl.weakPointAim, true);
    assert.equal(shipped.fireControl.weakPointRefreshSec, 1.5);
    assert.equal(shipped.fireControl.weakPointMaxCandidates, 16);
    assert.equal(shipped.fireControl.weakPointMaxRangeM, 2000);
  });

  it('accepts the inclusive bounds of every weak point setting', () => {
    const low = readWithFireControl({
      weakPointRefreshSec: 0.25,
      weakPointMaxCandidates: 4,
      weakPointMaxRangeM: 200,
    });
    assert.equal(low.fireControl.weakPointAim, true);
    assert.equal(low.fireControl.weakPointRefreshSec, 0.25);
    assert.equal(low.fireControl.weakPointMaxCandidates, 4);
    assert.equal(low.fireControl.weakPointMaxRangeM, 200);

    const high = readWithFireControl({
      weakPointAim: false,
      weakPointRefreshSec: 10,
      weakPointMaxCandidates: 32,
      weakPointMaxRangeM: 3000,
    });
    assert.equal(high.fireControl.weakPointAim, false);
    assert.equal(high.fireControl.weakPointRefreshSec, 10);
    assert.equal(high.fireControl.weakPointMaxCandidates, 32);
    assert.equal(high.fireControl.weakPointMaxRangeM, 3000);
  });

  it('rejects out-of-range weak point values', () => {
    assert.throws(() => readWithFireControl({ weakPointRefreshSec: 0.24 }), /weakPointRefreshSec must be at least 0.25/);
    assert.throws(() => readWithFireControl({ weakPointRefreshSec: 10.01 }), /weakPointRefreshSec must be at most 10/);
    assert.throws(() => readWithFireControl({ weakPointMaxCandidates: 3 }), /weakPointMaxCandidates must be at least 4/);
    assert.throws(() => readWithFireControl({ weakPointMaxCandidates: 33 }), /weakPointMaxCandidates must be at most 32/);
    assert.throws(() => readWithFireControl({ weakPointMaxRangeM: 199 }), /weakPointMaxRangeM must be at least 200/);
    assert.throws(() => readWithFireControl({ weakPointMaxRangeM: 3001 }), /weakPointMaxRangeM must be at most 3000/);
  });

  it('rejects wrongly-typed weak point values', () => {
    assert.throws(() => readWithFireControl({ weakPointAim: 'yes' }), /weakPointAim must be true or false/);
    assert.throws(() => readWithFireControl({ weakPointRefreshSec: '1.5' }), /weakPointRefreshSec must be a number/);
    assert.throws(() => readWithFireControl({ weakPointMaxCandidates: 16.5 }), /weakPointMaxCandidates must be a whole number/);
    assert.throws(() => readWithFireControl({ weakPointMaxCandidates: '16' }), /weakPointMaxCandidates must be a whole number/);
    assert.throws(() => readWithFireControl({ weakPointMaxRangeM: null }), /weakPointMaxRangeM must be a number/);
  });

  it('compiles the read weak point values to the DAS constants', () => {
    const tuning = readWithFireControl({
      weakPointAim: false,
      weakPointRefreshSec: 3.5,
      weakPointMaxCandidates: 8,
      weakPointMaxRangeM: 1500,
    });
    const das = compileGroundAiConfigDas(tuning);
    assert.match(das, /^let public WTO_AI_FC_WEAK_POINT_AIM : bool = false$/m);
    assert.match(das, /^let public WTO_AI_FC_WEAK_POINT_REFRESH_SEC : float = 3.5$/m);
    assert.match(das, /^let public WTO_AI_FC_WEAK_POINT_MAX_CANDIDATES : int = 8$/m);
    assert.match(das, /^let public WTO_AI_FC_WEAK_POINT_MAX_RANGE_M : float = 1500.0$/m);
  });
});
