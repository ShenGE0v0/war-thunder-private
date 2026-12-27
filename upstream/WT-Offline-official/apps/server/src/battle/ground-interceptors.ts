/**
 * Ground RB air-duel opponents: regular enemy fighters inside the battle's mrank window.
 *
 * The server supplies each candidate's clean air-to-air loadout (the WTO top-tier mixed preset
 * when present); the in-game script selects one at random per sortie. Only each country's
 * highest-ranked fighter in the room window is offered. These entries are intentionally NOT
 * written into customBots.allowedAircrafts, so the stock BotSystem cannot spawn them in addition
 * to the scripted opponent.
 */
import { randomInt } from 'node:crypto';
import type { CatalogueVehicle } from '../game-data/datasets/vehicle-catalogue.ts';
import type { ModeDifficulty, UnitClass } from '../game-modes/catalogue/game-mode-declaration.ts';
import { stripCountryPrefix, vehicleMrank, type BotPoolEntry } from './battle-ranks.ts';
import type { GroundInterceptorLoadouts, GroundSeadLoadouts } from './bot-aircraft-loadouts.ts';

const COUNTRY_PREFIX = 'country_';

export interface GroundInterceptorQuery {
  readonly difficulty: ModeDifficulty;
  readonly requiredClass: UnitClass;
  readonly countries: readonly string[];
  readonly centerMrank: number;
  readonly minMrank: number;
  readonly maxMrank: number;
  readonly limitPerType: number;
}

export interface GroundInterceptorPlan {
  readonly entries: readonly BotPoolEntry[];
}

export interface GroundInterceptorTeamsPlan {
  readonly teamA: GroundInterceptorPlan;
  readonly teamB: GroundInterceptorPlan;
}

export function selectGroundInterceptors(
  vehicles: readonly CatalogueVehicle[],
  query: GroundInterceptorQuery,
  loadouts: GroundInterceptorLoadouts,
  pick: (maxExclusive: number) => number = randomInt,
): GroundInterceptorPlan {
  const orderedCountries = [...new Set(query.countries.map((country) =>
    country.startsWith(COUNTRY_PREFIX) ? country : `${COUNTRY_PREFIX}${country}`))];
  const countrySet = new Set(orderedCountries);
  const eligible = vehicles
    .filter((vehicle) => vehicle.inTechTree && !vehicle.onlyShownWhenOwned && !vehicle.premiumPack
      && !vehicle.gift && !vehicle.event && vehicle.researchType === undefined
      && vehicle.unitClass === 'exp_fighter' && vehicle.parts.length === 0
      && countrySet.has(vehicle.country) && loadouts.has(vehicle.name))
    .map((vehicle) => ({ vehicle, mrank: vehicleMrank(vehicle, query.difficulty, query.requiredClass) }))
    .sort((a, b) => Math.abs(a.mrank - query.centerMrank) - Math.abs(b.mrank - query.centerMrank)
      || a.vehicle.name.localeCompare(b.vehicle.name));
  const inWindow = eligible.filter(({ mrank }) => mrank >= query.minMrank && mrank <= query.maxMrank);
  const source = inWindow.length > 0 ? inWindow : eligible.slice(0, query.limitPerType);
  // Each nation fields only its top-ranked fighters that fall inside the room window.
  const topByCountry = new Map<string, number>();
  for (const { vehicle, mrank } of inWindow) {
    topByCountry.set(vehicle.country, Math.max(topByCountry.get(vehicle.country) ?? -Infinity, mrank));
  }
  const chosen = inWindow.length > 0
    ? inWindow.filter(({ vehicle, mrank }) => mrank === topByCountry.get(vehicle.country))
    : source;
  const buckets = new Map<string, CatalogueVehicle[]>(orderedCountries.map((country) => [country, []]));
  for (const { vehicle } of chosen) buckets.get(vehicle.country)?.push(vehicle);
  for (const bucket of buckets.values()) {
    for (let i = bucket.length - 1; i > 0; i--) {
      const j = pick(i + 1);
      const tmp = bucket[i]!;
      bucket[i] = bucket[j]!;
      bucket[j] = tmp;
    }
  }
  const out: BotPoolEntry[] = [];
  for (let index = 0; out.length < query.limitPerType; index++) {
    let added = false;
    for (const country of orderedCountries) {
      const vehicle = buckets.get(country)?.[index];
      if (!vehicle) continue;
      const loadout = loadouts.get(vehicle.name);
      if (!loadout) continue;
      out.push({
        name: vehicle.name,
        country: stripCountryPrefix(vehicle.country),
        weight: 1,
        aircraftLoadout: loadout.loadout,
      });
      added = true;
      if (out.length >= query.limitPerType) break;
    }
    if (!added) break;
  }
  return { entries: out };
}

