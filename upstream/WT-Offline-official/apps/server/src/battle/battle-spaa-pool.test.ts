import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { findBlock, findParam, type BlkBlock } from '@wto/blk';
import type { CatalogueVehicle } from '../game-data/datasets/vehicle-catalogue.ts';
import { tuningFiles } from '../tuning/tuning-loader.ts';
import { isInitialSpaaBattle, rollInitialSpaa, type BattleLaunchPlan } from './battle-matchmaker.ts';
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

const splitVehicles: CatalogueVehicle[] = [
  ...vehicles,
  { ...vehicle('de_future_sam_fcs', 'germany', 'exp_SPAA'), parts: ['de_future_sam_launcher'] },
  { ...vehicle('de_future_sam_launcher', 'germany', 'exp_SPAA'), onlyShownWhenOwned: true },
  { ...vehicle('us_future_sam_fcs', 'usa', 'exp_SPAA'), parts: ['us_future_sam_launcher'] },
  // Even if a future slave launcher were not marked onlyShownWhenOwned, it must never enter standalone.
  { ...vehicle('us_future_sam_launcher', 'usa', 'exp_SPAA'), onlyShownWhenOwned: false },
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

function basePlan(overrides: Record<string, unknown> = {}): BattleLaunchPlan {
  return {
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
    customBots: selectGroundPool(6),
    extraBattleSlots: [],
    ...overrides,
  } as unknown as BattleLaunchPlan;
}

function customBotsOf(settings: BlkBlock): BlkBlock {
  const customRules = findBlock(settings, 'customRules');
  if (!customRules) throw new Error('missing customRules');
  const bots = findBlock(customRules, 'customBots');
  if (!bots) throw new Error('missing customBots');
  return bots;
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
    const plan = basePlan({ customBots: pool });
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

describe('initial SPAA settings', () => {
  it('enables opening SPAA only for Ground Realistic battles', () => {
    const cases = [
      { name: 'ground realistic dom', declaration: { difficulty: 'realistic', requiredClass: 'tank' }, mission: { groundMode: 'dom' }, isPve: false, expected: true },
      { name: 'ground realistic conq', declaration: { difficulty: 'realistic', requiredClass: 'tank' }, mission: { groundMode: 'conq' }, isPve: false, expected: true },
      { name: 'ground realistic bttl', declaration: { difficulty: 'realistic', requiredClass: 'tank' }, mission: { groundMode: 'bttl' }, isPve: false, expected: true },
      { name: 'ground arcade', declaration: { difficulty: 'arcade', requiredClass: 'tank' }, mission: { groundMode: 'dom' }, isPve: false, expected: false },
      { name: 'ground simulator', declaration: { difficulty: 'simulator', requiredClass: 'tank' }, mission: { groundMode: 'dom' }, isPve: false, expected: false },
      { name: 'realistic tank without ground mode', declaration: { difficulty: 'realistic', requiredClass: 'tank' }, mission: {}, isPve: false, expected: false },
      { name: 'air realistic', declaration: { difficulty: 'realistic', requiredClass: 'aircraft' }, mission: {}, isPve: false, expected: false },
      { name: 'naval realistic', declaration: { difficulty: 'realistic', requiredClass: 'ship' }, mission: {}, isPve: false, expected: false },
      { name: 'ground PvE', declaration: { difficulty: 'realistic', requiredClass: 'tank' }, mission: { groundMode: 'dom' }, isPve: true, expected: false },
    ] as const;
    for (const entry of cases) {
      assert.equal(isInitialSpaaBattle(entry.declaration, entry.mission, entry.isPve), entry.expected, entry.name);
    }
  });

  it('rolls each team independently in the inclusive 2..4 range', () => {
    const calls: Array<[number, number]> = [];
    const rolls = [2, 4];
    const counts = rollInitialSpaa((min, max) => {
      calls.push([min, max]);
      return rolls.shift()!;
    });
    assert.deepEqual(calls, [[2, 5], [2, 5]]);
    assert.deepEqual(counts, { teamA: 2, teamB: 4 });
    assert.deepEqual(rollInitialSpaa((min) => min), { teamA: 2, teamB: 2 });
    assert.deepEqual(rollInitialSpaa((_min, max) => max - 1), { teamA: 4, teamB: 4 });
    for (let i = 0; i < 200; i++) {
      const rolled = rollInitialSpaa();
      for (const count of [rolled.teamA, rolled.teamB]) {
        assert.equal(Number.isInteger(count), true);
        assert.ok(count >= 2 && count <= 4, `count ${count} out of range`);
      }
    }
  });

  it('writes counts and team-filtered candidate names when initialSpaa is present', () => {
    const plan = basePlan({
      mission: { name: 'test_mission', path: 'test_mission.blk', missionParams: [], difficultyParams: {}, groundMode: 'dom' },
      countriesAllies: ['usa'],
      countriesAxis: ['germany'],
      customBots: selectGroundPool(6),
      initialSpaa: { teamA: 2, teamB: 4 },
    });
    const bots = customBotsOf(battleMissionSettings(plan, {}));
    assert.deepEqual(findParam(bots, 'wtoInitialSpaaA')?.value, { type: 'string', value: '2' });
    assert.deepEqual(findParam(bots, 'wtoInitialSpaaB')?.value, { type: 'string', value: '4' });
    assert.deepEqual(findParam(bots, 'wtoInitialSpaaNamesA')?.value, { type: 'string', value: 'us_spaa' });
    assert.deepEqual(findParam(bots, 'wtoInitialSpaaNamesB')?.value, { type: 'string', value: 'de_spaa' });
    assert.deepEqual(findParam(bots, 'wtoBotSpaa')?.value, { type: 'string', value: 'de_spaa;us_spaa' });
  });

  it('omits all four initial SPAA params when the plan has none', () => {
    const bots = customBotsOf(battleMissionSettings(basePlan({ customBots: selectGroundPool(6) }), {}));
    for (const name of ['wtoInitialSpaaA', 'wtoInitialSpaaB', 'wtoInitialSpaaNamesA', 'wtoInitialSpaaNamesB']) {
      assert.equal(findParam(bots, name), undefined, name);
    }
  });

  it('keeps counts and writes an empty list when a team has no SPAA candidate', () => {
    const plan = basePlan({
      mission: { name: 'test_mission', path: 'test_mission.blk', missionParams: [], difficultyParams: {}, groundMode: 'dom' },
      countriesAllies: ['usa'],
      countriesAxis: ['germany'],
      customBots: selectGroundPool(4),
      initialSpaa: { teamA: 2, teamB: 3 },
    });
    const bots = customBotsOf(battleMissionSettings(plan, {}));
    assert.deepEqual(findParam(bots, 'wtoInitialSpaaNamesA')?.value, { type: 'string', value: '' });
    assert.deepEqual(findParam(bots, 'wtoInitialSpaaNamesB')?.value, { type: 'string', value: 'de_spaa' });
    assert.deepEqual(findParam(bots, 'wtoInitialSpaaA')?.value, { type: 'string', value: '2' });
    assert.deepEqual(findParam(bots, 'wtoInitialSpaaB')?.value, { type: 'string', value: '3' });
  });

  it('keeps split-SAM FCS masters as one candidate per system and excludes slave launchers', () => {
    const pool = selectCustomBots(splitVehicles, {
      difficulty: 'realistic',
      requiredClass: 'tank',
      allowedClasses: ['tank', 'aircraft'],
      countries: ['usa', 'germany'],
      centerMrank: 6,
      minMrank: 4,
      maxMrank: 8,
      limitPerType: 12,
    }, undefined, weights, loadouts, new Set(), true);
    assert.deepEqual(pool.spaaTanks, ['us_future_sam_fcs', 'de_future_sam_fcs', 'de_spaa', 'us_spaa']);
    assert.equal(pool.spaaTanks.filter((name) => name === 'us_future_sam_fcs').length, 1);
    assert.equal(pool.spaaTanks.filter((name) => name === 'de_future_sam_fcs').length, 1);
    for (const slave of ['us_future_sam_launcher', 'de_future_sam_launcher']) {
      assert.equal(pool.spaaTanks.includes(slave), false, slave);
    }
    const plan = basePlan({
      mission: { name: 'test_mission', path: 'test_mission.blk', missionParams: [], difficultyParams: {}, groundMode: 'dom' },
      countriesAllies: ['usa'],
      countriesAxis: ['germany'],
      customBots: pool,
      initialSpaa: { teamA: 3, teamB: 3 },
    });
    const bots = customBotsOf(battleMissionSettings(plan, {}));
    assert.deepEqual(findParam(bots, 'wtoInitialSpaaNamesA')?.value, { type: 'string', value: 'us_future_sam_fcs;us_spaa' });
    assert.deepEqual(findParam(bots, 'wtoInitialSpaaNamesB')?.value, { type: 'string', value: 'de_future_sam_fcs;de_spaa' });
    assert.deepEqual(findParam(bots, 'wtoInitialSpaaA')?.value, { type: 'string', value: '3' });
    assert.deepEqual(findParam(bots, 'wtoInitialSpaaB')?.value, { type: 'string', value: '3' });
  });
});

describe('battle tuning defaults', () => {
  it('ships four ground bot lives', () => {
    const battle = readBattleTuning(tuningFiles(null, () => {}).read('battle'));
    assert.equal(battle.tankBotRespawns, 4);
  });
});

describe('split SAM master pool selection', () => {
  it('includes split SAM FCS masters in tanks and spaaTanks and excludes slave launchers', () => {
    const pool = selectCustomBots(splitVehicles, {
      difficulty: 'realistic',
      requiredClass: 'tank',
      allowedClasses: ['tank', 'aircraft'],
      countries: ['usa', 'germany'],
      centerMrank: 6,
      minMrank: 4,
      maxMrank: 8,
      limitPerType: 12,
    }, undefined, weights, loadouts, new Set(), true);
    const names = pool.tanks.map((entry) => entry.name);
    assert.ok(names.includes('de_future_sam_fcs'));
    assert.ok(names.includes('us_future_sam_fcs'));
    assert.ok(!names.includes('de_future_sam_launcher'));
    assert.ok(!names.includes('us_future_sam_launcher'));
    assert.ok(pool.spaaTanks.includes('de_future_sam_fcs'));
    assert.ok(pool.spaaTanks.includes('us_future_sam_fcs'));
  });

  it('excludes split SAM FCS masters when split SAM AI is disabled', () => {
    const pool = selectCustomBots(splitVehicles, {
      difficulty: 'realistic',
      requiredClass: 'tank',
      allowedClasses: ['tank', 'aircraft'],
      countries: ['usa', 'germany'],
      centerMrank: 6,
      minMrank: 4,
      maxMrank: 8,
      limitPerType: 12,
    }, undefined, weights, loadouts, new Set(), false);
    const names = pool.tanks.map((entry) => entry.name);
    assert.ok(!names.includes('de_future_sam_fcs'));
    assert.ok(!names.includes('us_future_sam_fcs'));
    assert.ok(!names.includes('de_future_sam_launcher'));
    assert.ok(!names.includes('us_future_sam_launcher'));
  });
});
