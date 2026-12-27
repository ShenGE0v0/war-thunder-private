import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { findBlock, findParam, type BlkBlock } from '@wto/blk';
import type { CatalogueVehicle } from '../game-data/datasets/vehicle-catalogue.ts';
import type { FlightModelPreset } from '../game-data/datasets/flight-model-presets.ts';
import type { BattleLaunchPlan } from './battle-matchmaker.ts';
import { battleMissionSettings } from './battle-mission-settings.ts';
import {
  selectGroundInterceptorLoadouts,
  selectGroundSeadLoadouts,
  type GroundInterceptorLoadout,
  type GroundSeadLoadout,
} from './bot-aircraft-loadouts.ts';
import {
  encodeGroundInterceptorEntries,
  selectGroundInterceptors,
  selectGroundSead,
} from './ground-interceptors.ts';

function vehicle(name: string, country: string, unitClass: string, mrank: number, extra: Partial<CatalogueVehicle> = {}): CatalogueVehicle {
  return {
    name,
    country: `country_${country}`,
    unitClass,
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
    economicRank: mrank,
    economicRankArcade: mrank,
    economicRankHistorical: mrank,
    economicRankSimulation: mrank,
    economicRankTankHistorical: mrank,
    economicRankTankSimulation: mrank,
    ...extra,
  } as CatalogueVehicle;
}

function interceptorLoadout(preset: string, twoPlusTwo: boolean, active: number, ir: number, modifications: string[] = []): GroundInterceptorLoadout {
  return {
    loadout: { preset, modifications },
    aamActiveRadar: active,
    aamInfrared: ir,
    twoPlusTwo,
  };
}

function preset(
  name: string,
  active: number,
  ir: number,
  groundStores = false,
  requires: string[] = [],
  strike: Partial<Pick<FlightModelPreset, 'armCount' | 'atgmCount' | 'guidedBombCount' | 'rocketCount' | 'bombCount'>> = {},
): FlightModelPreset {
  const armCount = strike.armCount ?? 0;
  const atgmCount = strike.atgmCount ?? 0;
  const guidedBombCount = strike.guidedBombCount ?? 0;
  const rocketCount = strike.rocketCount ?? 0;
  const bombCount = strike.bombCount ?? 0;
  const triggers: string[] = [];
  if (active + ir > 0) triggers.push('aam');
  if (armCount + atgmCount > 0) triggers.push('atgm');
  if (guidedBombCount > 0) triggers.push('guided bombs');
  if (rocketCount > 0) triggers.push('rockets');
  if (bombCount > 0) triggers.push('bombs');
  return {
    name,
    auxiliary: false,
    triggers,
    requires,
    aamActiveRadar: active,
    aamInfrared: ir,
    armCount,
    atgmCount,
    guidedBombCount,
    rocketCount,
    bombCount,
    groundStores: groundStores || armCount + atgmCount + guidedBombCount + rocketCount + bombCount > 0,
  };
}

function customBotsOf(settings: BlkBlock): BlkBlock {
  const customRules = findBlock(settings, 'customRules');
  const bots = customRules && findBlock(customRules, 'customBots');
  if (!bots) throw new Error('missing customBots');
  return bots;
}

function basePlan(
  groundInterceptors?: BattleLaunchPlan['groundInterceptors'],
  groundSead?: BattleLaunchPlan['groundSead'],
  airMapBounds?: BattleLaunchPlan['airMapBounds'],
): BattleLaunchPlan {
  return {
    sessionId: 'interceptor-test',
    modeId: 4,
    modeName: 'tank_event_in_random_battles_historical',
    economicName: 'test',
    missionName: 'test_mission',
    mission: { name: 'test_mission', path: 'test_mission.blk', groundMode: 'dom', missionParams: [], difficultyParams: {} },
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
    minMrank: 9,
    maxMrank: 11,
    maxPlayers: 16,
    maxBots: 15,
    allowSpares: true,
    tankBotRespawns: 4,
    airBotRespawns: 2,
    useTankBots: true,
    useShipBots: false,
    useSpawnScore: false,
    customBots: {
      tanks: [],
      spaaTanks: [],
      spaaPool: [],
      aircrafts: [{ name: 'existing_allowed_plane', country: 'usa', weight: 1 }],
      ships: [],
    },
    extraBattleSlots: [],
    ...(groundInterceptors ? { groundInterceptors } : {}),
    ...(groundSead ? { groundSead } : {}),
    ...(airMapBounds ? { airMapBounds } : {}),
  } as unknown as BattleLaunchPlan;
}

