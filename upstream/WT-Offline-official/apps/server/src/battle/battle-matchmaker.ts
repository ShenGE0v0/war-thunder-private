/**
 * Pure local-battle matchmaking rules (`match.enqueue`):
 * validates the chosen PvP mode and country, computes the player's lineup BR, selects a
 * two-sided multiplayer mission honoring banned/disliked map preferences, pairs AB/RB/SB
 * nation coalitions, builds the `customBots` pool and extra battle slots, and records a
 * `BattleSession`.
 */
import { randomInt } from 'node:crypto';
import type { BattleSpawnRulesData } from '../game-data/datasets/battle-spawn-rules.ts';
import type { MapAirBounds, MissionHeader } from '../game-data/datasets/multiplayer-missions.ts';
import type { CatalogueVehicle } from '../game-data/datasets/vehicle-catalogue.ts';
import type { GameModes, OfferedGameMode } from '../game-modes/game-modes.ts';
import { MISSION_DIFFICULTY, SINGLE_SPAWN, UNLIMITED_RESPAWNS, modeMaxRespawns } from '../game-modes/mode-definition.ts';
import { serverTimeNow, serverTimeToUnixSeconds } from '../profile/server-time.ts';
import {
  ensureEnemyModernAirDefenceCountry,
  selectBattleCoalitions,
  selectPveAssaultCoalition,
  type CoalitionPairing,
} from './battle-coalitions.ts';
import { selectExtraBattleSlots, type ExtraBattleSlot } from './battle-extra-slots.ts';
import {
  eligibleMissionsOf,
  isSupportedPveMode,
  maxSlotsForMission,
  pickMission,
  resolveMissionLocName,
} from './battle-mission-pick.ts';
import {
  activeVehiclesForMode,
  isModeEligibleForLineup,
  isTopTierAirDefenceBattle,
  lineupMrank,
  selectCustomBots,
  type TankLineupWeights,
  type CustomBotsPool,
} from './battle-ranks.ts';
import type { BattleSessionStore } from './battle-session-store.ts';
import { battleSpawnScore, type BattleSpawnScore } from './battle-spawn-score.ts';
import type { BotAircraftLoadout, GroundInterceptorLoadouts, GroundSeadLoadouts } from './bot-aircraft-loadouts.ts';
import type { BotTankLoadout } from './bot-tank-loadouts.ts';
import type { BattleTuning } from './battle-tuning.ts';
import { selectGroundInterceptors, selectGroundSead, type GroundInterceptorTeamsPlan } from './ground-interceptors.ts';

/** BotSystem (`aces.exe 2.61.0.37 0x11b27b1`) treats -1 as unlimited bot respawns. */
const BOT_UNLIMITED_RESPAWNS = -1;

/** Ground Realistic opening SPAA counts: player team rolled in 2..4, top-tier enemy in 3..4. */
const INITIAL_SPAA_MIN = 2;
const INITIAL_SPAA_MAX = 4;
const TOP_TIER_ENEMY_SPAA_MIN = 3;
const TOP_TIER_ENEMY_SPAA_MAX = 4;

export interface InitialSpaa {
  readonly teamA: number;
  readonly teamB: number;
}

type RandomIntFn = (minInclusive: number, maxExclusive: number) => number;

export function isInitialSpaaBattle(
  declaration: Pick<OfferedGameMode['declaration'], 'difficulty' | 'requiredClass'>,
  mission: Pick<MissionHeader, 'groundMode'>,
  isPve: boolean,
): boolean {
  return !isPve
    && declaration.difficulty === 'realistic'
    && declaration.requiredClass === 'tank'
    && mission.groundMode !== undefined;
}

export function rollInitialSpaa(
  pick: RandomIntFn = (min, max) => randomInt(min, max),
  topTierPlayerTeam?: 1 | 2,
): InitialSpaa {
  const teamA = pick(INITIAL_SPAA_MIN, INITIAL_SPAA_MAX + 1);
  const teamB = pick(INITIAL_SPAA_MIN, INITIAL_SPAA_MAX + 1);
  if (topTierPlayerTeam === undefined) return { teamA, teamB };
  // Top-tier enemy: 3 units = 1 battery + 2 singles, 4 units = 2 batteries + 2 singles.
  const enemyCount = pick(TOP_TIER_ENEMY_SPAA_MIN, TOP_TIER_ENEMY_SPAA_MAX + 1);
  return topTierPlayerTeam === 1 ? { teamA, teamB: enemyCount } : { teamA: enemyCount, teamB };
}

export interface BattleCrewSlot {
  readonly idInCountry: number;
  readonly unitName: string;
}

