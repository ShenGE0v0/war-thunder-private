import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';
import { findBlock, findParam, type BlkBlock } from '@wto/blk';
import type { CatalogueVehicle } from '../game-data/datasets/vehicle-catalogue.ts';
import { tuningFiles } from '../tuning/tuning-loader.ts';
import { ensureEnemyModernAirDefenceCountry, type CoalitionPairing } from './battle-coalitions.ts';
import { isInitialSpaaBattle, rollInitialSpaa, type BattleLaunchPlan } from './battle-matchmaker.ts';
import { battleMissionSettings } from './battle-mission-settings.ts';
import { MODERN_AIR_DEFENCE_MIN_MRANK, selectCustomBots, vehicleMrank, type TankLineupWeights } from './battle-ranks.ts';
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

function rankedVehicle(name: string, country: string, unitClass: string, mrank: number, parts: string[] = []): CatalogueVehicle {
  return {
    ...vehicle(name, country, unitClass),
    economicRankArcade: mrank,
    economicRankHistorical: mrank,
    economicRankSimulation: mrank,
    economicRankTankHistorical: mrank,
    economicRankTankSimulation: mrank,
    parts,
  };
}

/** Modern top-tier SPAA/SAMs (mrank 34..37) with late Cold War decoys mixed in. */
const topTierVehicles: CatalogueVehicle[] = [
  rankedVehicle('ussr_t_80bvm', 'ussr', 'exp_tank', 37),
  rankedVehicle('ussr_buk_m3_fcs', 'ussr', 'exp_SPAA', 35, ['ussr_buk_m3_launcher']),
  { ...rankedVehicle('ussr_buk_m3_launcher', 'ussr', 'exp_SPAA', 35), onlyShownWhenOwned: true },
  rankedVehicle('ussr_pantsyr_s1', 'ussr', 'exp_SPAA', 34),
  rankedVehicle('ussr_pantsyr_sm_sv', 'ussr', 'exp_SPAA', 37),
  rankedVehicle('ussr_zprk_2s6', 'ussr', 'exp_SPAA', 31),
  rankedVehicle('jp_type_03_chusam_fcs', 'japan', 'exp_SPAA', 35, ['jp_type_03_chusam_launcher']),
  { ...rankedVehicle('jp_type_03_chusam_launcher', 'japan', 'exp_SPAA', 35), onlyShownWhenOwned: true },
  rankedVehicle('jp_type_81_tansam_fcs', 'japan', 'exp_SPAA', 33, ['jp_type_81_tansam_launcher']),
  { ...rankedVehicle('jp_type_81_tansam_launcher', 'japan', 'exp_SPAA', 33), onlyShownWhenOwned: true },
  rankedVehicle('jp_type_90', 'japan', 'exp_tank', 37),
  rankedVehicle('fr_samp_t_fcs', 'france', 'exp_SPAA', 37, ['fr_samp_t_launcher']),
  { ...rankedVehicle('fr_samp_t_launcher', 'france', 'exp_SPAA', 37), onlyShownWhenOwned: true },
  rankedVehicle('fr_crotale_ng', 'france', 'exp_SPAA', 34),
  rankedVehicle('fr_leclerc', 'france', 'exp_tank', 37),
  rankedVehicle('cn_ztz_99a', 'china', 'exp_tank', 37),
  rankedVehicle('cn_hq_11', 'china', 'exp_SPAA', 37),
  rankedVehicle('cn_fk_2000', 'china', 'exp_SPAA', 34),
  rankedVehicle('cn_pgz_09', 'china', 'exp_SPAA', 28),
  rankedVehicle('sw_nasams_fcs', 'sweden', 'exp_SPAA', 36, ['sw_nasams_launcher']),
  { ...rankedVehicle('sw_nasams_launcher', 'sweden', 'exp_SPAA', 36), onlyShownWhenOwned: true },
  rankedVehicle('sw_crotale_ng', 'sweden', 'exp_SPAA', 34),
  rankedVehicle('sw_lvkv_90c', 'sweden', 'exp_SPAA', 29),
  rankedVehicle('sw_strv_122b', 'sweden', 'exp_tank', 37),
  rankedVehicle('il_spyder_aio', 'israel', 'exp_SPAA', 36),
  rankedVehicle('il_tor_m1', 'israel', 'exp_SPAA', 32),
  rankedVehicle('il_merkava_mk4', 'israel', 'exp_tank', 37),
];