/** `name|preset|mod1,mod2;...` — the native wtoInterceptPlan action passes this string verbatim. */
export function encodeGroundInterceptorEntries(entries: readonly BotPoolEntry[]): string {
  return entries.map((entry) => [
    entry.name,
    entry.aircraftLoadout?.preset ?? '',
    (entry.aircraftLoadout?.modifications ?? []).join(','),
  ].join('|')).join(';');
}

/**
 * Ground RB SEAD / ground-attack wave candidates: regular tech-tree `exp_assault` and
 * `exp_fighter` aircraft inside the room's mrank window. When ARM carriers exist in the window
 * they lead the per-country shuffled buckets, with guided `exp_assault` strike aircraft mixed in
 * for variety; eras without ARMs fall back to guided ATGMs/GBUs, then rockets/bombs.
 */
export function selectGroundSead(
  vehicles: readonly CatalogueVehicle[],
  query: GroundInterceptorQuery,
  loadouts: GroundSeadLoadouts,
  pick: (maxExclusive: number) => number = randomInt,
): GroundInterceptorPlan {
  const orderedCountries = [...new Set(query.countries.map((country) =>
    country.startsWith(COUNTRY_PREFIX) ? country : `${COUNTRY_PREFIX}${country}`))];
  const countrySet = new Set(orderedCountries);
  const eligible = vehicles
    .filter((vehicle) => vehicle.inTechTree && !vehicle.onlyShownWhenOwned && !vehicle.premiumPack
      && !vehicle.gift && !vehicle.event && vehicle.researchType === undefined
      && (vehicle.unitClass === 'exp_assault' || vehicle.unitClass === 'exp_fighter')
      && vehicle.parts.length === 0
      && countrySet.has(vehicle.country) && loadouts.has(vehicle.name))
    .map((vehicle) => ({ vehicle, mrank: vehicleMrank(vehicle, query.difficulty, query.requiredClass) }))
    .sort((a, b) => Math.abs(a.mrank - query.centerMrank) - Math.abs(b.mrank - query.centerMrank)
      || a.vehicle.name.localeCompare(b.vehicle.name));
  const inWindow = eligible.filter(({ mrank }) => mrank >= query.minMrank && mrank <= query.maxMrank);
  const source = inWindow.length > 0 ? inWindow : eligible.slice(0, query.limitPerType);
  const armCarriers = source.filter(({ vehicle }) => (loadouts.get(vehicle.name)?.armCount ?? 0) > 0);
  const guidedAssault = source.filter(({ vehicle }) => {
    const l = loadouts.get(vehicle.name);
    return vehicle.unitClass === 'exp_assault' && l !== undefined && l.armCount === 0
      && (l.atgmCount + l.guidedBombCount) > 0;
  });
  const guidedAny = source.filter(({ vehicle }) => {
    const l = loadouts.get(vehicle.name);
    return l !== undefined && (l.atgmCount + l.guidedBombCount) > 0;
  });
  const chosen = armCarriers.length > 0
    ? [...armCarriers, ...guidedAssault]
    : guidedAny.length > 0 ? guidedAny : source;

  const armBuckets = new Map<string, CatalogueVehicle[]>(orderedCountries.map((country) => [country, []]));
  const extraBuckets = new Map<string, CatalogueVehicle[]>(orderedCountries.map((country) => [country, []]));
  for (const { vehicle } of chosen) {
    if ((loadouts.get(vehicle.name)?.armCount ?? 0) > 0) armBuckets.get(vehicle.country)?.push(vehicle);
    else extraBuckets.get(vehicle.country)?.push(vehicle);
  }
  const shuffle = (bucket: CatalogueVehicle[]) => {
    for (let i = bucket.length - 1; i > 0; i--) {
      const j = pick(i + 1);
      const tmp = bucket[i]!;
      bucket[i] = bucket[j]!;
      bucket[j] = tmp;
    }
  };
  for (const bucket of armBuckets.values()) shuffle(bucket);
  for (const bucket of extraBuckets.values()) shuffle(bucket);
  const buckets = new Map<string, CatalogueVehicle[]>(orderedCountries.map((country) => [
    country,
    [...(armBuckets.get(country) ?? []), ...(extraBuckets.get(country) ?? [])],
  ]));

  const out: BotPoolEntry[] = [];
  for (let index = 0; out.length < query.limitPerType; index++) {
    let added = false;
    for (const country of orderedCountries) {
      const vehicle = buckets.get(country)?.[index];
      if (!vehicle) continue;
      const loadout = loadouts.get(vehicle.name);
      if (!loadout) continue;
      out.push({
        name: vehicle.name,
        country: stripCountryPrefix(vehicle.country),
        weight: 1,
        aircraftLoadout: loadout.loadout,
      });
      added = true;
      if (out.length >= query.limitPerType) break;
    }
    if (!added) break;
  }
  return { entries: out };
}
