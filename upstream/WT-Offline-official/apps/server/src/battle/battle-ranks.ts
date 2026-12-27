/**
 * Pure matchmaking rank (`mrank`) calculation and deterministic BR-matched `customBots`
 * vehicle-pool selection (`scripts/slotbar/slotbarpresets/calcranks.nut`).
 *
 * `BotSystem` (`aces.exe` `0x11af3f0`) reads `MissionSettings.customBots` using bare country
 * names (`"usa"`, `"germany"`, ...) and three sub-blocks: `allowedTanks` (`tank`),
 * `allowedAircrafts` (`aircraft`), and `allowedShips` (`ship`). The selected tank pool also keeps
 * its `exp_SPAA` vehicle names in `spaaTanks`: the custom `wtoBotSpaa` string for the native
 * last-respawn selector, or the candidates of the script-deployed air defence.
 */
import type { CatalogueVehicle } from '../game-data/datasets/vehicle-catalogue.ts';
import type { GameModeDeclaration, ModeDifficulty, UnitClass } from '../game-modes/catalogue/game-mode-declaration.ts';
import { vehicleTypeById, vehicleTypeOfClass, type VehicleType } from '../research/vehicle-types.ts';
import type { BotAircraftLoadout } from './bot-aircraft-loadouts.ts';
import type { BotTankLoadout } from './bot-tank-loadouts.ts';

const COUNTRY_PREFIX = 'country_';

/** Modern air-defence systems start at mrank 34; lower ranks are Cold War / older SPAAs. */
export const MODERN_AIR_DEFENCE_MIN_MRANK = 34;
/** Top-tier Ground RB battles use the modern-only air-defence pool and the enemy guarantee. */
export const TOP_TIER_AIR_DEFENCE_MIN_MRANK = 37;

export function isTopTierAirDefenceBattle(playerMrank: number): boolean {
  return playerMrank >= TOP_TIER_AIR_DEFENCE_MIN_MRANK;
}

export interface CraftRankEntry {
  readonly unitClass: UnitClass | undefined;
  readonly mrank: number;
}

export interface BotPoolEntry {
  readonly name: string;
  readonly country: string;
  readonly weight: number;
  readonly aircraftLoadout?: BotAircraftLoadout;
  readonly tankLoadout?: BotTankLoadout;
}

export interface CustomBotsPool {
  readonly tanks: readonly BotPoolEntry[];
  /**
   * `exp_SPAA` names of the tank pool, in pool order. For bots these feed the custom `wtoBotSpaa`
   * list of the native last-respawn selector; with script-deployed air defence they are the
   * candidates the in-game script fields as mission AI instead, and bots get none.
   */
  readonly spaaTanks: readonly string[];
  /**
   * The same air-defence candidates with the country (and pool weight) they were drawn under;
   * the script plan shuffles each country's own list and needs the country of every candidate.
   */
  readonly spaaPool: readonly BotPoolEntry[];
  readonly aircrafts: readonly BotPoolEntry[];
  readonly ships: readonly BotPoolEntry[];
  /** Infantry squads, filled only by a server mod script (config/bots.blk has no human list). */
  readonly humans?: readonly BotPoolEntry[];
}

/** Offline tank pool weights by vehicle class (`tuning/ground-ai.jsonc` `lineupWeights`). */
export interface TankLineupWeights {
  readonly spaa: number;
  readonly lightTank: number;
  readonly tankDestroyer: number;
  readonly heavyTank: number;
  readonly mediumTank: number;
  readonly other: number;
  /**
   * Autocannon and missile carriers (IFVs, ATGM carriers): their pick weight, how many mranks below
   * the battle window they may still join (players bring them to higher battles), and how many of
   * those lower ones are added to the pool at most.
   */
  readonly supportWeight: number;
  readonly supportMrankBelow: number;
  readonly supportMaxExtra: number;
}

export interface BotPoolQuery {
  readonly difficulty: ModeDifficulty;
  readonly requiredClass: UnitClass;
  readonly allowedClasses: readonly UnitClass[];
  readonly countries: readonly string[];
  readonly centerMrank: number;
  readonly minMrank: number;
  readonly maxMrank: number;
  readonly limitPerType: number;
}

export function stripCountryPrefix(country: string): string {
  return country.startsWith(COUNTRY_PREFIX) ? country.slice(COUNTRY_PREFIX.length) : country;
}