/** Two countries per team, each with one single SPAA and one split-SAM radar master. */
const coalitionVehicles: CatalogueVehicle[] = [
  ...splitVehicles,
  vehicle('uk_spaa_single', 'britain', 'exp_SPAA'),
  { ...vehicle('uk_spaa_fcs', 'britain', 'exp_SPAA'), parts: ['uk_spaa_launcher'] },
  { ...vehicle('uk_spaa_launcher', 'britain', 'exp_SPAA'), onlyShownWhenOwned: true },
  vehicle('ussr_spaa_single', 'ussr', 'exp_SPAA'),
  { ...vehicle('ussr_spaa_fcs', 'ussr', 'exp_SPAA'), parts: ['ussr_spaa_launcher'] },
  { ...vehicle('ussr_spaa_launcher', 'ussr', 'exp_SPAA'), onlyShownWhenOwned: true },
];

/** USA has three singles and two different split systems; Germany has two singles. */
const shuffleVehicles: CatalogueVehicle[] = [
  vehicle('us_light', 'usa', 'exp_tank'),
  vehicle('us_medium', 'usa', 'exp_tank'),
  vehicle('us_aa_1', 'usa', 'exp_SPAA'),
  vehicle('us_aa_2', 'usa', 'exp_SPAA'),
  vehicle('us_aa_3', 'usa', 'exp_SPAA'),
  { ...vehicle('us_sam_a_fcs', 'usa', 'exp_SPAA'), parts: ['us_sam_a_launcher'] },
  { ...vehicle('us_sam_a_launcher', 'usa', 'exp_SPAA'), onlyShownWhenOwned: true },
  { ...vehicle('us_sam_b_fcs', 'usa', 'exp_SPAA'), parts: ['us_sam_b_launcher'] },
  { ...vehicle('us_sam_b_launcher', 'usa', 'exp_SPAA'), onlyShownWhenOwned: true },
  vehicle('de_heavy', 'germany', 'exp_heavy_tank'),
  vehicle('de_aa_1', 'germany', 'exp_SPAA'),
  vehicle('de_aa_2', 'germany', 'exp_SPAA'),
];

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

/** The real Ground Realistic pool shape: script air defence on, so bots' tanks carry no SPAA. */
function selectScriptAirDefencePool(catalogue: readonly CatalogueVehicle[], countries: readonly string[], limitPerType = 20) {
  return selectCustomBots(catalogue, {
    difficulty: 'realistic',
    requiredClass: 'tank',
    allowedClasses: ['tank', 'aircraft'],
    countries,
    centerMrank: 6,
    minMrank: 4,
    maxMrank: 8,
    limitPerType,
  }, undefined, weights, loadouts, new Set(), true, true);
}

function airDefNames(bots: BlkBlock, team: 'A' | 'B'): string[] {
  const value = findParam(bots, `wtoAirDefNames${team}`)?.value;
  assert.equal(value?.type, 'string');
  return value?.type === 'string' && value.value !== '' ? value.value.split(';') : [];
}

