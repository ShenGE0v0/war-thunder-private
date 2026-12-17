/**
 * Dataset: what the ground AI simulator (native/wto-ai-sim) needs of every ground vehicle model in
 * `aces.vromfs.bin`: chassis (speeds, power, turning, tracks or wheels, neutral steering), the
 * first primary gun (traverse speeds and limits, stabilizer, reload or rate of fire, belt) and its
 * shells. It reads the same fields the game's AI reads at spawn (game-ai/ground/
 * wto_ai_specs_common.das, wto_ai_weapon_profile_common.das), so a simulated vehicle gets the spec
 * the game would give it. Values the files do not hold (the hull's size) are estimated and marked.
 */
import type { BlkBlock } from '@wto/blk';
import type { Dataset, DatasetSource } from './dataset.ts';
import { boolField, numberField, stringField } from './blk-fields.ts';

const TANK_MODELS_PREFIX = 'gamedata/units/tankmodels/';

export interface SimShell {
  readonly name: string;
  readonly bulletType: string;
  readonly speedMps: number;
  readonly dragCx: number;
  readonly massKg: number;
  readonly caliberM: number;
  readonly isApfsds: boolean;
  /** Highest armour penetration the shell's tables give (mm). */
  readonly penMm: number;
}

export interface SimGun {
  readonly weapon: string;
  readonly speedYawDeg: number;
  readonly speedPitchDeg: number;
  /** Mount yaw and pitch limits (degrees, yaw relative to the hull, right positive as in the files). */
  readonly yawLimits: readonly [number, number];
  readonly pitchLimits: readonly [number, number];
  readonly hasVertStab: boolean;
  readonly isBelt: boolean;
  readonly isCannon: boolean;
  readonly isRocketOnly: boolean;
  /** Shots per second of an automatic gun; 0 when the file has none. */
  readonly shotFreq: number;
  /** The file's reloadTime (0 for most tank guns, whose interval is 1 / shotFreq). */
  readonly reloadSec: number;
  /** Seconds between two shots: reloadTime, else 1 / shotFreq. */
  readonly fireIntervalSec: number;
  /** Weapon dispersion cone from weapon blk maxDeltaAngle (degrees). */
  readonly gunSpreadDeg: number;
  /** Effective weapon/missile range (m). */
  readonly maxWeaponRangeM: number;
  readonly hasAtgm: boolean;
  readonly isGuidedAtgm: boolean;
  readonly ammo: number;
  /** The weapon's default shell first, then the other shells it can load. */
  readonly shells: readonly SimShell[];
}

export interface SimVehicleData {
  readonly name: string;
  /** typeMediumTank, typeLightTank, ... and wpcost unit class exp_tank, exp_SPAA, ... */
  readonly type: string;
  readonly expClass: string;
  readonly massT: number;
  readonly horsePowers: number;
  /** Top speeds from the gearbox (m/s), else from the file's maxFwdSpeed / maxRevSpeed. */
  readonly vMaxFwd: number;
  readonly vMaxRev: number;
  /** The file's maxFwdSpeed / maxRevSpeed (km/h) that the game's AI reads. */
  readonly fileFwdKmh: number;
  readonly fileRevKmh: number;
  readonly maxTurnDegSec: number;
  readonly tracked: boolean;
  /** Has a neutral gear (turns on the spot when tracked). */
  readonly neutralSteer: boolean;
  /** Estimated hull half length and half width (m) and gun height above the hull origin. */
  readonly halfLen: number;
  readonly halfWid: number;
  readonly gunHeight: number;
  readonly hullHeightM: number;
  readonly muzzleHeightM: number;
  readonly eyeHeightM: number;
  readonly hasAtgm: boolean;
  readonly isGuidedAtgm: boolean;
  readonly hasLaserRf: boolean;
  readonly hasOpticalRf: boolean;
  readonly hasApfsds: boolean;
  readonly bestShellSpeedMps: number;
  readonly bestShellDragCx: number;
  readonly sizeEstimated: true;
  readonly gun?: SimGun;
}