export function unitClassOfExpClass(expClass: string): UnitClass | undefined {
  return unitClassOfVehicleType(vehicleTypeOfClass(expClass));
}

export function unitClassOfTypeCode(unitTypeCode: number): UnitClass | undefined {
  return unitClassOfVehicleType(vehicleTypeById(unitTypeCode));
}

export function vehicleMrank(vehicle: CatalogueVehicle, difficulty: ModeDifficulty, requiredClass: UnitClass): number {
  if (difficulty === 'arcade') return vehicle.economicRankArcade;
  if (difficulty === 'simulator') {
    return requiredClass === 'tank' && vehicle.economicRankTankSimulation !== undefined
      ? vehicle.economicRankTankSimulation
      : vehicle.economicRankSimulation;
  }
  return requiredClass === 'tank' && vehicle.economicRankTankHistorical !== undefined
    ? vehicle.economicRankTankHistorical
    : vehicle.economicRankHistorical;
}

/**
 * Countries fielding at least one modern split-SAM radar master (mrank >= 34). Used to guarantee
 * the enemy side of a top-tier Ground RB battle has a battery candidate. Slave launchers are
 * excluded via the catalogue's `parts` references.
 */
export function modernSplitSamCountries(
  vehicles: readonly CatalogueVehicle[],
  difficulty: ModeDifficulty,
  requiredClass: UnitClass,
): Set<string> {
  const slavePartNames = new Set(vehicles.flatMap((vehicle) => vehicle.parts));
  const countries = new Set<string>();
  for (const vehicle of vehicles) {
    if (!(vehicle.inTechTree && !vehicle.onlyShownWhenOwned && !vehicle.premiumPack && !vehicle.gift
      && !vehicle.event && vehicle.researchType === undefined && vehicle.unitClass === 'exp_SPAA'
      && vehicle.parts.length > 0 && !slavePartNames.has(vehicle.name))) continue;
    if (vehicleMrank(vehicle, difficulty, requiredClass) >= MODERN_AIR_DEFENCE_MIN_MRANK) {
      countries.add(stripCountryPrefix(vehicle.country));
    }
  }
  return countries;
}

/**
 * Maximum `mrank` among crafts allowed in the mode (`calcranks.nut` `filterCrafts` +
 * `specialShipsFilter`: in naval modes, aircraft above `maxShipMrank + 1` are ignored).
 */
export function maxModeMrank(
  crafts: readonly CraftRankEntry[],
  requiredClass: UnitClass,
  allowedClasses: readonly UnitClass[],
): number {
  const allowedSet = new Set(allowedClasses);
  const matching = crafts.filter((craft) => craft.unitClass !== undefined && allowedSet.has(craft.unitClass));
  if (!matching.some((craft) => craft.unitClass === requiredClass)) return 0;

  let filtered = matching;
  if (requiredClass === 'ship') {
    const maxShip = matching
      .filter((craft) => craft.unitClass === 'ship')
      .reduce((max, craft) => Math.max(max, craft.mrank), 0);
    filtered = matching.filter((craft) => craft.unitClass !== 'aircraft' || craft.mrank <= maxShip + 1);
  }
  return filtered.reduce((max, craft) => Math.max(max, Math.max(0, Math.trunc(craft.mrank))), 0);
}

export function lineupMrank(
  vehicleNames: readonly string[],
  byName: ReadonlyMap<string, CatalogueVehicle>,
  difficulty: ModeDifficulty,
  requiredClass: UnitClass,
  allowedClasses: readonly UnitClass[],
  mrankDeltas: ReadonlyMap<string, number>,
): number {
  const crafts: CraftRankEntry[] = vehicleNames.flatMap((name) => {
    const vehicle = byName.get(name);
    if (!vehicle) return [];
    return [{
      unitClass: unitClassOfExpClass(vehicle.unitClass),
      mrank: lineupVehicleMrank(vehicle, difficulty, requiredClass, mrankDeltas),
    }];
  });
  return maxModeMrank(crafts, requiredClass, allowedClasses);
}

function lineupVehicleMrank(
  vehicle: CatalogueVehicle,
  difficulty: ModeDifficulty,
  requiredClass: UnitClass,
  mrankDeltas: ReadonlyMap<string, number>,
): number {
  return vehicleMrank(vehicle, difficulty, requiredClass) + (mrankDeltas.get(vehicle.name) ?? 0);
}