/** Deterministic LCG picker matching randomInt(maxExclusive): returns 0..maxExclusive-1. */
function seededPick(seed: number): (maxExclusive: number) => number {
  let state = seed >>> 0;
  return (maxExclusive: number) => {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    return state % Math.max(1, maxExclusive);
  };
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

  it('rolls 3..4 top-tier enemy units while the player team stays in 2..4', () => {
    const calls: Array<[number, number]> = [];
    const rolls = [2, 4, 3];
    const playerOnB = rollInitialSpaa((min, max) => {
      calls.push([min, max]);
      return rolls.shift()!;
    }, 2);
    assert.deepEqual(calls, [[2, 5], [2, 5], [3, 5]]);
    assert.deepEqual(playerOnB, { teamA: 3, teamB: 4 });
    const rolls2 = [3, 2, 4];
    const calls2: Array<[number, number]> = [];
    const playerOnA = rollInitialSpaa((min, max) => {
      calls2.push([min, max]);
      return rolls2.shift()!;
    }, 1);
    assert.deepEqual(calls2, [[2, 5], [2, 5], [3, 5]]);
    assert.deepEqual(playerOnA, { teamA: 3, teamB: 4 });
    for (let i = 0; i < 400; i++) {
      const rolled = rollInitialSpaa(undefined, 2);
      assert.ok(rolled.teamA >= 3 && rolled.teamA <= 4, `enemy team A ${rolled.teamA} out of 3..4`);
      assert.ok(rolled.teamB >= 2 && rolled.teamB <= 4, `player team B ${rolled.teamB} out of 2..4`);
      const flipped = rollInitialSpaa(undefined, 1);
      assert.ok(flipped.teamB >= 3 && flipped.teamB <= 4, `enemy team B ${flipped.teamB} out of 3..4`);
      assert.ok(flipped.teamA >= 2 && flipped.teamA <= 4, `player team A ${flipped.teamA} out of 2..4`);
    }
  });

  it('hands Ground Realistic air defence to the script: counts, candidates and no SPAA for bots', () => {
    const plan = basePlan({
      mission: { name: 'test_mission', path: 'test_mission.blk', missionParams: [], difficultyParams: {}, groundMode: 'dom' },
      countriesAllies: ['usa'],
      countriesAxis: ['germany'],
      customBots: selectGroundPool(6),
      initialSpaa: { teamA: 2, teamB: 4 },
    });
    const bots = customBotsOf(battleMissionSettings(plan, {}));
    assert.deepEqual(findParam(bots, 'wtoAirDefCountA')?.value, { type: 'string', value: '2' });
    assert.deepEqual(findParam(bots, 'wtoAirDefCountB')?.value, { type: 'string', value: '4' });
    assert.deepEqual(findParam(bots, 'wtoAirDefNamesA')?.value, { type: 'string', value: 'us_spaa' });
    assert.deepEqual(findParam(bots, 'wtoAirDefNamesB')?.value, { type: 'string', value: 'de_spaa' });
    assert.deepEqual(findParam(bots, 'wtoAirDefTicketCost')?.value, { type: 'string', value: '0' });
    // Bots field no SPAA, whichever pool the plan was given: nothing for the native opening quota
    // and last-respawn selector to force.
    assert.deepEqual(findParam(bots, 'wtoBotSpaa')?.value, { type: 'string', value: '' });
    assert.deepEqual(entryNames(findBlock(bots, 'allowedTanks')), ['us_light', 'de_heavy', 'us_medium']);
    assert.equal(findParam(bots, 'wtoAmmo_de_spaa'), undefined);
    for (const name of ['wtoInitialSpaaA', 'wtoInitialSpaaB', 'wtoInitialSpaaNamesA', 'wtoInitialSpaaNamesB']) {
      assert.equal(findParam(bots, name), undefined, name);
    }
  });

  it('keeps the bot pools of other battles as they were, without an air-defence plan', () => {
    const bots = customBotsOf(battleMissionSettings(basePlan({ customBots: selectGroundPool(6) }), {}));
    assert.deepEqual(entryNames(findBlock(bots, 'allowedTanks')), ['us_light', 'de_heavy', 'us_medium', 'de_spaa', 'us_spaa']);
    assert.deepEqual(findParam(bots, 'wtoBotSpaa')?.value, { type: 'string', value: 'de_spaa;us_spaa' });
    for (const name of [
      'wtoInitialSpaaA', 'wtoInitialSpaaB', 'wtoInitialSpaaNamesA', 'wtoInitialSpaaNamesB',
      'wtoAirDefCountA', 'wtoAirDefCountB', 'wtoAirDefNamesA', 'wtoAirDefNamesB', 'wtoAirDefTicketCost',
    ]) {
      assert.equal(findParam(bots, name), undefined, name);
    }
  });

  it('keeps counts and writes an empty list when a team has no air-defence candidate', () => {
    const plan = basePlan({
      mission: { name: 'test_mission', path: 'test_mission.blk', missionParams: [], difficultyParams: {}, groundMode: 'dom' },
      countriesAllies: ['usa'],
      countriesAxis: ['germany'],
      customBots: selectGroundPool(4),
      initialSpaa: { teamA: 2, teamB: 3 },
    });
    const bots = customBotsOf(battleMissionSettings(plan, {}));
    assert.deepEqual(findParam(bots, 'wtoAirDefNamesA')?.value, { type: 'string', value: '' });
    assert.deepEqual(findParam(bots, 'wtoAirDefNamesB')?.value, { type: 'string', value: 'de_spaa' });
    assert.deepEqual(findParam(bots, 'wtoAirDefCountA')?.value, { type: 'string', value: '2' });
    assert.deepEqual(findParam(bots, 'wtoAirDefCountB')?.value, { type: 'string', value: '3' });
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
    // Deterministic picker that leaves Fisher-Yates swaps in place (j = i): original pool order.
    const bots = customBotsOf(battleMissionSettings(plan, {}, (max) => max - 1));
    assert.deepEqual(findParam(bots, 'wtoAirDefNamesA')?.value, { type: 'string', value: 'us_future_sam_fcs;us_spaa' });
    assert.deepEqual(findParam(bots, 'wtoAirDefNamesB')?.value, { type: 'string', value: 'de_future_sam_fcs;de_spaa' });
    assert.deepEqual(findParam(bots, 'wtoAirDefCountA')?.value, { type: 'string', value: '3' });
    assert.deepEqual(findParam(bots, 'wtoAirDefCountB')?.value, { type: 'string', value: '3' });
    assert.deepEqual(entryNames(findBlock(bots, 'allowedTanks')), ['us_light', 'de_heavy', 'us_medium']);
  });

  it('shuffles each country air-defence candidates independently per battle, several split systems included', () => {
    const pool = selectCustomBots(splitVehicles, {
      difficulty: 'realistic',
      requiredClass: 'tank',
      allowedClasses: ['tank', 'aircraft'],
      countries: ['usa', 'germany'],
      centerMrank: 6,
      minMrank: 4,
      maxMrank: 8,
      limitPerType: 12,
    }, undefined, weights, loadouts, new Set(), true, true);
    // This is the real Ground Realistic shape: bots' allowed tank pool carries no SPAA at all,
    // while the script candidates still keep their countries through the parallel spaaPool.
    assert.deepEqual(pool.tanks.map((entry) => entry.name), ['us_light', 'de_heavy', 'us_medium']);
    assert.deepEqual(pool.spaaPool.map((entry) => `${entry.country}:${entry.name}`), ['usa:us_future_sam_fcs', 'germany:de_future_sam_fcs', 'germany:de_spaa', 'usa:us_spaa']);
    const plan = basePlan({
      mission: { name: 'test_mission', path: 'test_mission.blk', missionParams: [], difficultyParams: {}, groundMode: 'dom' },
      countriesAllies: ['usa'],
      countriesAxis: ['germany'],
      customBots: pool,
      initialSpaa: { teamA: 3, teamB: 3 },
    });
    // pick() = 0 swaps every pair, reversing each two-entry country list: USA offers its single
    // before its split-SAM FCS and Germany the same, while countries stay in their own lists.
    const bots = customBotsOf(battleMissionSettings(plan, {}, () => 0));
    assert.deepEqual(findParam(bots, 'wtoAirDefNamesA')?.value, { type: 'string', value: 'us_spaa;us_future_sam_fcs' });
    assert.deepEqual(findParam(bots, 'wtoAirDefNamesB')?.value, { type: 'string', value: 'de_spaa;de_future_sam_fcs' });
    assert.deepEqual(entryNames(findBlock(bots, 'allowedTanks')), ['us_light', 'de_heavy', 'us_medium']);
    // A no-op picker keeps the pool order; only the order inside a country changes between battles.
    const unchanged = customBotsOf(battleMissionSettings(plan, {}, (max) => max - 1));
    assert.deepEqual(findParam(unchanged, 'wtoAirDefNamesA')?.value, { type: 'string', value: 'us_future_sam_fcs;us_spaa' });
    assert.deepEqual(findParam(unchanged, 'wtoAirDefNamesB')?.value, { type: 'string', value: 'de_future_sam_fcs;de_spaa' });
  });

  it('emits non-empty names for both teams from a production-shaped script air-defence pool', () => {
    const pool = selectScriptAirDefencePool(coalitionVehicles, ['usa', 'britain', 'germany', 'ussr']);
    // Production shape: bots carry no SPAA, the script candidates keep their countries.
    assert.equal(pool.tanks.some((entry) => pool.spaaTanks.includes(entry.name)), false);
    assert.ok(pool.spaaTanks.length >= 8);
    assert.equal(pool.spaaPool.length, pool.spaaTanks.length);
    assert.ok(pool.spaaPool.every((entry) => entry.country !== '' && !entry.country.startsWith('country_')));
    const plan = basePlan({
      mission: { name: 'test_mission', path: 'test_mission.blk', missionParams: [], difficultyParams: {}, groundMode: 'dom' },
      countriesAllies: ['usa', 'britain'],
      countriesAxis: ['germany', 'ussr'],
      customBots: pool,
      initialSpaa: { teamA: 3, teamB: 4 },
    });
    const bots = customBotsOf(battleMissionSettings(plan, {}, (max) => max - 1));
    const namesA = airDefNames(bots, 'A');
    const namesB = airDefNames(bots, 'B');
    assert.ok(namesA.length > 0, 'team A air-defence names must not be empty');
    assert.ok(namesB.length > 0, 'team B air-defence names must not be empty');
    // Every candidate is offered to exactly one team; the country lookup drops none of them.
    assert.deepEqual([...namesA, ...namesB].sort(), [...pool.spaaTanks].sort());
    const countryOf = new Map(pool.spaaPool.map((entry) => [entry.name, entry.country] as const));
    assert.ok(namesA.every((name) => ['usa', 'britain'].includes(countryOf.get(name)!)));
    assert.ok(namesB.every((name) => ['germany', 'ussr'].includes(countryOf.get(name)!)));
    const allowed = entryNames(findBlock(bots, 'allowedTanks'));
    assert.ok(allowed.length > 0);
    assert.ok(allowed.every((name) => !pool.spaaTanks.includes(name)));
    assert.deepEqual(findParam(bots, 'wtoBotSpaa')?.value, { type: 'string', value: '' });
  });

  it('offers every candidate once per battle and reorders each country between battles', () => {
    const pool = selectScriptAirDefencePool(shuffleVehicles, ['usa', 'germany']);
    const plan = basePlan({
      mission: { name: 'test_mission', path: 'test_mission.blk', missionParams: [], difficultyParams: {}, groundMode: 'dom' },
      countriesAllies: ['usa'],
      countriesAxis: ['germany'],
      customBots: pool,
      initialSpaa: { teamA: 4, teamB: 2 },
    });
    const expectedA = ['us_aa_1', 'us_aa_2', 'us_aa_3', 'us_sam_a_fcs', 'us_sam_b_fcs'];
    const expectedB = ['de_aa_1', 'de_aa_2'];
    const orders = new Set<string>();
    const splitOrders = new Set<string>();
    const pick = seededPick(0x5eed);
    for (let battle = 0; battle < 80; battle++) {
      const bots = customBotsOf(battleMissionSettings(plan, {}, pick));
      const namesA = airDefNames(bots, 'A');
      const namesB = airDefNames(bots, 'B');
      assert.deepEqual([...namesA].sort(), [...expectedA].sort());
      assert.deepEqual([...namesB].sort(), [...expectedB].sort());
      orders.add(namesA.join(';'));
      splitOrders.add(namesA.filter((name) => name.endsWith('_fcs')).join(';'));
    }
    assert.ok(orders.size >= 6, `expected shuffled country orders, saw ${orders.size}`);
    assert.equal(splitOrders.size, 2, 'both split systems of USA must appear in varying order');
  });

  it('never borrows another team candidates when one side has no air-defence candidate', () => {
    const pool = selectScriptAirDefencePool(coalitionVehicles, ['usa', 'britain', 'germany', 'ussr']);
    const plan = basePlan({
      mission: { name: 'test_mission', path: 'test_mission.blk', missionParams: [], difficultyParams: {}, groundMode: 'dom' },
      countriesAllies: ['france'],
      countriesAxis: ['usa'],
      customBots: pool,
      initialSpaa: { teamA: 2, teamB: 2 },
    });
    const bots = customBotsOf(battleMissionSettings(plan, {}, (max) => max - 1));
    assert.deepEqual(airDefNames(bots, 'A'), []);
    assert.deepEqual(airDefNames(bots, 'B').sort(), ['us_future_sam_fcs', 'us_spaa']);
    assert.deepEqual(findParam(bots, 'wtoAirDefCountA')?.value, { type: 'string', value: '2' });
    assert.deepEqual(findParam(bots, 'wtoAirDefCountB')?.value, { type: 'string', value: '2' });
  });

  it('keeps real-catalogue top-tier air-defence names non-empty (skipped without extracted data)', (t) => {
    const cataloguePath = join(dirname(fileURLToPath(import.meta.url)), '../../../../../../runtime/data/cache/datasets/vehicle-catalogue.json');
    if (!existsSync(cataloguePath)) {
      t.skip('extracted vehicle-catalogue.json not available');
      return;
    }
    const raw = JSON.parse(readFileSync(cataloguePath, 'utf8')) as { data?: CatalogueVehicle[] };
    const catalogue = Array.isArray(raw.data) ? raw.data : [];
    const pool = selectCustomBots(catalogue, {
      difficulty: 'realistic',
      requiredClass: 'tank',
      allowedClasses: ['tank', 'aircraft'],
      countries: ['usa', 'germany', 'britain', 'ussr'],
      centerMrank: 39,
      minMrank: 36,
      maxMrank: 42,
      limitPerType: 80,
    }, undefined, weights, undefined, new Set(), true, true);
    assert.ok(pool.spaaTanks.length > 0);
    assert.equal(pool.spaaPool.length, pool.spaaTanks.length);
    assert.equal(pool.tanks.some((entry) => pool.spaaTanks.includes(entry.name)), false);
    const modernNames = new Set(catalogue
      .filter((v) => v.unitClass === 'exp_SPAA' && vehicleMrank(v, 'realistic', 'tank') >= MODERN_AIR_DEFENCE_MIN_MRANK)
      .map((v) => v.name));
    assert.ok(pool.spaaTanks.every((name) => modernNames.has(name)), 'top-tier pool must only contain modern SPAA');
    assert.ok(pool.spaaTanks.includes('ussr_buk_m3_fcs'), 'mrank-35 modern battery below the window must be offered');
    assert.ok(pool.spaaTanks.includes('ussr_pantsyr_s1'), 'mrank-34 modern single below the window must be offered');
    assert.equal(pool.spaaTanks.includes('us_adats_bradley'), false, 'Cold War ADATS must stay out');
    assert.equal(pool.spaaTanks.includes('uk_adats_m113a3'), false, 'Cold War ADATS must stay out');
    const plan = basePlan({
      mission: { name: 'test_mission', path: 'test_mission.blk', missionParams: [], difficultyParams: {}, groundMode: 'dom' },
      countriesAllies: ['usa', 'britain'],
      countriesAxis: ['germany', 'ussr'],
      customBots: pool,
      initialSpaa: { teamA: 4, teamB: 4 },
    });
    const bots = customBotsOf(battleMissionSettings(plan, {}, (max) => max - 1));
    const namesA = airDefNames(bots, 'A');
    const namesB = airDefNames(bots, 'B');
    assert.ok(namesA.length > 0, 'real-catalogue top-tier USA/UK candidates must not be empty');
    assert.ok(namesB.length > 0, 'real-catalogue top-tier Germany/USSR candidates must not be empty');
    assert.deepEqual([...namesA, ...namesB].sort(), [...pool.spaaTanks].sort());
  });
});