describe('ground interceptor loadout selection', () => {
  const equipment = { weapon: () => undefined, modification: () => undefined } as unknown as Parameters<typeof selectGroundInterceptorLoadouts>[2];

  it('prefers the WTO mixed ARH+IR preset with no missile cap and ignores ground-store presets', () => {
    const modern = vehicle('modern_fighter', 'usa', 'exp_fighter', 39);
    const models = {
      modern_fighter: [
        preset('gun_default', 0, 0),
        preset('four_ir', 0, 4, false, ['ir4']),
        preset('six_arh', 6, 0, false, ['arh6']),
        preset('two_plus_two_with_bomb', 2, 2, true),
        preset('exact_two_plus_two', 2, 2, false, ['arh', 'ir']),
        preset('twelve_arh_two_ir', 12, 2, false, ['arh12', 'ir2']),
        preset('modern_fighter_wto_top_mix', 12, 2, false, ['arh12', 'ir2']),
      ],
    };
    const selected = selectGroundInterceptorLoadouts([modern], models, equipment).get('modern_fighter');
    assert.deepEqual(selected?.loadout, { preset: 'modern_fighter_wto_top_mix', modifications: ['arh12', 'ir2'] });
    assert.equal(selected?.twoPlusTwo, false);
    assert.equal(selected?.aamActiveRadar, 12);
    assert.equal(selected?.aamInfrared, 2);
  });

  it('without a mixed preset picks the clean preset carrying the most air-to-air missiles', () => {
    const modern = vehicle('modern_fighter', 'usa', 'exp_fighter', 39);
    const models = {
      modern_fighter: [
        preset('gun_default', 0, 0),
        preset('four_ir', 0, 4, false, ['ir4']),
        preset('six_arh', 6, 0, false, ['arh6']),
        preset('two_plus_two_with_bomb', 2, 2, true),
      ],
    };
    const selected = selectGroundInterceptorLoadouts([modern], models, equipment).get('modern_fighter');
    assert.deepEqual(selected?.loadout, { preset: 'six_arh', modifications: ['arh6'] });
    assert.equal(selected?.aamActiveRadar, 6);
    assert.equal(selected?.aamInfrared, 0);
  });

  it('keeps the best clean preset for older fighters and the gun-only default for props', () => {
    const oldJet = vehicle('old_jet', 'usa', 'exp_fighter', 23);
    const prop = vehicle('old_prop', 'usa', 'exp_fighter', 10);
    const models = {
      old_jet: [preset('four_ir', 0, 4), preset('two_ir', 0, 2), preset('four_ir_with_bombs', 0, 4, true)],
      old_prop: [preset('prop_default', 0, 0), preset('prop_bombs', 0, 0, true)],
    };
    const loadouts = selectGroundInterceptorLoadouts([oldJet, prop], models, equipment);
    assert.deepEqual(loadouts.get('old_jet')?.loadout, { preset: 'four_ir', modifications: [] });
    assert.equal(loadouts.get('old_jet')?.aamInfrared, 4);
    assert.equal(loadouts.get('old_jet')?.twoPlusTwo, false);
    assert.deepEqual(loadouts.get('old_prop')?.loadout, { preset: 'prop_default', modifications: [] });
    assert.equal(loadouts.get('old_prop')?.aamActiveRadar, 0);
    assert.equal(loadouts.get('old_prop')?.aamInfrared, 0);
  });

  it('only builds ground-interceptor loadouts for regular fighters', () => {
    const fighter = vehicle('fighter', 'usa', 'exp_fighter', 39);
    const bomber = vehicle('bomber', 'usa', 'exp_bomber', 39);
    const models = {
      fighter: [preset('fighter_two_plus_two', 2, 2)],
      bomber: [preset('bomber_two_plus_two', 2, 2)],
    };
    const loadouts = selectGroundInterceptorLoadouts([fighter, bomber], models, equipment);
    assert.deepEqual([...loadouts.keys()], ['fighter']);
  });
});

