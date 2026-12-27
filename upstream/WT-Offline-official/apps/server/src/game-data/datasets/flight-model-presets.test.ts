import assert from 'node:assert/strict';
import test from 'node:test';
import type { BlkBlock, BlkParam } from '@wto/blk';
import type { DatasetSource } from './dataset.ts';
import { flightModelPresets } from './flight-model-presets.ts';

const str = (name: string, value: string): BlkParam => ({ name, value: { type: 'string', value } });
const int = (name: string, value: number): BlkParam => ({ name, value: { type: 'int', value } });
const bool = (name: string, value: boolean): BlkParam => ({ name, value: { type: 'bool', value } });
const blk = (name: string, params: BlkParam[] = [], blocks: BlkBlock[] = []): BlkBlock => ({ name, params, blocks });

const MODEL = 'gamedata/flightmodels/f_test.blk';
const MODEL_KEY = 'f_test';

function sourceOf(files: Record<string, BlkBlock>): DatasetSource {
  const byLower = new Map(Object.entries(files).map(([path, block]) => [path.toLowerCase(), block]));
  return {
    listFiles: () => [...byLower.keys()].sort(),
    readBlk: (_pack, path) => {
      const block = byLower.get(path.toLowerCase());
      if (block === undefined) throw new Error(`missing fixture ${path}`);
      return block;
    },
    readText: () => { throw new Error('readText is not used'); },
    readBytes: () => { throw new Error('readBytes is not used'); },
  };
}

function guidedMissile(params: BlkParam[], seeker: BlkParam[]): BlkBlock {
  return blk('', [], [
    blk('rocket', params, [blk('guidance', [], [blk('radarSeeker', seeker, [])])]),
  ]);
}

function extractOne(presetName: string, payload: BlkBlock, weaponFiles: Record<string, BlkBlock> = {}) {
  const payloadPath = `gamedata/flightmodels/weaponpresets/${presetName}.blk`;
  const model = blk('', [], [
    blk('weapon_presets', [], [blk('preset', [str('name', presetName), str('blk', payloadPath)], [])]),
  ]);
  const result = flightModelPresets.extract(sourceOf({ [MODEL]: model, [payloadPath]: payload, ...weaponFiles }));
  const preset = result[MODEL_KEY]?.find((candidate) => candidate.name === presetName);
  assert.ok(preset, `preset ${presetName} should be extracted`);
  return preset;
}

test('counts radarIntercept ARMs with bulletType aam as ARM, not AAM', () => {
  // LD-10 / AGM-122 shape: bulletType "aam", active:b=no, no semiActive parameter.
  const preset = extractOne('f_test_ld10', blk('', [], [
    blk('Weapon', [str('trigger', 'atgm'), str('blk', 'gamedata/weapons/rocketGuns/cn_ld10.blk'), int('bullets', 2)], []),
  ]), {
    'gamedata/weapons/rocketGuns/cn_ld10.blk': guidedMissile(
      [str('bulletType', 'aam'), str('guidanceType', 'radar'), bool('active', false)],
      [str('targetSignatureType', 'radarIntercept')],
    ),
  });
  assert.equal(preset.armCount, 2);
  assert.equal(preset.atgmCount, 0);
  assert.equal(preset.aamActiveRadar, 0);
  assert.equal(preset.aamInfrared, 0);
});

test('still counts ordinary active-radar and infrared AAMs', () => {
  const preset = extractOne('f_test_mix', blk('', [], [
    blk('Weapon', [str('trigger', 'aam'), str('blk', 'gamedata/weapons/rocketGuns/arh.blk'), int('bullets', 4)], []),
    blk('Weapon', [str('trigger', 'aam'), str('blk', 'gamedata/weapons/rocketGuns/ir.blk'), int('bullets', 2)], []),
  ]), {
    'gamedata/weapons/rocketGuns/arh.blk': guidedMissile(
      [str('bulletType', 'aam'), str('guidanceType', 'radar')],
      [str('targetSignatureType', 'aircraft'), bool('semiActive', false)],
    ),
    'gamedata/weapons/rocketGuns/ir.blk': blk('', [], [
      blk('rocket', [str('bulletType', 'aam'), str('guidanceType', 'infrared')], []),
    ]),
  });
  assert.equal(preset.aamActiveRadar, 4);
  assert.equal(preset.aamInfrared, 2);
  assert.equal(preset.armCount, 0);
});

test('resolves container weapon files and falls back to container bullet count', () => {
  const preset = extractOne('f_test_container', blk('', [], [
    blk('Weapon', [str('trigger', 'atgm'), str('blk', 'gamedata/weapons/rocketGuns/ld10_container.blk')], []),
  ]), {
    'gamedata/weapons/rocketGuns/ld10_container.blk': blk('', [
      bool('container', true),
      int('bullets', 2),
      str('blk', 'gamedata/weapons/rocketGuns/cn_ld10.blk'),
    ], []),
    'gamedata/weapons/rocketGuns/cn_ld10.blk': guidedMissile(
      [str('bulletType', 'aam'), str('guidanceType', 'radar')],
      [str('targetSignatureType', 'radarIntercept')],
    ),
  });
  assert.equal(preset.armCount, 2);
  assert.equal(preset.atgmCount, 0);
  assert.equal(preset.aamActiveRadar, 0);
});

test('a plain trigger atgm missile without a radarIntercept seeker stays atgm', () => {
  const preset = extractOne('f_test_atgm', blk('', [], [
    blk('Weapon', [str('trigger', 'atgm'), str('blk', 'gamedata/weapons/rocketGuns/atgm.blk'), int('bullets', 4)], []),
  ]), {
    'gamedata/weapons/rocketGuns/atgm.blk': blk('', [], [
      blk('rocket', [str('bulletType', 'atgm'), str('guidanceType', 'laser')], []),
    ]),
  });
  assert.equal(preset.atgmCount, 4);
  assert.equal(preset.armCount, 0);
});
