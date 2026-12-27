/**
 * Offline AI tank spawn ammunition selector:
 * - Total carried rounds follow the vehicle's first-stage / autoloader ready rack, topped up
 *   when below the configured threshold (clamped to main gun capacity).
 * - Primary shell prefers legal APFSDS (100% APFSDS for APFSDS-capable cannons; full belt for
 *   APFSDS-capable non-SPAA autocannons/IFVs, topped up with the best non-APFSDS anti-armor belt
 *   only when capped by maxToRespawn).
 * - Secondary shell carries a small share of HE / HEAT / HESH only for non-APFSDS cannons.
 * - Non-APFSDS automatic cannons keep the stock full load: a ready-rack sized load would empty
 *   them in a couple of bursts.
 */
import type { GroundAiLoadoutConfig } from '@wto/patcher';
import type { TankAmmoProfile, TankBotAmmoData, TankShellChoice } from '../game-data/datasets/tank-bot-ammo.ts';
import type { CatalogueVehicle } from '../game-data/datasets/vehicle-catalogue.ts';
import type { ModificationFacts } from '../game-data/datasets/vehicle-equipment.ts';
import type { EquipmentCatalogue } from '../modifications/equipment-catalogue.ts';
import { vehicleTypeOfClass } from '../research/vehicle-types.ts';

export interface BotTankBulletSlot {
  readonly modName: string;
  readonly count: number;
}

export interface BotTankWeaponAmmo {
  readonly weaponName: string;
  readonly bullets: readonly BotTankBulletSlot[];
}

export interface BotTankLoadout {
  readonly primary?: BotTankWeaponAmmo;
  readonly secondaryMissile?: BotTankWeaponAmmo;
  readonly modifications: readonly string[];
}

interface SelectedWeaponAmmo extends BotTankWeaponAmmo {
  readonly modifications: readonly string[];
}

export function selectBotTankLoadouts(
  vehicles: readonly CatalogueVehicle[],
  ammoData: TankBotAmmoData,
  config: GroundAiLoadoutConfig,
  automaticMinShotsPerSec: number,
  equipment?: EquipmentCatalogue,
): ReadonlyMap<string, BotTankLoadout> {
  const result = new Map<string, BotTankLoadout>();
  for (const vehicle of vehicles) {
    if (vehicleTypeOfClass(vehicle.unitClass) !== 'Tank') continue;
    const rfMods = collectRangefinderMods(equipment?.vehicle(vehicle.name)?.modifications);
    const ammo = vehicle.unitClass === 'exp_SPAA' ? undefined : ammoData[vehicle.name];
    const profile = ammo?.primary;
    const primary = profile
      ? (isAutomaticGun(profile, automaticMinShotsPerSec)
        ? chooseAutocannonApfsdsLoadout(profile)
        : chooseTankLoadout(profile, config, computeCarriedRounds(profile, config)))
      : undefined;
    const secondary = ammo?.secondaryMissile;
    const secondaryMissile = secondary ? chooseTankLoadout(secondary, config, secondary.maxBullets) : undefined;
    const modifications = [...new Set([
      ...rfMods, ...(primary?.modifications ?? []), ...(secondaryMissile?.modifications ?? []),
    ])].sort();
    if (primary || secondaryMissile || modifications.length > 0) {
      result.set(vehicle.name, {
        ...(primary && { primary }), ...(secondaryMissile && { secondaryMissile }), modifications,
      });
    }
  }
  return result;
}

function isAutomaticGun(profile: TankAmmoProfile, minShotsPerSec: number): boolean {
  // Many 20-30mm autocannon mounts are WTMachineGun (cannon=false); rate of fire is the reliable signal.
  return profile.isBelt || profile.shotsPerSec >= minShotsPerSec;
}

function chooseTankLoadout(
  profile: TankAmmoProfile,
  config: GroundAiLoadoutConfig,
  totalRounds: number,
): SelectedWeaponAmmo | undefined {
  const combatShells = profile.shells.filter((shell) => !isNonCombatShell(shell.bulletType));
  if (combatShells.length === 0) return undefined;

  // Rank every combat shell together: APFSDS (tier 5) outranks gun-launched ATGMs (tier 4),
  // so modern tanks carry APFSDS as their primary shell. Missile-only carriers still
  // fall through to a guided primary and use the missile split below.
  const primary = pickPrimaryShell(combatShells);
  if (!primary) return undefined;
  if (totalRounds <= 0) return undefined;

  if (isApfsdsShell(primary.bulletType)) {
    return buildApfsdsLoadout(profile.weaponName, combatShells, primary, totalRounds);
  }

  const secondary = primary.guided
    ? pickPrimaryShell(combatShells.filter((shell) => !shell.guided))
    : pickSecondaryShell(combatShells, primary);
  const bullets = primary.guided
    ? splitMissileRounds(primary, secondary, totalRounds, config)
    : splitRounds(primary, secondary, totalRounds, config);
  return finalizeWeaponAmmo(profile.weaponName, bullets, combatShells);
}