describe('ground interceptor candidate pool', () => {
  const loadouts = new Map<string, GroundInterceptorLoadout>([
    ['us_exact_1', interceptorLoadout('us_exact_1_2p2', true, 2, 2, ['arh', 'ir'])],
    ['us_exact_2', interceptorLoadout('us_exact_2_2p2', true, 2, 2)],
    ['us_ir_only', interceptorLoadout('us_ir_only_2ir', false, 0, 2)],
    ['de_exact', interceptorLoadout('de_exact_2p2', true, 2, 2)],
    ['fr_exact', interceptorLoadout('fr_exact_2p2', true, 2, 2)],
    ['us_premium_exact', interceptorLoadout('us_premium_2p2', true, 2, 2)],
  ]);
  const vehicles = [
    vehicle('us_exact_1', 'usa', 'exp_fighter', 11),
    vehicle('us_exact_2', 'usa', 'exp_fighter', 11),
    vehicle('de_exact', 'germany', 'exp_fighter', 11),
    vehicle('fr_exact', 'france', 'exp_fighter', 11),
    vehicle('us_ir_only', 'usa', 'exp_fighter', 10),
    vehicle('us_premium_exact', 'usa', 'exp_fighter', 11, { premiumPack: true }),
    vehicle('us_bomber_exact', 'usa', 'exp_bomber', 11),
  ];

  it('picks each country\'s top-ranked fighters in the room window, shuffles per country without loss/duplication, and attaches loadout', () => {
    const noSwap = (max: number) => max - 1;
    const plan = selectGroundInterceptors(vehicles, {
      difficulty: 'realistic', requiredClass: 'tank', countries: ['usa', 'germany'],
      centerMrank: 10, minMrank: 8, maxMrank: 12, limitPerType: 20,
    }, loadouts, noSwap);
    assert.deepEqual(plan.entries.map((entry) => entry.name), ['us_exact_1', 'de_exact', 'us_exact_2']);
    assert.deepEqual(plan.entries.map((entry) => entry.country), ['usa', 'germany', 'usa']);
    assert.equal(plan.entries[0]?.weight, 1);
    assert.deepEqual(plan.entries[0]?.aircraftLoadout, { preset: 'us_exact_1_2p2', modifications: ['arh', 'ir'] });
    assert.equal(encodeGroundInterceptorEntries(plan.entries),
      'us_exact_1|us_exact_1_2p2|arh,ir;de_exact|de_exact_2p2|;us_exact_2|us_exact_2_2p2|');
    assert.ok(!plan.entries.some((entry) => entry.name === 'us_ir_only'), 'lower-ranked fighter must not join a nation with a top-ranked fighter in the window');

    const reverse = () => 0;
    const shuffled = selectGroundInterceptors(vehicles, {
      difficulty: 'realistic', requiredClass: 'tank', countries: ['usa', 'germany'],
      centerMrank: 10, minMrank: 8, maxMrank: 12, limitPerType: 20,
    }, loadouts, reverse);
    assert.deepEqual(shuffled.entries.map((entry) => entry.name), ['us_exact_2', 'de_exact', 'us_exact_1']);
    assert.equal(new Set(shuffled.entries.map((entry) => entry.name)).size, shuffled.entries.length);
  });

  it('uses the best available clean fighter when the era has no mixed preset', () => {
    const old = [vehicle('us_ir_only', 'usa', 'exp_fighter', 10)];
    const plan = selectGroundInterceptors(old, {
      difficulty: 'realistic', requiredClass: 'tank', countries: ['usa'],
      centerMrank: 10, minMrank: 8, maxMrank: 12, limitPerType: 20,
    }, loadouts, (max) => max - 1);
    assert.deepEqual(plan.entries.map((entry) => entry.name), ['us_ir_only']);
    assert.deepEqual(plan.entries[0]?.aircraftLoadout, { preset: 'us_ir_only_2ir', modifications: [] });
  });

  it('prefers the closest fighter when no enemy fighter falls in the room window', () => {
    const distant = [vehicle('us_exact_1', 'usa', 'exp_fighter', 1), vehicle('us_exact_2', 'usa', 'exp_fighter', 15)];
    const plan = selectGroundInterceptors(distant, {
      difficulty: 'realistic', requiredClass: 'tank', countries: ['usa'],
      centerMrank: 10, minMrank: 8, maxMrank: 12, limitPerType: 20,
    }, loadouts, (max) => max - 1);
    assert.deepEqual(plan.entries.map((entry) => entry.name), ['us_exact_2', 'us_exact_1']);
  });
});