export interface EnqueueBattleInput {
  readonly userId: string;
  readonly mode: OfferedGameMode;
  readonly modes?: readonly OfferedGameMode[];
  readonly country: string;
  readonly slotVehicles: readonly string[];
  readonly mrankDeltas: ReadonlyMap<string, number>;
  readonly selectedSlot?: BattleCrewSlot;
  readonly bannedMissions: ReadonlySet<string>;
  readonly dislikedMissions: ReadonlySet<string>;
}

export interface BattleLaunchPlan {
  readonly sessionId: string;
  readonly modeId: number;
  readonly modeName: string;
  readonly modeTag?: string;
  readonly economicName: string;
  readonly missionName: string;
  /** The mission as the game describes it, including the parameters copied into the mission settings. */
  readonly mission: MissionHeader;
  readonly missionRuleKeys: readonly string[];
  readonly missionFile: string;
  readonly missionType: string;
  readonly level?: string;
  /** Playable level rectangle from the level BLK, used by scripted air-wave spawn checks. */
  readonly airMapBounds?: MapAirBounds;
  readonly environment?: string;
  readonly weather?: string;
  readonly difficulty: string;
  readonly country: string;
  readonly playerTeam: 1 | 2;
  readonly countryAllies: string;
  readonly countryAxis: string;
  readonly countriesAllies: readonly string[];
  readonly countriesAxis: readonly string[];
  readonly symmetricTeams: boolean;
  readonly isPve: boolean;
  readonly minMrank: number;
  readonly maxMrank: number;
  readonly maxPlayers: number;
  readonly maxBots: number;
  readonly maxRespawns?: number;
  readonly allowSpares: boolean;
  readonly tankBotRespawns: number;
  readonly airBotRespawns: number;
  readonly useTankBots: boolean;
  readonly useShipBots: boolean;
  readonly useSpawnScore: boolean;
  readonly spawnScore?: BattleSpawnScore;
  readonly customBots: CustomBotsPool;
  /**
   * Opening air-defence unit counts per team; present only for Ground Realistic Battles. There
   * the in-game script fields the air defence as mission AI and `customBots.tanks` has no SPAA.
   */
  readonly initialSpaa?: InitialSpaa;
  /** Ground RB only: per-team fighters the scripted air waves can spawn independently of player sorties. */
  readonly groundInterceptors?: GroundInterceptorTeamsPlan;
  /** Ground RB only: per-team SEAD / strike aircraft suppressing enemy air defence. */
  readonly groundSead?: GroundInterceptorTeamsPlan;
  readonly selectedSlot?: BattleCrewSlot;
  readonly extraBattleSlots: readonly ExtraBattleSlot[];
}

export type MatchmakeOutcome =
  | { readonly ok: true; readonly launch: BattleLaunchPlan }
  | { readonly ok: false; readonly error: string };

export type MissionPoolFilter = (ctx: {
  readonly userId: string;
  readonly modeId: number;
  readonly modeName: string;
  readonly economicName: string;
  readonly minMrank: number;
  readonly maxMrank: number;
  readonly missions: readonly MissionHeader[];
}) => readonly MissionHeader[];

export class BattleMatchmaker {
  readonly #gameModes: GameModes;
  readonly #vehicles: readonly CatalogueVehicle[];
  readonly #vehiclesByName: ReadonlyMap<string, CatalogueVehicle>;
  readonly #sessions: BattleSessionStore;
  readonly #tuning: BattleTuning;
  readonly #spawnRules: BattleSpawnRulesData;
  readonly #aircraftLoadouts: ReadonlyMap<string, BotAircraftLoadout>;
  readonly #groundInterceptorLoadouts: GroundInterceptorLoadouts | undefined;
  readonly #groundSeadLoadouts: GroundSeadLoadouts | undefined;
  readonly #tankWeights: TankLineupWeights | undefined;
  readonly #tankLoadouts: ReadonlyMap<string, BotTankLoadout> | undefined;
  readonly #filterMissions: MissionPoolFilter | undefined;
  readonly #supportVehicles: ReadonlySet<string> | undefined;
  readonly #includeSplitSamMasters: boolean;