describe('top-tier modern air defence', () => {
  const topTierQuery = {
    difficulty: 'realistic',
    requiredClass: 'tank',
    allowedClasses: ['tank', 'aircraft'],
    countries: ['ussr', 'japan', 'france', 'china', 'sweden', 'israel'],
    centerMrank: 39,
    minMrank: 36,
    maxMrank: 42,
    limitPerType: 80,
  } as const;

  it('fields only modern SPAA below the narrow window and excludes Cold War vehicles', () => {
    const pool = selectCustomBots(topTierVehicles, topTierQuery, undefined, weights, loadouts, new Set(), true, true);
    const names = pool.spaaTanks;
    assert.ok(names.includes('ussr_buk_m3_fcs'), 'modern mrank-35 battery below the window');
    assert.ok(names.includes('ussr_pantsyr_s1'), 'modern mrank-34 single below the window');
    assert.ok(names.includes('jp_type_03_chusam_fcs'));
    assert.ok(names.includes('fr_crotale_ng'));
    for (const excluded of ['ussr_zprk_2s6', 'jp_type_81_tansam_fcs', 'cn_pgz_09', 'sw_lvkv_90c', 'il_tor_m1']) {
      assert.equal(names.includes(excluded), false, `${excluded} must stay out of the top-tier pool`);
    }
    for (const launcher of ['ussr_buk_m3_launcher', 'jp_type_03_chusam_launcher', 'jp_type_81_tansam_launcher', 'fr_samp_t_launcher', 'sw_nasams_launcher']) {
      assert.equal(names.includes(launcher), false, launcher);
    }
    assert.equal(pool.tanks.some((entry) => names.includes(entry.name)), false);

    const plan = basePlan({
      mission: { name: 'test_mission', path: 'test_mission.blk', missionParams: [], difficultyParams: {}, groundMode: 'dom' },
      countriesAllies: ['ussr', 'japan', 'france'],
      countriesAxis: ['china', 'sweden', 'israel'],
      customBots: pool,
      initialSpaa: { teamA: 4, teamB: 3 },
    });
    const bots = customBotsOf(battleMissionSettings(plan, {}, (max) => max - 1));
    assert.deepEqual(airDefNames(bots, 'A').sort(), [
      'fr_crotale_ng', 'fr_samp_t_fcs', 'jp_type_03_chusam_fcs',
      'ussr_buk_m3_fcs', 'ussr_pantsyr_s1', 'ussr_pantsyr_sm_sv',
    ]);
    assert.deepEqual(airDefNames(bots, 'B').sort(), [
      'cn_fk_2000', 'cn_hq_11', 'il_spyder_aio', 'sw_crotale_ng', 'sw_nasams_fcs',
    ]);
    assert.deepEqual(findParam(bots, 'wtoAirDefCountA')?.value, { type: 'string', value: '4' });
    assert.deepEqual(findParam(bots, 'wtoAirDefCountB')?.value, { type: 'string', value: '3' });
  });

  it('leaves sub-top-tier battles on the normal windowed pool', () => {
    const midTier = selectCustomBots(topTierVehicles, {
      ...topTierQuery,
      countries: ['ussr'],
      centerMrank: 34,
      minMrank: 31,
      maxMrank: 37,
    }, undefined, weights, loadouts, new Set(), true, true);
    assert.ok(midTier.spaaTanks.includes('ussr_zprk_2s6'), 'sub-top-tier keeps the ordinary in-window pool');
    assert.ok(midTier.spaaTanks.includes('ussr_pantsyr_s1'));
  });

  it('replaces one battery-less enemy country for a battery-capable one, never a player-team country', () => {
    const mixed: CoalitionPairing = {
      playerTeam: 2,
      countryAllies: 'china',
      countryAxis: 'china',
      countriesAllies: ['china', 'israel'],
      countriesAxis: ['china', 'sweden'],
      symmetricTeams: false,
    };
    let maxSeen = -1;
    const repaired = ensureEnemyModernAirDefenceCountry(mixed, topTierVehicles, 'realistic', 'tank', 'china', (max) => {
      maxSeen = max;
      return 1;
    });
    assert.equal(maxSeen, 3, 'choices are france, japan, ussr');
    // china is the player's own country in both teams; israel (index 1) is the enemy slot replaced.
    assert.deepEqual(repaired.countriesAllies, ['china', 'japan']);
    assert.equal(repaired.countryAllies, 'china');
    assert.deepEqual(repaired.countriesAxis, ['china', 'sweden']);
    assert.equal(repaired.symmetricTeams, false);

    const enemyAxis: CoalitionPairing = {
      playerTeam: 1,
      countryAllies: 'japan',
      countryAxis: 'israel',
      countriesAllies: ['japan', 'ussr'],
      countriesAxis: ['israel', 'china'],
      symmetricTeams: false,
    };
    let axisMax = -1;
    const repairedAxis = ensureEnemyModernAirDefenceCountry(enemyAxis, topTierVehicles, 'realistic', 'tank', 'japan', (max) => {
      axisMax = max;
      return 0;
    });
    assert.equal(axisMax, 2, 'france and sweden are battery countries outside both teams');
    assert.deepEqual(repairedAxis.countriesAxis, ['france', 'china']);
    assert.equal(repairedAxis.countryAxis, 'france');
    assert.deepEqual(repairedAxis.countriesAllies, ['japan', 'ussr']);
  });

  it('leaves the enemy coalition untouched when it already has a battery-capable country', () => {
    const alreadyCapable: CoalitionPairing = {
      playerTeam: 2,
      countryAllies: 'ussr',
      countryAxis: 'china',
      countriesAllies: ['ussr', 'china'],
      countriesAxis: ['china'],
      symmetricTeams: false,
    };
    let picks = 0;
    assert.equal(
      ensureEnemyModernAirDefenceCountry(alreadyCapable, topTierVehicles, 'realistic', 'tank', 'china', () => {
        picks++;
        return 0;
      }),
      alreadyCapable,
    );
    assert.equal(picks, 0, 'a battery-capable enemy returns before picking a replacement');
  });
});