describe('ground interceptor mission settings', () => {
  it('serializes dual-team interceptor plans in customBots only, never in allowedAircrafts', () => {
    const teamA = [{
      name: 'us_exact_1', country: 'usa', weight: 1,
      aircraftLoadout: { preset: 'us_exact_1_2p2', modifications: ['arh', 'ir'] },
    }];
    const teamB = [{
      name: 'de_exact', country: 'germany', weight: 1,
      aircraftLoadout: { preset: 'de_exact_2p2', modifications: ['ir'] },
    }];
    const bots = customBotsOf(battleMissionSettings(basePlan({
      teamA: { entries: teamA },
      teamB: { entries: teamB },
    }), {}));
    assert.deepEqual(findParam(bots, 'wtoInterceptCountA')?.value, { type: 'string', value: '1' });
    assert.deepEqual(findParam(bots, 'wtoInterceptEntriesA')?.value, {
      type: 'string', value: 'us_exact_1|us_exact_1_2p2|arh,ir',
    });
    assert.deepEqual(findParam(bots, 'wtoInterceptCountB')?.value, { type: 'string', value: '1' });
    assert.deepEqual(findParam(bots, 'wtoInterceptEntriesB')?.value, {
      type: 'string', value: 'de_exact|de_exact_2p2|ir',
    });
    // Back-compat single-side enemy fields mirror teamB when playerTeam === 1.
    assert.deepEqual(findParam(bots, 'wtoInterceptCount')?.value, { type: 'string', value: '1' });
    assert.deepEqual(findParam(bots, 'wtoInterceptEntries')?.value, {
      type: 'string', value: 'de_exact|de_exact_2p2|ir',
    });
    const allowed = findBlock(bots, 'allowedAircrafts');
    assert.deepEqual((allowed?.blocks ?? []).map((child) => findParam(child, 'name')?.value), [
      { type: 'string', value: 'existing_allowed_plane' },
    ]);
  });

  it('forwards the playable level rectangle as customBots.wtoAirBounds when present', () => {
    const bots = customBotsOf(battleMissionSettings(basePlan(undefined, undefined, {
      minX: -16384, maxX: 16384, minZ: -16384, maxZ: 16384,
    }), {}));
    assert.deepEqual(findParam(bots, 'wtoAirBounds')?.value, {
      type: 'string', value: '-16384|16384|-16384|16384',
    });
    const noBounds = customBotsOf(battleMissionSettings(basePlan(), {}));
    assert.equal(findParam(noBounds, 'wtoAirBounds'), undefined);
  });

  it('omits interceptor fields when no plan exists', () => {
    const bots = customBotsOf(battleMissionSettings(basePlan(), {}));
    assert.equal(findParam(bots, 'wtoInterceptCountA'), undefined);
    assert.equal(findParam(bots, 'wtoInterceptEntriesA'), undefined);
    assert.equal(findParam(bots, 'wtoInterceptCountB'), undefined);
    assert.equal(findParam(bots, 'wtoInterceptEntriesB'), undefined);
    assert.equal(findParam(bots, 'wtoInterceptCount'), undefined);
    assert.equal(findParam(bots, 'wtoInterceptEntries'), undefined);
    assert.equal(findParam(bots, 'wtoSeadCountA'), undefined);
    assert.equal(findParam(bots, 'wtoSeadEntriesA'), undefined);
    assert.equal(findParam(bots, 'wtoSeadCountB'), undefined);
    assert.equal(findParam(bots, 'wtoSeadEntriesB'), undefined);
  });

  it('serializes dual-team SEAD plans in customBots only, never in allowedAircrafts', () => {
    const seadA = [{
      name: 'f_16c_block_50', country: 'usa', weight: 1,
      aircraftLoadout: { preset: 'f_16c_block_50_agm_88', modifications: ['agm_88'] },
    }];
    const seadB = [{
      name: 'su_34', country: 'ussr', weight: 1,
      aircraftLoadout: { preset: 'su_34_kh_31pd', modifications: ['kh_31pd'] },
    }];
    const bots = customBotsOf(battleMissionSettings(basePlan(undefined, {
      teamA: { entries: seadA },
      teamB: { entries: seadB },
    }), {}));
    assert.deepEqual(findParam(bots, 'wtoSeadCountA')?.value, { type: 'string', value: '1' });
    assert.deepEqual(findParam(bots, 'wtoSeadEntriesA')?.value, {
      type: 'string', value: 'f_16c_block_50|f_16c_block_50_agm_88|agm_88',
    });
    assert.deepEqual(findParam(bots, 'wtoSeadCountB')?.value, { type: 'string', value: '1' });
    assert.deepEqual(findParam(bots, 'wtoSeadEntriesB')?.value, {
      type: 'string', value: 'su_34|su_34_kh_31pd|kh_31pd',
    });
    const allowed = findBlock(bots, 'allowedAircrafts');
    assert.deepEqual((allowed?.blocks ?? []).map((child) => findParam(child, 'name')?.value), [
      { type: 'string', value: 'existing_allowed_plane' },
    ]);
  });
});