  constructor(
    gameModes: GameModes,
    vehicles: readonly CatalogueVehicle[],
    sessions: BattleSessionStore,
    tuning: BattleTuning,
    spawnRules: BattleSpawnRulesData,
    aircraftLoadouts: ReadonlyMap<string, BotAircraftLoadout>,
    tankWeights: TankLineupWeights | undefined,
    tankLoadouts?: ReadonlyMap<string, BotTankLoadout>,
    filterMissions?: MissionPoolFilter,
    supportVehicles?: ReadonlySet<string>,
    includeSplitSamMasters = true,
    groundInterceptorLoadouts?: GroundInterceptorLoadouts,
    groundSeadLoadouts?: GroundSeadLoadouts,
  ) {
    this.#gameModes = gameModes;
    this.#vehicles = vehicles;
    this.#vehiclesByName = new Map(vehicles.map((vehicle) => [vehicle.name, vehicle]));
    this.#sessions = sessions;
    this.#tuning = tuning;
    this.#spawnRules = spawnRules;
    this.#aircraftLoadouts = aircraftLoadouts;
    this.#groundInterceptorLoadouts = groundInterceptorLoadouts;
    this.#groundSeadLoadouts = groundSeadLoadouts;
    this.#tankWeights = tankWeights;
    this.#tankLoadouts = tankLoadouts;
    this.#filterMissions = filterMissions;
    this.#supportVehicles = supportVehicles;
    this.#includeSplitSamMasters = includeSplitSamMasters;
  }

