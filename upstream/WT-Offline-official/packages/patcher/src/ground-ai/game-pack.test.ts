import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { adaptGroundAiScriptForVersion } from './game-pack.ts';

const source = 'gun.loadedBulletType = gun.selectedBulletType';

describe('adaptGroundAiScriptForVersion', () => {
  it('keeps the renamed fields on 2.63 builds', () => {
    assert.equal(adaptGroundAiScriptForVersion(source, '2.63.0.13'), source);
  });

  it('emits the legacy field names before 2.63', () => {
    assert.equal(
      adaptGroundAiScriptForVersion(source, '2.61.0.37'),
      'gun.chosenBulletType = gun.nextBulletType',
    );
    assert.equal(
      adaptGroundAiScriptForVersion(source, '2.62.0.1'),
      'gun.chosenBulletType = gun.nextBulletType',
    );
  });

  it('rejects a missing game version instead of guessing the field names', () => {
    assert.throws(() => adaptGroundAiScriptForVersion(source, null), /requires a target game version/);
    assert.throws(() => adaptGroundAiScriptForVersion(source, undefined), /requires a target game version/);
  });
});
