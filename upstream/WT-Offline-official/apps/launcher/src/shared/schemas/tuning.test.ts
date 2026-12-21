import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { GroundAiTuningPatchSchema } from './tuning.ts';

function parseFireControl(fireControl: Record<string, unknown>) {
  return GroundAiTuningPatchSchema.parse({ fireControl });
}

describe('launcher ground AI weak point tuning schema', () => {
  it('accepts the default weak point values', () => {
    const parsed = parseFireControl({
      weakPointAim: true,
      weakPointRefreshSec: 1.5,
      weakPointMaxCandidates: 16,
      weakPointMaxRangeM: 2000,
    });
    assert.deepEqual(parsed.fireControl, {
      weakPointAim: true,
      weakPointRefreshSec: 1.5,
      weakPointMaxCandidates: 16,
      weakPointMaxRangeM: 2000,
    });
  });

  it('accepts the inclusive bounds of every weak point setting', () => {
    assert.doesNotThrow(() => parseFireControl({ weakPointAim: false, weakPointRefreshSec: 0.25, weakPointMaxCandidates: 4, weakPointMaxRangeM: 200 }));
    assert.doesNotThrow(() => parseFireControl({ weakPointAim: true, weakPointRefreshSec: 10, weakPointMaxCandidates: 32, weakPointMaxRangeM: 3000 }));
  });

  it('rejects out-of-range weak point values', () => {
    assert.throws(() => parseFireControl({ weakPointRefreshSec: 0.24 }));
    assert.throws(() => parseFireControl({ weakPointRefreshSec: 10.01 }));
    assert.throws(() => parseFireControl({ weakPointMaxCandidates: 3 }));
    assert.throws(() => parseFireControl({ weakPointMaxCandidates: 33 }));
    assert.throws(() => parseFireControl({ weakPointMaxRangeM: 199 }));
    assert.throws(() => parseFireControl({ weakPointMaxRangeM: 3001 }));
  });

  it('rejects wrongly-typed weak point values', () => {
    assert.throws(() => parseFireControl({ weakPointAim: 'yes' }));
    assert.throws(() => parseFireControl({ weakPointRefreshSec: '1.5' }));
    assert.throws(() => parseFireControl({ weakPointMaxCandidates: 4.5 }));
    assert.throws(() => parseFireControl({ weakPointMaxRangeM: '2000' }));
  });

  it('rejects a non-integer candidate cap at both bounds', () => {
    assert.throws(() => parseFireControl({ weakPointMaxCandidates: 4.5 }));
    assert.throws(() => parseFireControl({ weakPointMaxCandidates: 31.5 }));
  });
});

describe('launcher ground AI split SAM tuning schema', () => {
  it('accepts valid split SAM patches and rejects out-of-range values', () => {
    const parsed = GroundAiTuningPatchSchema.parse({
      splitSam: {
        enabled: true,
        maxEngageRangeM: 11000,
        missileChannelsMax: 2,
        targetChannelsMax: 2,
        maxAttackersPerTarget: 1,
        reactionDelaySec: 3,
        relaunchCooldownSec: 10,
        rearmTimeSec: 40,
        siteMinDistFromSpawnM: 100,
        siteMaxDistFromSpawnM: 320,
        siteTravelTimeoutSec: 45,
        launcherRadiusMinM: 15,
        launcherRadiusMaxM: 35,
      },
    });
    assert.equal(parsed.splitSam?.maxEngageRangeM, 11000);
    assert.throws(() => GroundAiTuningPatchSchema.parse({ splitSam: { maxEngageRangeM: 500 } }));
    assert.throws(() => GroundAiTuningPatchSchema.parse({ splitSam: { missileChannelsMax: 1.5 } }));
  });
});
