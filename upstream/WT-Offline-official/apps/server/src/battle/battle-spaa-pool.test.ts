import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { findBlock, findParam, type BlkBlock } from '@wto/blk';
import type { CatalogueVehicle } from '../game-data/datasets/vehicle-catalogue.ts';
import { tuningFiles } from '../tuning/tuning-loader.ts';
import type { BattleLaunchPlan } from './battle-matchmaker.ts';
import { battleMissionSettings } from './battle-mission-settings.ts';
import { selectCustomBots, type TankLineupWeights } from './battle-ranks.ts';
import { readBattleTuning } from './battle-tuning.ts';
import type { BotTankLoadout } from './bot-tank-loadouts.ts';

function vehicle(name: string, country: string, unitClass: string, isLight = false): CatalogueVehicle {
  return {
    name,
    country: `country_${country}`,
    unitClass,
    ...(isLight ? { isLightTank: true } : {}),
    rank: 1,
    researchPoints: 0,
    silverLions: 0,
    goldenEagles: 0,
    premiumPack: false,
    gift: false,
    event: false,
    inTechTree: true,
    treeOrder: 0,
    parts: [],
    onlyShownWhenOwned: false,
    openCostGold: 0,
    minOpenCostGold: 0,
    economicRank: 6,
    economicRankArcade: 6,
    economicRankHistorical: 6,
    economicRankSimulation: 6,
    economicRankTankHistorical: 6,
    economicRankTankSimulation: 6,
  };
}

const vehicles = [
  vehicle('us_light', 'usa', 'exp_tank', true),
  vehicle('us_medium', 'usa', 'exp_tank'),
  vehicle('us_spaa', 'usa', 'exp_SPAA'),
  vehicle('de_heavy', 'germany', 'exp_heavy_tank'),
  vehicle('de_spaa', 'germany', 'exp_SPAA'),
];

const weights: TankLineupWeights = {
  spaa: 0.7,
  lightTank: 2,
  tankDestroyer: 3,
  heavyTank: 4,
  mediumTank: 5,
  other: 6,
  supportWeight: 7,
  supportMrankBelow: 0,
  supportMaxExtra: 0,
};

const loadouts: ReadonlyMap<string, BotTankLoadout> = new Map([
  ['us_light', { modifications: ['light_only'] }],
  ['de_spaa', {
    primary: { weaponName: 'spaa_gun', bullets: [{ modName: 'spaa_round', count: 120 }] },
    modifications: ['spaa_only'],
  }],
]);

function selectGroundPool(limitPerType = 4) {
  return selectCustomBots(vehicles, {
    difficulty: 'realistic',
    requiredClass: 'tank',
    allowedClasses: ['tank', 'aircraft'],
    countries: ['usa', 'germany'],
    centerMrank: 6,
    minMrank: 4,
    maxMrank: 8,
    limitPerType,
  }, undefined, weights, loadouts, new Set());
}

function entryNames(block: BlkBlock | undefined): string[] {
  return (block?.blocks ?? []).map((child) => {
    const name = findParam(child, 'name')?.value;
    return name?.type === 'string' ? name.value : '';
  });
}

describe('customBots SPAA pool', () => {
  it('is the selected tank pool SPAA subset, preserving weight, country and loadout', () => {
    const pool = selectGroundPool();
    assert.deepEqual(
      pool.tanks.map((entry) => ({ name: entry.name, country: entry.country, weight: entry.weight })),
      [
        { name: 'us_light', country: 'usa', weight: 2 },
        { name: 'de_heavy', country: 'germany', weight: 4 },
        { name: 'us_medium', country: 'usa', weight: 5 },
        { name: 'de_spaa', country: 'germany', weight: 0.7 },
      ],
    );
    // us_spaa was eligible but outside the selected pool; only the selected SPAA belongs here.
    assert.deepEqual(pool.spaaTanks, ['de_spaa']);
    assert.deepEqual(pool.tanks[3]?.tankLoadout, loadouts.get('de_spaa'));
    assert.deepEqual(selectGroundPool(6).spaaTanks, ['de_spaa', 'us_spaa']);
  });

  it('serializes wtoBotSpaa names without adding a block or changing allowedTanks', () => {
    const pool = selectGroundPool(6);
    const plan = {
      sessionId: 'spaa-pool-test',
      modeId: 1,
      modeName: 'tank_event_in_random_battles',
      economicName: 'test',
      missionName: 'test_mission',
      mission: { name: 'test_mission', path: 'test_mission.blk', missionParams: [], difficultyParams: {} },
      missionRuleKeys: [],
      missionFile: 'test_mission.blk',
      missionType: 'domination',
      difficulty: 'realistic',
      country: 'usa',
      playerTeam: 1,
      countryAllies: 'usa',
      countryAxis: 'germany',
      countriesAllies: ['usa'],
      countriesAxis: ['germany'],
      symmetricTeams: false,
      isPve: false,
      minMrank: 4,
      maxMrank: 8,
      maxPlayers: 16,
      maxBots: 15,
      allowSpares: true,
      tankBotRespawns: 4,
      airBotRespawns: 2,
      useTankBots: true,
      useShipBots: false,
      useSpawnScore: false,
      customBots: pool,
      extraBattleSlots: [],
    } as unknown as BattleLaunchPlan;
    const settings = battleMissionSettings(plan, {});
    assert.deepEqual(findParam(settings, 'numTankBotRespawns')?.value, { type: 'int', value: 4 });
    assert.deepEqual(findParam(settings, 'numBotRespawns')?.value, { type: 'int', value: 2 });
    const customRules = findBlock(settings, 'customRules');
    assert.ok(customRules);
    const bots = findBlock(customRules, 'customBots');
    assert.ok(bots);
    assert.deepEqual(findParam(bots, 'numTankBotRespawnsInMultiSlot')?.value, { type: 'int', value: 4 });
    assert.deepEqual(findParam(bots, 'numTankBotRespawnsInVersus')?.value, { type: 'int', value: 4 });
    const allowedTanks = findBlock(bots, 'allowedTanks');
    assert.ok(allowedTanks);
    assert.deepEqual(entryNames(allowedTanks), ['us_light', 'de_heavy', 'us_medium', 'de_spaa', 'us_spaa']);
    assert.equal(findBlock(bots, 'allowedSpaa'), undefined);
    assert.deepEqual(findParam(bots, 'wtoBotSpaa')?.value, { type: 'string', value: 'de_spaa;us_spaa' });
    assert.deepEqual(findParam(bots, 'wtoAmmo_de_spaa')?.value, {
      type: 'string',
      value: 'spaa_gun|spaa_round:120',
    });
  });
});

describe('battle tuning defaults', () => {
  it('ships four ground bot lives', () => {
    const battle = readBattleTuning(tuningFiles(null, () => {}).read('battle'));
    assert.equal(battle.tankBotRespawns, 4);
  });
});