/**
 * Without `tankWeights` every pool entry keeps the stock weight of 1.
 *
 * `scriptAirDefence` hands the air-defence vehicles to the in-game script: a bot is a human's
 * vehicle without a human, and the engine never runs a player slot's sensors or AI fire control,
 * so a SPAA bot can neither radiate nor launch. The script fields the same candidates as mission
 * AI instead, and `tanks` keeps no `exp_SPAA` of its own.
 */
export function selectCustomBots(
  vehicles: readonly CatalogueVehicle[],
  query: BotPoolQuery,
  aircraftLoadouts?: ReadonlyMap<string, BotAircraftLoadout>,
  tankWeights?: TankLineupWeights,
  tankLoadouts?: ReadonlyMap<string, BotTankLoadout>,
  supportVehicles?: ReadonlySet<string>,
  includeSplitSamMasters = true,
  scriptAirDefence = false,
): CustomBotsPool {
  const allowed = new Set(query.allowedClasses);
  const orderedCountries = [...new Set(query.countries.map((c) => (c.startsWith(COUNTRY_PREFIX) ? c : `${COUNTRY_PREFIX}${c}`)))];
  const aircrafts = allowed.has('aircraft') ? pickCategoryPool(vehicles, orderedCountries, 'aircraft', query) : [];
  const rawTanks = allowed.has('tank')
    ? pickCategoryPool(vehicles, orderedCountries, 'tank', query, tankWeights, supportVehicles, includeSplitSamMasters, scriptAirDefence)
    : [];
  const tanks = tankLoadouts ? rawTanks.map((entry) => {
    const tankLoadout = tankLoadouts.get(entry.name);
    return tankLoadout === undefined ? entry : { ...entry, tankLoadout };
  }) : rawTanks;
  const spaaNames = new Set(vehicles.filter((vehicle) => vehicle.unitClass === 'exp_SPAA').map((vehicle) => vehicle.name));
  // With script-deployed air defence: top-tier battles draw every modern (mrank >= 34) SPAA of
  // the battle countries, so top-tier SPAAs below the narrow +-3 window still fill the teams and
  // no Cold War vehicle enters; other battles keep the same BR window, countries and order.
  const spaaSource = scriptAirDefence && allowed.has('tank')
    ? pickScriptAirDefenceSource(vehicles, orderedCountries, query, tankWeights, supportVehicles, includeSplitSamMasters)
    : tanks;
  const spaaPool = spaaSource.filter((entry) => spaaNames.has(entry.name));
  const spaaTanks = spaaPool.map((entry) => entry.name);
  return {
    tanks,
    spaaTanks,
    spaaPool,
    aircrafts: query.requiredClass === 'aircraft' && aircraftLoadouts ? aircrafts.map((entry) => {
      const aircraftLoadout = aircraftLoadouts.get(entry.name);
      return aircraftLoadout === undefined ? entry : { ...entry, aircraftLoadout };
    }) : aircrafts,
    ships: allowed.has('ship') ? pickCategoryPool(vehicles, orderedCountries, 'ship', query) : [],
  };
}

function pickScriptAirDefenceSource(
  vehicles: readonly CatalogueVehicle[],
  orderedCountries: readonly string[],
  query: BotPoolQuery,
  tankWeights: TankLineupWeights | undefined,
  supportVehicles: ReadonlySet<string> | undefined,
  includeSplitSamMasters: boolean,
): BotPoolEntry[] {
  if (isTopTierAirDefenceBattle(query.centerMrank)) {
    const modern = pickModernAirDefenceSource(vehicles, orderedCountries, query, includeSplitSamMasters);
    if (modern.length > 0) return modern;
  }
  return pickCategoryPool(vehicles, orderedCountries, 'tank', query, tankWeights, supportVehicles, includeSplitSamMasters, false);
}