function chooseAutocannonApfsdsLoadout(profile: TankAmmoProfile): SelectedWeaponAmmo | undefined {
  const apfsdsShells = profile.shells.filter((shell) => !isNonCombatShell(shell.bulletType) && isApfsdsShell(shell.bulletType));
  if (apfsdsShells.length === 0 || profile.maxBullets <= 0) return undefined;
  const combatShells = profile.shells.filter((shell) => !isNonCombatShell(shell.bulletType));
  const primary = pickPrimaryShell(apfsdsShells);
  if (!primary) return undefined;
  return buildApfsdsLoadout(profile.weaponName, combatShells, primary, profile.maxBullets);
}

function roundsToPacks(rounds: number, shell: TankShellChoice): number {
  const perPack = Math.max(1, shell.ammoCount ?? 1);
  const packs = Math.max(1, Math.floor(rounds / perPack));
  return shell.maxToRespawn !== undefined ? Math.min(packs, shell.maxToRespawn) : packs;
}

function buildApfsdsLoadout(
  weaponName: string,
  combatShells: readonly TankShellChoice[],
  primary: TankShellChoice,
  totalRounds: number,
): SelectedWeaponAmmo {
  const primaryPerPack = Math.max(1, primary.ammoCount ?? 1);
  const primaryCount = roundsToPacks(totalRounds, primary);
  const bullets: BotTankBulletSlot[] = [{ modName: primary.modName, count: primaryCount }];
  const remainingRounds = totalRounds - primaryCount * primaryPerPack;
  if (remainingRounds > 0) {
    const fallback = pickPrimaryShell(combatShells.filter((shell) => shell.modName !== primary.modName && !shell.guided));
    if (fallback && remainingRounds >= Math.max(1, fallback.ammoCount ?? 1)) {
      const fallbackCount = roundsToPacks(remainingRounds, fallback);
      if (fallbackCount > 0) {
        bullets.push({ modName: fallback.modName, count: fallbackCount });
      }
    }
  }
  return finalizeWeaponAmmo(weaponName, bullets, combatShells);
}

function finalizeWeaponAmmo(
  weaponName: string,
  bullets: readonly BotTankBulletSlot[],
  combatShells: readonly TankShellChoice[],
): SelectedWeaponAmmo {
  const modSet = new Set<string>();
  for (const slot of bullets) {
    const chosen = combatShells.find((shell) => shell.modName === slot.modName);
    if (!chosen) continue;
    if (chosen.modName) modSet.add(chosen.modName);
    for (const req of chosen.requires) modSet.add(req);
  }
  return {
    weaponName,
    bullets,
    modifications: [...modSet].sort(),
  };
}

function splitMissileRounds(
  missile: TankShellChoice,
  fallback: TankShellChoice | undefined,
  totalRounds: number,
  config: GroundAiLoadoutConfig,
): BotTankBulletSlot[] {
  const preferred = splitRounds(missile, fallback, totalRounds, config)[0]!.count;
  const missileCount = roundsToPacks(preferred, missile);
  const remainingRounds = totalRounds - missileCount * Math.max(1, missile.ammoCount ?? 1);
  const fallbackCount = fallback && remainingRounds >= Math.max(1, fallback.ammoCount ?? 1)
    ? roundsToPacks(remainingRounds, fallback)
    : 0;
  return [
    { modName: missile.modName, count: missileCount },
    ...(fallback && fallbackCount > 0 ? [{ modName: fallback.modName, count: fallbackCount }] : []),
  ];
}

function collectRangefinderMods(modifications: readonly ModificationFacts[] | undefined): string[] {
  if (!modifications || modifications.length === 0) return [];
  const byName = new Map(modifications.map((mod) => [mod.name, mod]));
  const out = new Set<string>();
  const queue: string[] = [];
  for (const mod of modifications) {
    if (!mod.ammunition && isRangefinderMod(mod.name)) {
      out.add(mod.name);
      queue.push(...mod.requires);
    }
  }
  while (queue.length > 0) {
    const req = queue.pop()!;
    if (!req || out.has(req)) continue;
    out.add(req);
    const parent = byName.get(req);
    if (parent) queue.push(...parent.requires);
  }
  return [...out].sort();
}

