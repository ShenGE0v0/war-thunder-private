/** Choose a stock combat preset when the native default carries no suitable armament. */
import type { FlightModelPreset, FlightModelPresets } from '../game-data/datasets/flight-model-presets.ts';
import type { CatalogueVehicle } from '../game-data/datasets/vehicle-catalogue.ts';
import type { EquipmentCatalogue } from '../modifications/equipment-catalogue.ts';
import { vehicleTypeOfClass } from '../research/vehicle-types.ts';

const AIR_WEAPONS = new Set(['aam', 'additional gun', 'cannon', 'machine gun']);
const STRIKE_WEAPONS = new Set(['bombs', 'guided bombs', 'rockets', 'atgm', 'torpedoes']);

export interface BotAircraftLoadout {
  readonly preset: string;
  readonly modifications: readonly string[];
}

/** A ground-battle interceptor's selected stock loadout and the armament it actually carries. */
export interface GroundInterceptorLoadout {
  readonly loadout: BotAircraftLoadout;
  readonly aamActiveRadar: number;
  readonly aamInfrared: number;
  readonly twoPlusTwo: boolean;
}

export type GroundInterceptorLoadouts = ReadonlyMap<string, GroundInterceptorLoadout>;

/** A ground-battle SEAD / strike aircraft's selected stock loadout and ordnance breakdown. */
export interface GroundSeadLoadout {
  readonly loadout: BotAircraftLoadout;
  readonly armCount: number;
  readonly atgmCount: number;
  readonly guidedBombCount: number;
  readonly rocketCount: number;
  readonly bombCount: number;
}

export type GroundSeadLoadouts = ReadonlyMap<string, GroundSeadLoadout>;

export function selectBotAircraftLoadouts(
  vehicles: readonly CatalogueVehicle[], models: FlightModelPresets, equipment: EquipmentCatalogue,
): ReadonlyMap<string, BotAircraftLoadout> {
  const result = new Map<string, BotAircraftLoadout>();
  for (const vehicle of vehicles) {
    if (vehicleTypeOfClass(vehicle.unitClass) !== 'Aircraft') continue;
    const presets = models[vehicle.name.toLowerCase()]?.filter((preset) => !preset.auxiliary);
    if (!presets?.length) continue;
    const loadout = chooseLoadout(vehicle, presets, equipment);
    if (loadout !== undefined) result.set(vehicle.name, loadout);
  }
  return result;
}

/**
 * Stock fighter loadouts for Ground RB interceptors: no bombs/rockets/ATGMs/torpedoes and no
 * missile-count cap. The WTO top-tier mixed preset (latest active-radar missiles plus at least
 * two infrared dogfight missiles) is preferred. Without one, the clean preset with the most
 * air-to-air missiles wins, active-radar count breaking ties; older eras fall back to their
 * best clean preset (or the gun-only default).
 */
export function selectGroundInterceptorLoadouts(
  vehicles: readonly CatalogueVehicle[],
  models: FlightModelPresets,
  equipment: EquipmentCatalogue,
): GroundInterceptorLoadouts {
  const result = new Map<string, GroundInterceptorLoadout>();
  for (const vehicle of vehicles) {
    if (vehicle.unitClass !== 'exp_fighter') continue;
    const presets = models[vehicle.name.toLowerCase()]?.filter((preset) => !preset.auxiliary);
    if (!presets?.length) continue;
    const chosen = chooseGroundInterceptorLoadout(vehicle, presets, equipment);
    if (chosen !== undefined) result.set(vehicle.name, chosen);
  }
  return result;
}

function chooseGroundInterceptorLoadout(
  vehicle: CatalogueVehicle,
  presets: readonly FlightModelPreset[],
  equipment: EquipmentCatalogue,
): GroundInterceptorLoadout | undefined {
  const candidates = presets
    .filter((preset) => !preset.groundStores)
    .map((preset, index) => ({
      preset,
      index,
      mixed: preset.name.endsWith('_wto_top_mix'),
      twoPlusTwo: preset.aamActiveRadar === 2 && preset.aamInfrared === 2,
      modifications: requiredModifications(vehicle.name, preset, equipment),
    }));
  candidates.sort((a, b) =>
    Number(b.mixed) - Number(a.mixed)
    || (b.preset.aamActiveRadar + b.preset.aamInfrared) - (a.preset.aamActiveRadar + a.preset.aamInfrared)
    || b.preset.aamActiveRadar - a.preset.aamActiveRadar
    || b.preset.aamInfrared - a.preset.aamInfrared
    || a.modifications.length - b.modifications.length
    || a.index - b.index);
  const chosen = candidates[0];
  if (chosen === undefined) return undefined;
  return {
    loadout: { preset: chosen.preset.name, modifications: chosen.modifications },
    aamActiveRadar: chosen.preset.aamActiveRadar,
    aamInfrared: chosen.preset.aamInfrared,
    twoPlusTwo: chosen.twoPlusTwo,
  };
}

