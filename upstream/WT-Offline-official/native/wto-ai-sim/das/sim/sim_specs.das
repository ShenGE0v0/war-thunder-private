// The AI's vehicle spec of a simulated vehicle, from its model's game data by the rules the game's
// AI applies at spawn (game-ai/ground/wto_ai_specs_common.das, wto_ai_weapon_profile_common.das):
// role from the unit type and class, speeds from the file clamped and capped by the physical top
// speed, neutral steering only on tracks, turret speeds and stabilizer of the first primary gun,
// automatic when belt-fed or firing at least WTO_AI_FC_AC_MIN_RATE_HZ, and its shell profiles.
// Keep it in step with those modules.
options indenting = 2
module sim_specs shared public

require math
require strings
require ecs
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_estimate_common
require %wtosim.sim_scenario

def sim_role_of(d : SimVehicleDef) : int
  if d.unitType == "typeSPAA" || d.expClass == "exp_SPAA"
    return WTO_ROLE_SPAA
  if d.unitType == "typeTankDestroyer" || d.expClass == "exp_tank_destroyer"
    return WTO_ROLE_TD
  if d.unitType == "typeHeavyTank" || d.expClass == "exp_heavy_tank"
    return WTO_ROLE_HEAVY
  if d.unitType == "typeLightTank" || d.isLightTank
    return WTO_ROLE_LIGHT
  return WTO_ROLE_MEDIUM

def sim_is_soft_shell(bulletType : string) : bool
  return find(bulletType, "he_frag") >= 0 || find(bulletType, "hesh") >= 0 || find(bulletType, "he_part") >= 0 || find(bulletType, "heat") >= 0

def sim_is_anti_armor(bulletType : string) : bool
  let nonCombat = find(bulletType, "smoke") >= 0 || find(bulletType, "practice") >= 0 || find(bulletType, "shrapnel") >= 0
  return !sim_is_soft_shell(bulletType) && !nonCombat || find(bulletType, "heat") >= 0

def private add_shells(d : SimVehicleDef; var spec : WtoVehicleSpec)
  spec.shellCount = 0
  for s in d.shells
    if spec.shellCount == 0
      spec.muzzleSpeedMps = s.speedMps
      spec.shellDragCx = s.dragCx
      spec.shellMassKg = s.massKg
      spec.shellCaliberM = s.caliberM
    if s.name == "" || spec.shellCount >= WTO_MAX_SHELL_PROFILES
      continue
    let idx = spec.shellCount
    let isAtgmShell = find(s.bulletType, "atgm") >= 0 || find(s.bulletType, "sam") >= 0
    let isApfsds = s.isApfsds || find(s.bulletType, "apds_fs") >= 0
    spec.hasApfsds = spec.hasApfsds || isApfsds
    if isAtgmShell || find(s.bulletType, "rocket") >= 0
      spec.hasAtgm = true
    if isAtgmShell || (spec.hasAtgm && s.dragCx <= 0.01)
      spec.isGuidedAtgm = true
      spec.maxWeaponRangeM = max(spec.maxWeaponRangeM, 3500.0)
    spec.shells[idx].nameHash = ecs_hash(s.name)
    spec.shells[idx].speedMps = s.speedMps
    spec.shells[idx].dragCx = s.dragCx
    spec.shells[idx].massKg = s.massKg
    spec.shells[idx].caliberM = s.caliberM
    spec.shells[idx].isSoftShell = sim_is_soft_shell(s.bulletType)
    spec.shells[idx].isAntiArmor = isAtgmShell || sim_is_anti_armor(s.bulletType)
    spec.shells[idx].isApfsds = isApfsds
    spec.shells[idx].penMm = s.penMm
    spec.shellCount = idx + 1

def private estimate_spread_deg(d : SimVehicleDef; spec : WtoVehicleSpec) : float
  if spec.isAutocannon
    return clamp(0.05 + d.gun.shotFreq * 0.012, 0.08, 0.22)
  if spec.isGuidedAtgm || spec.isPureLauncher
    return 0.06
  if spec.muzzleSpeedMps >= 1000.0
    return 0.028
  if spec.muzzleSpeedMps < 700.0
    return 0.075
  return 0.04