describe('script-deployed air defence pool', () => {
  const query = {
    difficulty: 'realistic',
    requiredClass: 'tank',
    allowedClasses: ['tank', 'aircraft'],
    countries: ['usa', 'germany'],
    centerMrank: 6,
    minMrank: 4,
    maxMrank: 8,
  } as const;

  it('gives bots no SPAA and lists the same candidates the bots used to draw from', () => {
    const legacy = selectCustomBots(vehicles, { ...query, limitPerType: 6 }, undefined, weights, loadouts, new Set());
    const script = selectCustomBots(vehicles, { ...query, limitPerType: 6 }, undefined, weights, loadouts, new Set(), true, true);
    assert.deepEqual(script.tanks.map((entry) => entry.name), ['us_light', 'de_heavy', 'us_medium']);
    for (const entry of script.tanks) {
      assert.notEqual(entry.name, 'us_spaa');
      assert.notEqual(entry.name, 'de_spaa');
    }
    assert.deepEqual(script.spaaTanks, legacy.spaaTanks);
  });

  it('keeps split-SAM radar vehicles as air-defence candidates, never as bots', () => {
    const script = selectCustomBots(splitVehicles, { ...query, limitPerType: 12 }, undefined, weights, loadouts, new Set(), true, true);
    const names = script.tanks.map((entry) => entry.name);
    assert.ok(!names.includes('us_future_sam_fcs'));
    assert.ok(!names.includes('de_future_sam_fcs'));
    assert.deepEqual(script.spaaTanks, ['us_future_sam_fcs', 'de_future_sam_fcs', 'de_spaa', 'us_spaa']);
    // With split-SAM AI off the radar vehicles and their launchers stay out of both lists.
    const noSplit = selectCustomBots(splitVehicles, { ...query, limitPerType: 12 }, undefined, weights, loadouts, new Set(), false, true);
    assert.deepEqual(noSplit.spaaTanks, ['de_spaa', 'us_spaa']);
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