/** By the model file's name in lower case (the game's unit names differ in case). */
export type GroundSimVehicles = Readonly<Record<string, SimVehicleData>>;

export const groundSimVehicles: Dataset<GroundSimVehicles> = {
  id: 'ground-sim-vehicles',
  version: 2,
  extract(source: DatasetSource): GroundSimVehicles {
    const paths = source.listFiles('aces.vromfs.bin');
    const lower = new Map(paths.map((p) => [p.toLowerCase(), p]));
    const out: Record<string, SimVehicleData> = {};
    for (const path of paths) {
      const lp = path.toLowerCase();
      if (!lp.startsWith(TANK_MODELS_PREFIX) || !lp.endsWith('.blk') || lp.slice(TANK_MODELS_PREFIX.length).includes('/')) continue;
      const name = path.slice(TANK_MODELS_PREFIX.length, -4);
      const unit = source.readBlk('aces.vromfs.bin', path);
      if (stringField(unit, 'moveType') !== 'vehicle' && sub(unit, 'VehiclePhys') === undefined) continue;
      out[name] = vehicleData(source, lower, name, unit);
    }
    return out;
  },
};

function vehicleData(source: DatasetSource, lower: ReadonlyMap<string, string>, name: string, unit: BlkBlock): SimVehicleData {
  const phys = sub(unit, 'VehiclePhys');
  const mechanics = sub(phys, 'mechanics');
  const fileFwdKmh = numberField(unit, 'maxFwdSpeed') ?? 0;
  const fileRevKmh = numberField(unit, 'maxRevSpeed') ?? 0;
  const gear = gearboxSpeeds(phys);
  const massT = (numberField(sub(phys, 'Mass'), 'TakeOff') ?? numberField(unit, 'mass') ?? 30000) / 1000;
  const gunHeight = clamp(1.4 + 0.015 * massT, 1.4, 2.6);
  const muzzleHeightM = clamp(gunHeight, 1.35, 2.45);
  const hullHeightM = clamp(gunHeight * 0.62, 0.85, 1.45);
  const eyeHeightM = muzzleHeightM + 0.3;
  const atgmScan = scanAllWeapons(source, lower, unit);
  const gun = primaryGun(source, lower, unit, atgmScan);
  const rf = detectRangefinders(unit);
  const shells = gun?.shells ?? [];
  const bestShell = pickBestAntiArmorShell(shells);
  const firstShell = shells[0];
  return {
    name,
    type: stringField(unit, 'type') ?? '',
    expClass: stringField(unit, 'expClass') ?? '',
    massT,
    horsePowers: numberField(sub(phys, 'engine'), 'horsePowers') ?? 0,
    vMaxFwd: gear.fwd > 0 ? gear.fwd : fileFwdKmh / 3.6,
    vMaxRev: gear.rev > 0 ? gear.rev : fileRevKmh / 3.6,
    fileFwdKmh,
    fileRevKmh,
    maxTurnDegSec: numberField(unit, 'maxAngSpeed') ?? 30,
    tracked: boolField(mechanics, 'tracked') !== false,
    neutralSteer: (numberField(mechanics, 'neutralGearRatio') ?? 0) > 0,
    halfLen: clamp(2.0 + 0.045 * massT, 2.2, 5.0),
    halfWid: clamp(1.1 + 0.018 * massT, 1.1, 2.0),
    gunHeight,
    hullHeightM,
    muzzleHeightM,
    eyeHeightM,
    hasAtgm: atgmScan.hasAtgm || (gun?.hasAtgm ?? false),
    isGuidedAtgm: atgmScan.isGuidedAtgm || (gun?.isGuidedAtgm ?? false),
    hasLaserRf: rf.hasLaserRf,
    hasOpticalRf: rf.hasOpticalRf,
    hasApfsds: shells.some((s) => s.isApfsds),
    bestShellSpeedMps: bestShell?.speedMps ?? firstShell?.speedMps ?? 880,
    bestShellDragCx: bestShell?.dragCx ?? firstShell?.dragCx ?? 0.35,
    sizeEstimated: true,
    ...(gun ? { gun } : {}),
  };
}

