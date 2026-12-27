import assert from 'node:assert/strict';
import test from 'node:test';
import { ensureBlock, findBlock, findParam, type BlkBlock } from '@wto/blk';
import type { VehicleEquipment } from '../game-data/datasets/vehicle-equipment.ts';
import { addOwnedVehicle } from '../profile/profile-hangar.ts';
import { ownsModification } from '../profile/profile-modifications.ts';
import { moduleResearchPoints, setModuleResearchPoints } from '../profile/profile-module-research.ts';
import { EquipmentCatalogue } from './equipment-catalogue.ts';
import { buyAllModifications, outrightPrice } from './modification-purchase.ts';
import { refreshModuleState } from './module-state.ts';

function makeProfile(goldenEagles = 100000): BlkBlock {
  const profile: BlkBlock = {
    name: '',
    params: [
      { name: 'warpointsPos', value: { type: 'int64', value: 1000000n } },
      { name: 'warpointsNeg', value: { type: 'int64', value: 0n } },
      { name: 'goldBalance', value: { type: 'int64', value: BigInt(goldenEagles) } },
    ],
    blocks: [],
  };
  addOwnedVehicle(profile, 'us_m1a2_sep3_abrams');
  return profile;
}

function makeCatalogue(): EquipmentCatalogue {
  const equipment: VehicleEquipment = {
    vehicle: 'us_m1a2_sep3_abrams',
    tierRequirements: [1, 2, 3, 3],
    modifications: [
      {
        name: '120mm_DM_HEAT_FS_ammo_pack',
        tier: 1,
        researchPoints: 13000,
        silverLions: 20000,
        goldenEagles: 0,
        openGoldenEagles: 340,
        requires: [],
        maxCount: 0,
        ammunition: false,
        defaultEnabled: true,
      },
      {
        name: 'new_tank_tracks',
        tier: 1,
        researchPoints: 13000,
        silverLions: 20000,
        goldenEagles: 0,
        openGoldenEagles: 340,
        requires: [],
        maxCount: 0,
        ammunition: false,
        defaultEnabled: true,
      },
    ],
    weapons: [],
  };
  return new EquipmentCatalogue([equipment]);
}

test('modsResearch stores earned RP under <vehicle>_<modification>:i64 and migrates legacy exp:i64', () => {
  const profile = makeProfile();
  const catalogue = makeCatalogue();
  const key = 'us_m1a2_sep3_abrams_120mm_DM_HEAT_FS_ammo_pack';

  // Seed legacy save format (`exp:i64=24`)
  const modsResearch = ensureBlock(profile, 'modsResearch');
  const legacyEntry = ensureBlock(modsResearch, key);
  legacyEntry.params = [
    { name: 'exp', value: { type: 'int64', value: 24n } },
    { name: 'modStatus', value: { type: 'int', value: 2 } },
  ];

  assert.equal(moduleResearchPoints(profile, 'us_m1a2_sep3_abrams', '120mm_DM_HEAT_FS_ammo_pack'), 24);

  // Refreshing module state must rewrite to `<key>:i64=24` without `exp`
  refreshModuleState(profile, catalogue);
  const migrated = findBlock(findBlock(profile, 'modsResearch')!, key)!;
  assert.equal(findParam(migrated, 'exp'), undefined);
  assert.deepEqual(findParam(migrated, key)?.value, { type: 'int64', value: 24n });
  assert.deepEqual(findParam(migrated, 'modStatus')?.value, { type: 'int', value: 2 });
  assert.equal(moduleResearchPoints(profile, 'us_m1a2_sep3_abrams', '120mm_DM_HEAT_FS_ammo_pack'), 24);

  // Direct writes also use `<key>:i64`
  setModuleResearchPoints(profile, 'us_m1a2_sep3_abrams', 'new_tank_tracks', 500);
  const tracksKey = 'us_m1a2_sep3_abrams_new_tank_tracks';
  const tracksEntry = findBlock(findBlock(profile, 'modsResearch')!, tracksKey)!;
  assert.equal(findParam(tracksEntry, 'exp'), undefined);
  assert.deepEqual(findParam(tracksEntry, tracksKey)?.value, { type: 'int64', value: 500n });
});

test('buyAllModifications matches client outright price with partial module RP', () => {
  const profile = makeProfile();
  const catalogue = makeCatalogue();
  setModuleResearchPoints(profile, 'us_m1a2_sep3_abrams', '120mm_DM_HEAT_FS_ammo_pack', 24);
  refreshModuleState(profile, catalogue);

  const heatMod = catalogue.modification('us_m1a2_sep3_abrams', '120mm_DM_HEAT_FS_ammo_pack')!;
  assert.equal(outrightPrice(profile, 'us_m1a2_sep3_abrams', heatMod), 339);

  const wrong = buyAllModifications(profile, catalogue, 'us_m1a2_sep3_abrams', true, { silverLions: 0, goldenEagles: 680 });
  assert.equal(wrong.ok, false);
  if (!wrong.ok) assert.equal(wrong.refusal, 'PRICE_CHANGED');

  const ok = buyAllModifications(profile, catalogue, 'us_m1a2_sep3_abrams', true, { silverLions: 0, goldenEagles: 679 });
  assert.equal(ok.ok, true);
  assert.equal(ownsModification(profile, 'us_m1a2_sep3_abrams', '120mm_DM_HEAT_FS_ammo_pack'), true);
  assert.equal(ownsModification(profile, 'us_m1a2_sep3_abrams', 'new_tank_tracks'), true);
});