/**
 * Stock SEAD / strike loadouts for Ground RB air-defence suppression waves (exp_assault and
 * exp_fighter). Prefers presets carrying real anti-radiation missiles (armCount > 0), then guided
 * stand-off munitions (ATGM / guided bombs), and falls back to rockets/bombs in older eras.
 */
export function selectGroundSeadLoadouts(
  vehicles: readonly CatalogueVehicle[],
  models: FlightModelPresets,
  equipment: EquipmentCatalogue,
): GroundSeadLoadouts {
  const result = new Map<string, GroundSeadLoadout>();
  for (const vehicle of vehicles) {
    if (vehicle.unitClass !== 'exp_assault' && vehicle.unitClass !== 'exp_fighter') continue;
    const presets = models[vehicle.name.toLowerCase()]?.filter((preset) => !preset.auxiliary);
    if (!presets?.length) continue;
    const chosen = chooseGroundSeadLoadout(vehicle, presets, equipment);
    if (chosen !== undefined) result.set(vehicle.name, chosen);
  }
  return result;
}

function chooseGroundSeadLoadout(
  vehicle: CatalogueVehicle,
  presets: readonly FlightModelPreset[],
  equipment: EquipmentCatalogue,
): GroundSeadLoadout | undefined {
  const candidates = presets
    .filter((preset) =>
      preset.armCount > 0
      || preset.atgmCount > 0
      || preset.guidedBombCount > 0
      || preset.rocketCount > 0
      || preset.bombCount > 0)
    .map((preset, index) => ({
      preset,
      index,
      hasArm: preset.armCount > 0,
      hasTwoArm: preset.armCount >= 2,
      guided: preset.atgmCount + preset.guidedBombCount,
      unguided: preset.rocketCount + preset.bombCount,
      modifications: requiredModifications(vehicle.name, preset, equipment),
    }));
  if (candidates.length === 0) return undefined;
  candidates.sort((a, b) =>
    Number(b.hasArm) - Number(a.hasArm)
    || Number(b.hasTwoArm) - Number(a.hasTwoArm)
    || Number(b.guided > 0) - Number(a.guided > 0)
    || b.preset.armCount - a.preset.armCount
    || b.guided - a.guided
    || a.modifications.length - b.modifications.length
    || b.unguided - a.unguided
    || a.index - b.index);
  const chosen = candidates[0]!;
  return {
    loadout: { preset: chosen.preset.name, modifications: chosen.modifications },
    armCount: chosen.preset.armCount,
    atgmCount: chosen.preset.atgmCount,
    guidedBombCount: chosen.preset.guidedBombCount,
    rocketCount: chosen.preset.rocketCount,
    bombCount: chosen.preset.bombCount,
  };
}

function chooseLoadout(
  vehicle: CatalogueVehicle, presets: readonly FlightModelPreset[], equipment: EquipmentCatalogue,
): BotAircraftLoadout | undefined {
  const priorities = vehicle.unitClass === 'exp_fighter' ? [AIR_WEAPONS] : [STRIKE_WEAPONS, AIR_WEAPONS];
  const stockDefault = presets[0];
  if (!stockDefault || priorities.some((group) => carriesWeapons(stockDefault, group))) return undefined;

  for (const group of priorities) {
    const candidates = presets.filter((preset) => carriesWeapons(preset, group)).map((preset) => ({
      preset: preset.name,
      modifications: requiredModifications(vehicle.name, preset, equipment),
    }));
    if (candidates.length > 0) {
      return candidates.find((candidate) => candidate.modifications.length === 0) ?? candidates[0];
    }
  }
  return undefined;
}

function carriesWeapons(preset: FlightModelPreset, group: ReadonlySet<string>): boolean {
  return preset.triggers.some((trigger) => group.has(trigger));
}

function requiredModifications(
  vehicle: string, preset: FlightModelPreset, equipment: EquipmentCatalogue,
): string[] {
  const requirements = new Set([...preset.requires, ...(equipment.weapon(vehicle, preset.name)?.requires ?? [])]);
  for (const name of requirements) {
    for (const prerequisite of equipment.modification(vehicle, name)?.requires ?? []) {
      requirements.add(prerequisite);
    }
  }
  return [...requirements];
}