function detectRangefinders(unit: BlkBlock): { hasLaserRf: boolean; hasOpticalRf: boolean } {
  let hasLaserRf = false;
  let hasOpticalRf = false;
  for (const mod of sub(unit, 'modifications')?.blocks ?? []) {
    const lowerName = mod.name.toLowerCase();
    if (lowerName.includes('laser_rangefinder')) hasLaserRf = true;
    else if (lowerName.includes('rangefinder')) hasOpticalRf = true;
  }
  return { hasLaserRf, hasOpticalRf };
}

function isAntiArmorShell(shell: SimShell): boolean {
  const bt = shell.bulletType;
  const isGuided = bt.includes('atgm') || bt.includes('sam');
  const isSoft = !isGuided && (bt.includes('he_frag') || bt.includes('hesh') || bt.includes('he_part') || bt.includes('heat'));
  const nonCombat = bt.includes('smoke') || bt.includes('practice') || bt.includes('shrapnel');
  return isGuided || (!isSoft && !nonCombat) || bt.includes('heat');
}

function pickBestAntiArmorShell(shells: readonly SimShell[]): SimShell | undefined {
  let best: SimShell | undefined;
  for (const s of shells) {
    if (!isAntiArmorShell(s)) continue;
    if (!best) {
      best = s;
      continue;
    }
    const betterTier = s.isApfsds && !best.isApfsds;
    const sameTier = s.isApfsds === best.isApfsds;
    if (betterTier || (sameTier && (s.penMm > best.penMm + 0.5 || (Math.abs(s.penMm - best.penMm) <= 0.5 && s.speedMps > best.speedMps)))) {
      best = s;
    }
  }
  return best;
}

/** Top speeds at the engine's maximum RPM in the highest forward and the lowest reverse gear. */
function gearboxSpeeds(phys: BlkBlock | undefined): { fwd: number; rev: number } {
  const engine = sub(phys, 'engine');
  const mechanics = sub(phys, 'mechanics');
  const rpm = numberField(engine, 'maxRPM') ?? 0;
  const radius = numberField(mechanics, 'driveGearRadius') ?? 0;
  const fixed = (numberField(mechanics, 'mainGearRatio') ?? 1) * (numberField(mechanics, 'sideGearRatio') ?? 1);
  const ratios = (sub(mechanics, 'gearRatios')?.params ?? [])
    .flatMap((p) => (p.value.type === 'real' || p.value.type === 'int' ? [p.value.value] : []));
  const wheel = (rpm / 60) * 2 * Math.PI * radius;
  const fwdRatio = Math.min(...ratios.filter((r) => r > 0.01));
  const revRatio = Math.min(...ratios.filter((r) => r < -0.01).map((r) => -r));
  const speed = (ratio: number): number => (Number.isFinite(ratio) && wheel > 0 && fixed > 0 ? clamp(wheel / (fixed * ratio), 0, 40) : 0);
  return { fwd: speed(fwdRatio), rev: speed(revRatio) };
}

interface WeaponAtgmScan {
  hasAtgm: boolean;
  isGuidedAtgm: boolean;
  maxGuidedRangeM: number;
}

function rocketBlockInfo(rocket: BlkBlock, outerBt: string): { isAtgm: boolean; isGuided: boolean; rangeM: number } {
  const bt = (stringField(rocket, 'bulletType') ?? outerBt).toLowerCase();
  const guidance = (stringField(rocket, 'guidanceType') ?? '').toLowerCase();
  const isGuided = boolField(rocket, 'operated') === true || boolField(rocket, 'guided') === true
    || guidance !== '' || bt.includes('atgm') || bt.includes('sam');
  const dLive = numberField(rocket, 'distToLive') ?? 0;
  const maxDist = numberField(rocket, 'maxDistance') ?? 0;
  const opDist = numberField(rocket, 'operatedDist') ?? 0;
  const rMax = numberField(rocket, 'rangeMax') ?? 0;
  const rangeM = dLive > 50 ? dLive : maxDist > 50 ? maxDist : opDist > 50 ? opDist : rMax;
  const cal = numberField(rocket, 'caliber') ?? 0;
  const isAtgm = isGuided || rangeM >= 1500 || cal >= 0.08;
  return { isAtgm, isGuided, rangeM };
}