  enqueue(input: EnqueueBattleInput): MatchmakeOutcome {
    const knownCountries = this.#gameModes.countries();
    if (!knownCountries.includes(input.country)) return { ok: false, error: 'BAD_PARAMS' };

    const candidates = input.modes && input.modes.length > 0 ? input.modes : [input.mode];
    const supportedModes = candidates.filter((mode) =>
      isSupportedPveMode(mode)
        ? eligibleMissionsOf(mode).length > 0
        : mode.declaration.displayType !== 'pve_battle' && eligibleMissionsOf(mode).length > 0,
    );
    if (supportedModes.length === 0) return { ok: false, error: 'PVE_NOT_SUPPORTED' };
    const chosenMode = this.#pickQueuedMode(supportedModes, input);
    if (!chosenMode) return { ok: false, error: 'BAD_PARAMS' };

    const { declaration } = chosenMode;
    const isPve = isSupportedPveMode(chosenMode);
    const activeVehicles = activeVehiclesForMode(declaration, input.slotVehicles, input.selectedSlot?.unitName, this.#vehiclesByName);
    const playerMrank = lineupMrank(
      activeVehicles, this.#vehiclesByName, declaration.difficulty, declaration.requiredClass, declaration.allowedClasses,
      input.mrankDeltas,
    );
    const minMrank = Math.max(declaration.minQueueMrank ?? 0, playerMrank - this.#tuning.brSpreadMrank);
    const roomCeiling = chosenMode.missionRanks?.maxMrank ?? Infinity;
    const maxMrank = Math.max(minMrank, playerMrank, Math.min(roomCeiling, playerMrank + this.#tuning.brSpreadMrank));
    const rawMissions = eligibleMissionsOf(chosenMode, isPve ? playerMrank : maxMrank);
    if (rawMissions.length === 0) return { ok: false, error: 'NO_MISSION_FOR_BR' };
    const filteredMissions = this.#filterMissions
      ? this.#filterMissions({
          userId: input.userId,
          modeId: declaration.gameModeId,
          modeName: declaration.name,
          economicName: declaration.economicName,
          minMrank,
          maxMrank,
          missions: rawMissions,
        })
      : rawMissions;
    const missions = filteredMissions.length > 0 ? filteredMissions : rawMissions;
    const mission = pickMission(missions, input.bannedMissions, input.dislikedMissions);
    const coalitionInput = {
      vehicles: this.#vehicles,
      knownCountries,
      playerCountry: input.country,
      difficulty: declaration.difficulty,
      requiredClass: declaration.requiredClass,
      playerMrank,
      minMrank,
      maxMrank,
      tuning: this.#tuning,
    };
    const coalitions = isPve
      ? selectPveAssaultCoalition(coalitionInput, mission.countryAxis)
      : selectBattleCoalitions(coalitionInput);
    const plannedCoalitions = isInitialSpaaBattle(declaration, mission, isPve) && isTopTierAirDefenceBattle(playerMrank)
      ? ensureEnemyModernAirDefenceCountry(
          coalitions, this.#vehicles, declaration.difficulty, declaration.requiredClass, input.country)
      : coalitions;
    const customBots = selectCustomBots(this.#vehicles, {
      difficulty: declaration.difficulty,
      requiredClass: declaration.requiredClass,
      allowedClasses: declaration.allowedClasses,
      countries: isPve ? plannedCoalitions.countriesAllies : [...plannedCoalitions.countriesAllies, ...plannedCoalitions.countriesAxis],
      centerMrank: playerMrank,
      minMrank,
      maxMrank,
      limitPerType: this.#tuning.botPoolLimitPerType,
    }, declaration.allowBotAircraftLoadouts === false ? undefined : this.#aircraftLoadouts, this.#tankWeights, this.#tankLoadouts,
    this.#supportVehicles, this.#includeSplitSamMasters, isInitialSpaaBattle(declaration, mission, isPve));
    const groundInterceptors: GroundInterceptorTeamsPlan | undefined = isInitialSpaaBattle(declaration, mission, isPve) && this.#groundInterceptorLoadouts !== undefined
      ? {
          teamA: selectGroundInterceptors(this.#vehicles, {
            difficulty: declaration.difficulty,
            requiredClass: declaration.requiredClass,
            countries: plannedCoalitions.countriesAllies,
            centerMrank: playerMrank,
            minMrank,
            maxMrank,
            limitPerType: this.#tuning.botPoolLimitPerType,
          }, this.#groundInterceptorLoadouts),
          teamB: selectGroundInterceptors(this.#vehicles, {
            difficulty: declaration.difficulty,
            requiredClass: declaration.requiredClass,
            countries: plannedCoalitions.countriesAxis,
            centerMrank: playerMrank,
            minMrank,
            maxMrank,
            limitPerType: this.#tuning.botPoolLimitPerType,
          }, this.#groundInterceptorLoadouts),
        }
      : undefined;
    const groundSead: GroundInterceptorTeamsPlan | undefined = isInitialSpaaBattle(declaration, mission, isPve) && this.#groundSeadLoadouts !== undefined
      ? {
          teamA: selectGroundSead(this.#vehicles, {
            difficulty: declaration.difficulty,
            requiredClass: declaration.requiredClass,
            countries: plannedCoalitions.countriesAllies,
            centerMrank: playerMrank,
            minMrank,
            maxMrank,
            limitPerType: this.#tuning.botPoolLimitPerType,
          }, this.#groundSeadLoadouts),
          teamB: selectGroundSead(this.#vehicles, {
            difficulty: declaration.difficulty,
            requiredClass: declaration.requiredClass,
            countries: plannedCoalitions.countriesAxis,
            centerMrank: playerMrank,
            minMrank,
            maxMrank,
            limitPerType: this.#tuning.botPoolLimitPerType,
          }, this.#groundSeadLoadouts),
        }
      : undefined;
    return {
      ok: true,
      launch: this.#buildLaunchPlan(input, chosenMode, mission, plannedCoalitions, playerMrank, minMrank, maxMrank, customBots, isPve, groundInterceptors, groundSead),
    };
  }

  #pickQueuedMode(candidates: readonly OfferedGameMode[], input: EnqueueBattleInput): OfferedGameMode | undefined {
    const pool = candidates.filter((mode) => isModeEligibleForLineup(
      mode.declaration, input.slotVehicles, input.selectedSlot?.unitName, this.#vehiclesByName, input.mrankDeltas,
    ));
    if (pool.length === 0) return undefined;
    const classics = pool.filter((mode) => !mode.declaration.tag);
    const subModes = pool.filter((mode) => Boolean(mode.declaration.tag));
    if (subModes.length > 0 && classics.length > 0) {
      const useSubMode = randomInt(1_000_000) < Math.round(this.#tuning.subModeChance * 1_000_000);
      const bucket = useSubMode ? subModes : classics;
      return bucket[randomInt(bucket.length)];
    }
    return pool[randomInt(pool.length)];
  }

  #buildLaunchPlan(
    input: EnqueueBattleInput,
    chosenMode: OfferedGameMode,
    mission: MissionHeader,
    coalitions: CoalitionPairing,
    playerMrank: number,
    minMrank: number,
    maxMrank: number,
    customBots: CustomBotsPool,
    isPve: boolean,
    groundInterceptors: GroundInterceptorTeamsPlan | undefined,
    groundSead: GroundInterceptorTeamsPlan | undefined,
  ): BattleLaunchPlan {
    const { declaration } = chosenMode;
    const desiredPlayers = isPve
      ? this.#tuning.pveAssaultMaxPlayers
      : declaration.isSmallTeams ? this.#tuning.smallTeamsMaxPlayers : this.#tuning.maxPlayers;
    const maxPlayers = Math.min(desiredPlayers, maxSlotsForMission(mission, desiredPlayers, isPve));
    const maxBots = isPve
      ? Math.min(this.#tuning.pveAssaultMaxBots, Math.max(0, maxPlayers - 1))
      : Math.min(this.#tuning.maxBots, Math.max(1, maxPlayers - 1));
    const maxRespawns = modeMaxRespawns(declaration);
    const unlimitedRespawns = maxRespawns === UNLIMITED_RESPAWNS;
    const missionLocName = resolveMissionLocName(mission);
    const environment = declaration.environmentOverride ?? mission.environment;
    const session = this.#sessions.create({
      userId: input.userId,
      modeId: declaration.gameModeId,
      modeName: declaration.name,
      ...(declaration.tag !== undefined ? { modeTag: declaration.tag } : {}),
      economicName: declaration.economicName,
      difficulty: declaration.difficulty,
      requiredClass: declaration.requiredClass,
      randomBattle: declaration.displayType === 'random_battle',
      missionName: mission.name,
      missionPath: mission.path,
      ...(missionLocName !== undefined ? { missionLocName } : {}),
      country: input.country,
      startedAtSec: serverTimeToUnixSeconds(serverTimeNow()),
    });
    const allowedSet = new Set(declaration.allowedClasses);
    const extraBattleSlots = selectExtraBattleSlots({
      country: input.country,
      slotVehicles: input.slotVehicles,
      declaration,
      playerMrank,
      sessionMaxMrank: maxMrank,
      vehiclesByName: this.#vehiclesByName,
      rules: this.#spawnRules,
      tuning: this.#tuning,
    });
    const spawnScoreDifficulty = declaration.requiredClass === 'tank'
      && (declaration.difficulty === 'realistic' || declaration.difficulty === 'simulator')
      ? declaration.difficulty : undefined;
    const useSpawnScore = spawnScoreDifficulty !== undefined;
    const initialSpaa = isInitialSpaaBattle(declaration, mission, isPve)
      ? rollInitialSpaa(undefined, isTopTierAirDefenceBattle(playerMrank) ? coalitions.playerTeam : undefined)
      : undefined;
    return {
      sessionId: session.sessionId,
      modeId: declaration.gameModeId,
      modeName: declaration.name,
      ...(declaration.tag !== undefined ? { modeTag: declaration.tag } : {}),
      economicName: declaration.economicName,
      missionName: mission.name,
      mission,
      missionRuleKeys: declaration.missionRuleKeys ?? [],
      missionFile: mission.path,
      missionType: mission.type ?? 'domination',
      ...(mission.level !== undefined ? { level: mission.level } : {}),
      ...(mission.mapBounds ? { airMapBounds: mission.mapBounds } : {}),
      ...(environment !== undefined ? { environment } : {}),
      ...(mission.weather !== undefined ? { weather: mission.weather } : {}),
      difficulty: MISSION_DIFFICULTY[declaration.difficulty],
      country: input.country,
      playerTeam: coalitions.playerTeam,
      countryAllies: coalitions.countryAllies,
      countryAxis: coalitions.countryAxis,
      countriesAllies: coalitions.countriesAllies,
      countriesAxis: coalitions.countriesAxis,
      symmetricTeams: coalitions.symmetricTeams,
      isPve,
      minMrank,
      maxMrank,
      maxPlayers,
      maxBots,
      allowSpares: declaration.multiSlot !== false && maxRespawns !== SINGLE_SPAWN && !unlimitedRespawns,
      ...(maxRespawns === undefined ? {} : { maxRespawns }),
      tankBotRespawns: unlimitedRespawns ? BOT_UNLIMITED_RESPAWNS : this.#tuning.tankBotRespawns,
      airBotRespawns: unlimitedRespawns
        ? BOT_UNLIMITED_RESPAWNS
        : declaration.multiSlot === false ? SINGLE_SPAWN : this.#tuning.airBotRespawns,
      useTankBots: allowedSet.has('tank'),
      useShipBots: allowedSet.has('ship'),
      useSpawnScore,
      ...(spawnScoreDifficulty ? {
        spawnScore: battleSpawnScore(
          input.slotVehicles,
          extraBattleSlots,
          maxMrank,
          this.#vehiclesByName,
          this.#spawnRules.spawnScore,
          spawnScoreDifficulty,
          spawnScoreDifficulty === 'simulator' ? this.#tuning.simGroundInitialSpawnScore : undefined,
        ),
      } : {}),
      customBots,
      ...(initialSpaa !== undefined ? { initialSpaa } : {}),
      ...(groundInterceptors !== undefined && (groundInterceptors.teamA.entries.length > 0 || groundInterceptors.teamB.entries.length > 0) ? { groundInterceptors } : {}),
      ...(groundSead !== undefined && (groundSead.teamA.entries.length > 0 || groundSead.teamB.entries.length > 0) ? { groundSead } : {}),
      ...(declaration.multiSlot === false && input.selectedSlot ? { selectedSlot: input.selectedSlot } : {}),
      extraBattleSlots,
    };
  }
}