/** Every modern standalone SPAA / split-SAM radar master of the battle countries, by closeness. */
function pickModernAirDefenceSource(
  vehicles: readonly CatalogueVehicle[],
  orderedCountries: readonly string[],
  query: BotPoolQuery,
  includeSplitSamMasters: boolean,
): BotPoolEntry[] {
  const countrySet = new Set(orderedCountries);
  const slavePartNames = new Set(vehicles.flatMap((vehicle) => vehicle.parts));
  const eligible = vehicles.filter((vehicle) => {
    if (!(vehicle.inTechTree && !vehicle.onlyShownWhenOwned && !vehicle.premiumPack && !vehicle.gift
      && !vehicle.event && vehicle.researchType === undefined && countrySet.has(vehicle.country)
      && vehicle.unitClass === 'exp_SPAA')) return false;
    if (slavePartNames.has(vehicle.name)) return false;
    if (vehicle.parts.length > 0 && !includeSplitSamMasters) return false;
    const mrank = vehicleMrank(vehicle, query.difficulty, query.requiredClass);
    return mrank >= MODERN_AIR_DEFENCE_MIN_MRANK && mrank <= query.maxMrank;
  });
  if (eligible.length === 0) return [];
  const sorted = [...eligible].sort((a, b) => {
    const distA = Math.abs(vehicleMrank(a, query.difficulty, query.requiredClass) - query.centerMrank);
    const distB = Math.abs(vehicleMrank(b, query.difficulty, query.requiredClass) - query.centerMrank);
    return distA !== distB ? distA - distB : a.name.localeCompare(b.name);
  });
  return roundRobinByCountry(sorted, orderedCountries, eligible.length, () => 1);
}

function pickCategoryPool(
  vehicles: readonly CatalogueVehicle[],
  orderedCountries: readonly string[],
  category: 'tank' | 'aircraft' | 'ship',
  query: BotPoolQuery,
  tankWeights?: TankLineupWeights,
  supportVehicles?: ReadonlySet<string>,
  includeSplitSamMasters = true,
  withoutSpaa = false,
): BotPoolEntry[] {
  const countrySet = new Set(orderedCountries);
  const slavePartNames = new Set(vehicles.flatMap((vehicle) => vehicle.parts));
  const eligible: CatalogueVehicle[] = [];
  const seen = new Set<string>();
  const add = (vehicle: CatalogueVehicle): void => {
    if (!seen.has(vehicle.name)) {
      seen.add(vehicle.name);
      eligible.push(vehicle);
    }
  };
  for (const vehicle of vehicles) {
    if (!(vehicle.inTechTree && !vehicle.onlyShownWhenOwned && !vehicle.premiumPack && !vehicle.gift && !vehicle.event
    && vehicle.researchType === undefined && countrySet.has(vehicle.country)
    && unitClassOfExpClass(vehicle.unitClass) === category)) continue;
    if (withoutSpaa && vehicle.unitClass === 'exp_SPAA') continue;
    if (slavePartNames.has(vehicle.name)) continue;
    if (vehicle.parts.length === 0) {
      add(vehicle);
      continue;
    }
    // Split air-defence systems (radar FCS + slave launchers): put the radar master into the AI
    // pool when split-SAM AI is enabled; the in-game script drives it to a rear site, deploys
    // its slave launchers from supportPlanes, and binds the battery with set_sam_site.
    if (includeSplitSamMasters && category === 'tank' && vehicle.unitClass === 'exp_SPAA') {
      add(vehicle);
    }
  }
  if (eligible.length === 0) return [];

  const sortedByCloseness = [...eligible].sort((a, b) => {
    const distA = Math.abs(vehicleMrank(a, query.difficulty, query.requiredClass) - query.centerMrank);
    const distB = Math.abs(vehicleMrank(b, query.difficulty, query.requiredClass) - query.centerMrank);
    return distA !== distB ? distA - distB : a.name.localeCompare(b.name);
  });
  const inWindow = sortedByCloseness.filter((vehicle) => {
    const mrank = vehicleMrank(vehicle, query.difficulty, query.requiredClass);
    return mrank >= query.minMrank && mrank <= query.maxMrank;
  });
  const source = inWindow.length > 0 ? inWindow : sortedByCloseness.slice(0, query.limitPerType);
  const weightOf = (vehicle: CatalogueVehicle): number => tankPoolWeight(vehicle, tankWeights, supportVehicles);
  const pool = roundRobinByCountry(source, orderedCountries, query.limitPerType, weightOf);
  if (category !== 'tank' || tankWeights === undefined || supportVehicles === undefined) return pool;
  return [...pool, ...lowerSupportEntries(eligible, pool, orderedCountries, query, tankWeights, supportVehicles)];
}