function scanWeaponBlk(file: BlkBlock, scan: WeaponAtgmScan): number {
  const isRocketGun = boolField(file, 'rocketGun') === true;
  let primaryRange = 0;
  const visit = (blk: BlkBlock): void => {
    const bt = (stringField(blk, 'bulletType') ?? '').toLowerCase();
    if (bt.includes('atgm') || bt.includes('sam')) {
      scan.hasAtgm = true;
      scan.isGuidedAtgm = true;
    }
    const rocket = blk.name === 'rocket' ? blk : sub(blk, 'rocket');
    if (rocket !== undefined) {
      const info = rocketBlockInfo(rocket, bt);
      if (info.isAtgm || isRocketGun) scan.hasAtgm = true;
      if (info.isGuided) {
        scan.isGuidedAtgm = true;
        if (info.rangeM > 50) scan.maxGuidedRangeM = Math.max(scan.maxGuidedRangeM, clamp(info.rangeM, 500, 5000));
      }
      if (info.rangeM > 50 && primaryRange === 0) {
        primaryRange = info.isGuided ? clamp(info.rangeM, 500, 5000) : clamp(Math.min(info.rangeM, 2000), 300, 2000);
      }
    } else if (blk.name === 'bullet') {
      const bDist = numberField(blk, 'maxDistance') ?? 0;
      if (bDist > 50 && bDist < 2000 && primaryRange === 0) primaryRange = Math.max(200, bDist);
    }
  };
  for (const block of file.blocks) {
    if (block.name === 'bullet' || block.name === 'rocket') visit(block);
    for (const inner of block.blocks) {
      if (inner.name === 'bullet' || inner.name === 'rocket') visit(inner);
    }
  }
  return primaryRange;
}

/** Traverse all non-MG weapons in commonWeapons to detect secondary/special IFV ATGM launchers. */
function scanAllWeapons(source: DatasetSource, lower: ReadonlyMap<string, string>, unit: BlkBlock): WeaponAtgmScan {
  const scan: WeaponAtgmScan = { hasAtgm: false, isGuidedAtgm: false, maxGuidedRangeM: 0 };
  for (const weapon of sub(unit, 'commonWeapons')?.blocks ?? []) {
    if (weapon.name !== 'Weapon') continue;
    const blkPath = stringField(weapon, 'blk') ?? '';
    if (blkPath === '' || blkPath.includes('dummy_weapon') || blkPath.includes('machinegun')) continue;
    const packPath = lower.get(blkPath.toLowerCase());
    if (packPath !== undefined) scanWeaponBlk(source.readBlk('aces.vromfs.bin', packPath), scan);
  }
  return scan;
}

/** The first primary-group weapon that is neither a dummy nor a machine gun, as the game's AI picks it. */
function primaryGun(
  source: DatasetSource, lower: ReadonlyMap<string, string>, unit: BlkBlock, vehicleScan: WeaponAtgmScan,
): SimGun | undefined {
  for (const weapon of sub(unit, 'commonWeapons')?.blocks ?? []) {
    if (weapon.name !== 'Weapon') continue;
    const blkPath = stringField(weapon, 'blk') ?? '';
    const group = stringField(weapon, 'triggerGroup') ?? 'primary';
    if (group !== 'primary' || blkPath === '' || blkPath.includes('dummy_weapon') || blkPath.includes('machinegun')) continue;
    const packPath = lower.get(blkPath.toLowerCase());
    if (packPath === undefined) return undefined;
    return gunData(source.readBlk('aces.vromfs.bin', packPath), weapon, blkPath, vehicleScan);
  }
  return undefined;
}