function isRangefinderMod(name: string): boolean {
  const lower = name.toLowerCase();
  if (lower.includes('ship_')) return false;
  return lower === 'tank_laser_rangefinder'
    || lower === 'modern_tank_laser_rangefinder'
    || lower === 'tank_rangefinder'
    || lower.includes('laser_rangefinder')
    || lower.includes('rangefinder');
}

function computeCarriedRounds(profile: TankAmmoProfile, config: GroundAiLoadoutConfig): number {
  const want = profile.readyRack >= config.lowReadyRackThreshold
    ? profile.readyRack
    : config.topUpAmmoCount;
  return Math.max(1, Math.min(want, profile.maxBullets));
}

function pickPrimaryShell(shells: readonly TankShellChoice[]): TankShellChoice | undefined {
  const ranked = [...shells].sort((a, b) => compareAntiArmor(a, b));
  return ranked[0];
}

function compareAntiArmor(a: TankShellChoice, b: TankShellChoice): number {
  const tierA = antiArmorTier(a.bulletType);
  const tierB = antiArmorTier(b.bulletType);
  if (tierA !== tierB) return tierB - tierA;
  const scoreA = a.pen500Mm + (isApheFamily(a.bulletType) ? 12 : 0);
  const scoreB = b.pen500Mm + (isApheFamily(b.bulletType) ? 12 : 0);
  if (scoreA !== scoreB) return scoreB - scoreA;
  if (a.speedMps !== b.speedMps) return b.speedMps - a.speedMps;
  return a.modName.localeCompare(b.modName);
}

function antiArmorTier(bulletType: string): number {
  if (bulletType.includes('apds_fs')) return 5;
  if (bulletType.includes('atgm')) return 4;
  if (bulletType.includes('apds')) return 3;
  if (bulletType.includes('heat') || isApheFamily(bulletType) || bulletType.startsWith('ap')) return 2;
  if (bulletType.includes('hesh')) return 1;
  return 0;
}

function pickSecondaryShell(shells: readonly TankShellChoice[], primary: TankShellChoice): TankShellChoice | undefined {
  const candidates = shells.filter((shell) => shell.modName !== primary.modName && isSoftTargetShell(shell.bulletType));
  if (candidates.length === 0) return undefined;
  return [...candidates].sort((a, b) => {
    const heA = a.bulletType.includes('he_frag') ? 2 : (a.bulletType.includes('hesh') ? 1 : 0);
    const heB = b.bulletType.includes('he_frag') ? 2 : (b.bulletType.includes('hesh') ? 1 : 0);
    if (heA !== heB) return heB - heA;
    if (a.speedMps !== b.speedMps) return b.speedMps - a.speedMps;
    return a.modName.localeCompare(b.modName);
  })[0];
}

function splitRounds(
  primary: TankShellChoice,
  secondary: TankShellChoice | undefined,
  totalRounds: number,
  config: GroundAiLoadoutConfig,
): BotTankBulletSlot[] {
  if (!secondary || config.primaryAmmoPct >= 100 || config.secondaryMinRounds <= 0 || totalRounds < config.secondaryMinRounds * 2 + 2) {
    return [{ modName: primary.modName, count: totalRounds }];
  }
  const wantSec = Math.round((totalRounds * (100 - config.primaryAmmoPct)) / 100);
  const secCount = Math.min(totalRounds - 1, Math.max(config.secondaryMinRounds, wantSec));
  const priCount = totalRounds - secCount;
  return [
    { modName: primary.modName, count: priCount },
    { modName: secondary.modName, count: secCount },
  ];
}

function isApfsdsShell(bulletType: string): boolean {
  return bulletType.includes('apds_fs');
}

function isNonCombatShell(bulletType: string): boolean {
  return bulletType.includes('smoke') || bulletType.includes('practice') || bulletType.includes('shrapnel');
}

function isSoftTargetShell(bulletType: string): boolean {
  return bulletType.includes('he_frag') || bulletType.includes('hesh') || bulletType.includes('heat');
}

function isApheFamily(bulletType: string): boolean {
  return bulletType.includes('aphe') || bulletType.includes('apcbc') || bulletType.includes('apbc');
}