def private apply_gun_def(d : SimVehicleDef; var spec : WtoVehicleSpec)
  spec.turretYawSpd = d.gun.speedYawDeg
  spec.turretPitchSpd = d.gun.speedPitchDeg
  spec.hasVertStab = d.gun.hasVertStab
  spec.isPureLauncher = d.gun.isRocketOnly
  spec.hasAtgm = spec.hasAtgm || d.gun.isRocketOnly
  spec.hasTurret = (d.gun.yawLimits.y - d.gun.yawLimits.x) > WTO_AI_TURRET_FIXED_MOUNT_SPAN_DEG
  spec.reloadSec = d.gun.reloadSec > 0.05 ? d.gun.reloadSec : (d.gun.fireIntervalSec > 0.05 ? d.gun.fireIntervalSec : 6.0)
  add_shells(d, spec)
  wto_finalize_best_shell(spec)
  spec.isAutocannon = !d.gun.isRocketOnly && !spec.isGuidedAtgm && (d.gun.isBelt || (d.gun.isCannon && d.gun.shotFreq >= WTO_AI_FC_AC_MIN_RATE_HZ))
  spec.gunSpreadDeg = d.gunSpreadDeg > 1.0e-4 ? d.gunSpreadDeg : estimate_spread_deg(d, spec)
  if spec.isPureLauncher && !spec.isGuidedAtgm
    spec.maxWeaponRangeM = 1500.0

def sim_spec_from_def(d : SimVehicleDef; var spec : WtoVehicleSpec)
  spec = WtoVehicleSpec()
  spec.role = sim_role_of(d)
  spec.hasLaserRf = d.hasLaserRf
  spec.hasOpticalRf = d.hasOpticalRf
  spec.hasApfsds = d.hasApfsds
  if d.fileFwdKmh > 5.0
    spec.vMaxFwd = clamp(d.fileFwdKmh / 3.6, 4.0, 28.0)
  if d.fileRevKmh > 1.0
    spec.vMaxRev = clamp(d.fileRevKmh / 3.6, 1.0, 16.0)
  if d.vMaxFwd > 1.5
    spec.vMaxFwd = min(spec.vMaxFwd, d.vMaxFwd)
  spec.isTracked = d.tracked
  spec.canPivot = d.neutralSteer && d.tracked
  spec.halfLen = d.halfLen + 0.15
  spec.halfWid = d.halfWid + 0.18
  let gh = d.gunHeight > 0.5 ? d.gunHeight : 1.85
  spec.muzzleHeightM = d.muzzleHeightM > 0.2 ? d.muzzleHeightM : clamp(gh, 1.35, 2.45)
  spec.hullHeightM = d.hullHeightM > 0.2 ? d.hullHeightM : clamp(gh * 0.62, 0.85, 1.45)
  spec.eyeHeightM = d.eyeHeightM > 0.2 ? d.eyeHeightM : (spec.muzzleHeightM + 0.30)
  if d.isGuidedAtgm
    spec.isGuidedAtgm = true
    spec.hasAtgm = true
  if d.hasGun
    apply_gun_def(d, spec)
  else
    if d.gunSpreadDeg > 1.0e-4
      spec.gunSpreadDeg = d.gunSpreadDeg
    wto_finalize_best_shell(spec)
  if spec.shellCount == 0 && d.bestShellSpeedMps > 80.0
    spec.bestShellSpeedMps = d.bestShellSpeedMps
    spec.bestShellDragCx = d.bestShellDragCx > 0.0 ? d.bestShellDragCx : spec.shellDragCx
    if spec.bestShellSpeedMps > spec.muzzleSpeedMps
      spec.muzzleSpeedMps = spec.bestShellSpeedMps
      spec.shellDragCx = spec.bestShellDragCx
  if d.maxWeaponRangeM > 1.0
    spec.maxWeaponRangeM = d.maxWeaponRangeM
  wto_calc_spec_ranges(spec)
  spec.ready = true