function gunData(file: BlkBlock, mount: BlkBlock, blkPath: string, vehicleScan: WeaponAtgmScan): SimGun {
  const limits = sub(mount, 'limits');
  const localScan: WeaponAtgmScan = { hasAtgm: false, isGuidedAtgm: false, maxGuidedRangeM: 0 };
  const detectedRange = scanWeaponBlk(file, localScan);
  const shells: SimShell[] = [];
  const seen = new Set<string>();
  const add = (bullet: BlkBlock): void => {
    const shell = shellData(bullet);
    if (shell && !seen.has(shell.name)) {
      seen.add(shell.name);
      shells.push(shell);
    }
  };
  for (const block of file.blocks) if (block.name === 'bullet' || block.name === 'rocket') add(block);
  for (const block of file.blocks) {
    if (block.name === 'bullet' || block.name === 'rocket') continue;
    for (const inner of block.blocks) if (inner.name === 'bullet' || inner.name === 'rocket') add(inner);
  }
  const shotFreq = numberField(file, 'shotFreq') ?? 0;
  const reloadSec = numberField(file, 'reloadTime') ?? 0;
  const isBelt = boolField(mount, 'isBulletBelt') === true || boolField(file, 'isBulletBelt') === true;
  const isCannon = boolField(file, 'cannon') === true;
  const isRocketOnly = boolField(file, 'rocketGun') === true && !isCannon;
  const isAuto = !isRocketOnly && !localScan.isGuidedAtgm && (isBelt || (isCannon && shotFreq >= 1.5));
  const fireIntervalSec = isAuto && shotFreq > 0.01
    ? 1 / shotFreq
    : reloadSec > 0.05 ? reloadSec : shotFreq > 0.01 ? 1 / shotFreq : 6;
  const baseRange = detectedRange > 0 ? detectedRange : 2000;
  return {
    weapon: blkPath.replace(/^.*\//, '').replace(/\.blk$/i, ''),
    speedYawDeg: clamp(numberField(mount, 'speedYaw') ?? 24, 4, 120),
    speedPitchDeg: clamp(numberField(mount, 'speedPitch') ?? 8, 2, 90),
    yawLimits: pair(limits, 'yaw', [-180, 180]),
    pitchLimits: pair(limits, 'pitch', [-8, 20]),
    hasVertStab: boolField(sub(mount, 'gunStabilizer'), 'hasVertical') === true,
    isBelt,
    isCannon,
    isRocketOnly,
    shotFreq,
    reloadSec,
    fireIntervalSec,
    gunSpreadDeg: clamp(numberField(file, 'maxDeltaAngle') ?? 0.04, 0.01, 0.45),
    maxWeaponRangeM: Math.max(baseRange, vehicleScan.maxGuidedRangeM),
    hasAtgm: isRocketOnly || localScan.hasAtgm,
    isGuidedAtgm: localScan.isGuidedAtgm,
    ammo: Math.trunc(numberField(mount, 'bullets') ?? 0),
    shells,
  };
}

/** A shell or rocket/ATGM projectile as wto_specs_load reads it. */
function shellData(bullet: BlkBlock): SimShell | undefined {
  const rocket = bullet.name === 'rocket' ? bullet : sub(bullet, 'rocket');
  if (rocket !== undefined) {
    const outerBt = (stringField(bullet, 'bulletType') ?? '').toLowerCase();
    const info = rocketBlockInfo(rocket, outerBt);
    const rawSpd = Math.max(
      numberField(rocket, 'maxSpeed') ?? 0,
      numberField(rocket, 'endSpeed') ?? 0,
      numberField(rocket, 'startSpeed') ?? 0,
      numberField(bullet, 'speed') ?? 0,
    );
    const speedMps = clamp(Math.max(180, rawSpd), 180, 2600);
    const bt = (stringField(bullet, 'bulletType') ?? stringField(rocket, 'bulletType') ?? '').toLowerCase();
    const bulletType = bt !== '' ? bt : (info.isGuided ? 'atgm_tank' : 'rocket_tank');
    const cal = numberField(bullet, 'caliber') ?? numberField(rocket, 'caliber') ?? 0.12;
    return {
      name: stringField(bullet, 'bulletName') ?? stringField(rocket, 'bulletName') ?? 'rocket_default',
      bulletType,
      speedMps,
      dragCx: info.isGuided ? 0 : clamp(numberField(rocket, 'dragCx') ?? numberField(bullet, 'Cx') ?? 0.35, 0.05, 1.5),
      massKg: clamp(numberField(bullet, 'mass') ?? numberField(rocket, 'mass') ?? 15, 0.05, 250),
      caliberM: clamp(cal, 0.005, 0.4),
      isApfsds: bulletType.includes('apds_fs'),
      penMm: Math.max(maxPenetration(bullet), maxPenetration(rocket), info.isGuided ? 350 : 0),
    };
  }
  const speedMps = numberField(bullet, 'speed') ?? 0;
  if (speedMps <= 80 || speedMps >= 2600) return undefined;
  const ballistic = numberField(bullet, 'ballisticCaliber') ?? 0;
  const bulletType = (stringField(bullet, 'bulletType') ?? '').toLowerCase();
  return {
    name: stringField(bullet, 'bulletName') ?? '',
    bulletType,
    speedMps,
    dragCx: clamp(numberField(bullet, 'Cx') ?? 0.35, 0.05, 1.5),
    massKg: clamp(numberField(bullet, 'mass') ?? 10, 0.05, 250),
    caliberM: clamp(ballistic > 0.002 ? ballistic : numberField(bullet, 'caliber') ?? 0.09, 0.005, 0.4),
    isApfsds: bulletType.includes('apds_fs'),
    penMm: maxPenetration(bullet),
  };
}

/**
 * Highest penetration (mm): shaped-charge armorPower, the armorpower table, Lanz-Odermatt
 * long-rod APFSDS working length, or De Marre full-calibre kinetic coefficients.
 */
function maxPenetration(bullet: BlkBlock): number {
  let best = numberField(sub(bullet, 'cumulativeDamage'), 'armorPower') ?? 0;
  const kinetic = sub(sub(bullet, 'damage'), 'kinetic');
  const k = numberField(kinetic, 'demarrePenetrationK');
  const speed = numberField(bullet, 'speed') ?? 0;
  const mass = numberField(bullet, 'mass') ?? 0;
  const caliberMm = (numberField(bullet, 'caliber') ?? 0) * 1000;
  if (k !== undefined && speed > 0 && mass > 0 && caliberMm > 0) {
    const speedPow = numberField(kinetic, 'demarreSpeedPow') ?? 1.43;
    const massPow = numberField(kinetic, 'demarreMassPow') ?? 0.71;
    const caliberPow = numberField(kinetic, 'demarreCaliberPow') ?? 1.07;
    best = Math.max(best, k * 100 * (speed / 1900) ** speedPow * mass ** massPow / (caliberMm / 100) ** caliberPow);
  }
  const workLen = numberField(kinetic, 'lanzOdermattWorkingLength')
    ?? numberField(kinetic, 'WorkingLength')
    ?? numberField(kinetic, 'Length')
    ?? 0;
  const bt = (stringField(bullet, 'bulletType') ?? '').toLowerCase();
  if (workLen > 0 && speed > 0) {
    const density = numberField(kinetic, 'lanzOdermattDensity') ?? numberField(kinetic, 'Density') ?? 17000;
    best = Math.max(best, workLen * Math.sqrt(density / 7850) * (speed / 1700) * 0.65);
  } else if (bt.includes('apds_fs') && best <= 0 && speed > 0) {
    best = speed * 0.24;
  }
  const table = sub(bullet, 'armorpower');
  for (const param of table?.params ?? []) {
    if (param.value.type === 'real' || param.value.type === 'int') best = Math.max(best, param.value.value);
    if (param.value.type === 'point2') best = Math.max(best, param.value.value[0]);
  }
  return best;
}

function pair(block: BlkBlock | undefined, name: string, fallback: readonly [number, number]): readonly [number, number] {
  const param = block?.params.find((p) => p.name === name);
  return param?.value.type === 'point2' ? [param.value.value[0], param.value.value[1]] : fallback;
}

function sub(block: BlkBlock | undefined, name: string): BlkBlock | undefined {
  return block?.blocks.find((child) => child.name === name);
}

function clamp(v: number, lo: number, hi: number): number {
  return Math.min(hi, Math.max(lo, v));
}