/** Support vehicles from below the window, closest first, that are not already in the pool. */
function lowerSupportEntries(
  eligible: readonly CatalogueVehicle[],
  pool: readonly BotPoolEntry[],
  orderedCountries: readonly string[],
  query: BotPoolQuery,
  weights: TankLineupWeights,
  supportVehicles: ReadonlySet<string>,
): BotPoolEntry[] {
  const taken = new Set(pool.map((entry) => entry.name));
  const lowest = query.minMrank - weights.supportMrankBelow;
  const rankOf = (vehicle: CatalogueVehicle): number => vehicleMrank(vehicle, query.difficulty, query.requiredClass);
  const lower = eligible
    .filter((vehicle) => supportVehicles.has(vehicle.name) && vehicle.unitClass !== 'exp_SPAA' && !taken.has(vehicle.name))
    .filter((vehicle) => rankOf(vehicle) >= lowest && rankOf(vehicle) < query.minMrank)
    .sort((a, b) => rankOf(b) - rankOf(a) || a.name.localeCompare(b.name));
  return roundRobinByCountry(lower, orderedCountries, weights.supportMaxExtra, () => weights.supportWeight);
}

function roundRobinByCountry(
  vehicles: readonly CatalogueVehicle[],
  orderedCountries: readonly string[],
  limit: number,
  weightOf: (vehicle: CatalogueVehicle) => number,
): BotPoolEntry[] {
  const buckets = new Map<string, CatalogueVehicle[]>(orderedCountries.map((country) => [country, []]));
  for (const vehicle of vehicles) buckets.get(vehicle.country)?.push(vehicle);
  const out: BotPoolEntry[] = [];
  for (let index = 0; out.length < limit; index++) {
    let added = false;
    for (const country of orderedCountries) {
      const vehicle = buckets.get(country)?.[index];
      if (!vehicle) continue;
      out.push({ name: vehicle.name, country: stripCountryPrefix(country), weight: weightOf(vehicle) });
      added = true;
      if (out.length >= limit) break;
    }
    if (!added) break;
  }
  return out;
}

function tankPoolWeight(
  vehicle: CatalogueVehicle,
  weights: TankLineupWeights | undefined,
  supportVehicles: ReadonlySet<string> | undefined,
): number {
  if (weights === undefined) return 1;
  if (vehicle.unitClass === 'exp_SPAA') return weights.spaa;
  if (supportVehicles?.has(vehicle.name) === true) return weights.supportWeight;
  if (vehicle.isLightTank) return weights.lightTank;
  if (vehicle.unitClass === 'exp_tank_destroyer') return weights.tankDestroyer;
  if (vehicle.unitClass === 'exp_heavy_tank') return weights.heavyTank;
  if (vehicle.unitClass === 'exp_tank') return weights.mediumTank;
  return weights.other;
}

function unitClassOfVehicleType(type: VehicleType | undefined): UnitClass | undefined {
  if (type === 'Tank') return 'tank';
  if (type === 'Aircraft') return 'aircraft';
  if (type === 'Helicopter') return 'helicopter';
  if (type === 'Ship' || type === 'Boat') return 'ship';
  if (type === 'Human') return 'human';
  return undefined;
}

export function activeVehiclesForMode(
  declaration: GameModeDeclaration,
  slotVehicles: readonly string[],
  selectedSlotVehicle: string | undefined,
  byName: ReadonlyMap<string, CatalogueVehicle>,
): readonly string[] {
  if (declaration.multiSlot !== false) return slotVehicles;
  if (!selectedSlotVehicle) return [];
  const selected = byName.get(selectedSlotVehicle);
  return selected && unitClassOfExpClass(selected.unitClass) === declaration.requiredClass
    ? [selectedSlotVehicle]
    : [];
}

export function isModeEligibleForLineup(
  declaration: GameModeDeclaration,
  slotVehicles: readonly string[],
  selectedSlotVehicle: string | undefined,
  byName: ReadonlyMap<string, CatalogueVehicle>,
  mrankDeltas: ReadonlyMap<string, number>,
): boolean {
  if (!declaration.tag && declaration.multiSlot !== false) return true;
  const active = activeVehiclesForMode(declaration, slotVehicles, selectedSlotVehicle, byName);
  const minMrank = declaration.minQueueMrank ?? 0;
  const minCrafts = declaration.minCraftsToPlay ?? 1;
  const matchingCount = active.filter((name) => {
    const vehicle = byName.get(name);
    if (!vehicle || unitClassOfExpClass(vehicle.unitClass) !== declaration.requiredClass) return false;
    return lineupVehicleMrank(vehicle, declaration.difficulty, declaration.requiredClass, mrankDeltas) >= minMrank;
  }).length;
  return matchingCount >= minCrafts;
}