describe('ground SEAD / strike loadout and pool selection', () => {
  const equipment = { weapon: () => undefined, modification: () => undefined } as unknown as Parameters<typeof selectGroundSeadLoadouts>[2];

  it('prefers real ARM presets (>= 2 ARMs, plus guided stores) over ATGMs and rockets/bombs', () => {
    const f16 = vehicle('f_16c_block_50', 'usa', 'exp_fighter', 39);
    const a10 = vehicle('a_10c', 'usa', 'exp_assault', 36);
    const oldProp = vehicle('p_47d', 'usa', 'exp_fighter', 12);
    const bomber = vehicle('b_29', 'usa', 'exp_bomber', 20);
    const models = {
      f_16c_block_50: [
        preset('clean_aam', 2, 2),
        preset('agm_65_only', 0, 0, true, ['mav'], { atgmCount: 6 }),
        preset('single_harm', 0, 0, true, ['harm1'], { armCount: 1, atgmCount: 2 }),
        preset('dual_harm_agm', 0, 0, true, ['harm2', 'mav'], { armCount: 2, atgmCount: 2 }),
        preset('dual_harm_only', 0, 0, true, ['harm2'], { armCount: 2 }),
      ],
      a_10c: [
        preset('rockets_only', 0, 0, true, [], { rocketCount: 14 }),
        preset('mavericks_gbu', 0, 0, true, ['mav'], { atgmCount: 6, guidedBombCount: 4 }),
      ],
      p_47d: [
        preset('clean', 0, 0),
        preset('hvar_bombs', 0, 0, true, [], { rocketCount: 10, bombCount: 2 }),
      ],
      b_29: [
        preset('heavy_bombs', 0, 0, true, [], { bombCount: 20 }),
      ],
    };
    const loadouts = selectGroundSeadLoadouts([f16, a10, oldProp, bomber], models, equipment);
    assert.deepEqual(loadouts.get('f_16c_block_50')?.loadout, { preset: 'dual_harm_agm', modifications: ['harm2', 'mav'] });
    assert.equal(loadouts.get('f_16c_block_50')?.armCount, 2);
    assert.deepEqual(loadouts.get('a_10c')?.loadout, { preset: 'mavericks_gbu', modifications: ['mav'] });
    assert.deepEqual(loadouts.get('p_47d')?.loadout, { preset: 'hvar_bombs', modifications: [] });
    assert.equal(loadouts.get('b_29'), undefined);
  });

  it('prioritizes ARM carriers ahead of guided assault planes and excludes premiums and non-guided fighters when ARMs exist', () => {
    const seadLoadout = (presetName: string, arm: number, atgm: number, gbu: number, rk = 0, bmb = 0, mods: string[] = []): GroundSeadLoadout => ({
      loadout: { preset: presetName, modifications: mods },
      armCount: arm,
      atgmCount: atgm,
      guidedBombCount: gbu,
      rocketCount: rk,
      bombCount: bmb,
    });
    const seadLoadouts = new Map<string, GroundSeadLoadout>([
      ['us_arm_fighter', seadLoadout('harm', 2, 0, 0, 0, 0, ['agm_88'])],
      ['us_agm_assault', seadLoadout('mav', 0, 6, 0)],
      ['us_agm_fighter', seadLoadout('f_mav', 0, 4, 0)],
      ['us_prem_arm', seadLoadout('prem_harm', 2, 0, 0)],
      ['su_arm_assault', seadLoadout('kh31', 2, 2, 0, 0, 0, ['kh_31pd'])],
    ]);
    const pool = [
      vehicle('us_arm_fighter', 'usa', 'exp_fighter', 38),
      vehicle('us_agm_assault', 'usa', 'exp_assault', 37),
      vehicle('us_agm_fighter', 'usa', 'exp_fighter', 38),
      vehicle('us_prem_arm', 'usa', 'exp_fighter', 38, { premiumPack: true }),
      vehicle('su_arm_assault', 'ussr', 'exp_assault', 38),
    ];
    const noSwap = (max: number) => max - 1;
    const plan = selectGroundSead(pool, {
      difficulty: 'realistic', requiredClass: 'tank', countries: ['usa', 'ussr'],
      centerMrank: 38, minMrank: 35, maxMrank: 41, limitPerType: 20,
    }, seadLoadouts, noSwap);
    // ARM carriers come first in round-robin, followed by guided exp_assault; non-ARM exp_fighter and premiums excluded.
    assert.deepEqual(plan.entries.map((e) => e.name), ['us_arm_fighter', 'su_arm_assault', 'us_agm_assault']);
  });
});
