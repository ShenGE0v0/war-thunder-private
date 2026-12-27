// Fire control on the game's weapons: reads the primary weapon (shell, readiness, reload), samples
// the live barrel, drives the turret toward the direction wto_ai_fire_decide_common picks, and
// fires the main weapon only through wto_fire_gate_try_shoot, secondary and coaxial weapons
// through wto_fire_aux_update.
options indenting = 2
options no_global_heap = true
module wto_ai_fire_common shared

require ecs
require app
require math
require strings
require DagorMath
require Mission
require Unit
require IGroundModel
require Weapon
require %game.utils.utils_common
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_fire_decide_common
require %appGame.wtoai.wto_ai_fire_gate_common
require %appGame.wtoai.wto_ai_fire_budget_common
require %appGame.wtoai.wto_ai_traverse_common
require %appGame.wtoai.wto_ai_weapon_aim_common
require %appGame.wtoai.wto_ai_hull_aim_common
require %appGame.wtoai.wto_ai_trigger_common
require %appGame.wtoai.wto_ai_fire_aux_common
require %appGame.wtoai.wto_ai_fire_atgm_common
require %appGame.wtoai.wto_ai_primary_weapon_common

// Prepares standalone SPAA/SAM units once on spawn: unfold search radar immediately, bypass the
// flaky radar-bitmask visibility gate, and lower missile aimMinDist (e.g. FM-3000 2000 m,
// 9M331 1500 m) while preserving native autocannon ranges on gun+SAM hybrids.
[never_inline]
def public wto_fire_prepare_spaa(var unit : Unit?; spec : WtoVehicleSpec const&)
  if unit == null || spec.isSplitSam || spec.role != WTO_ROLE_SPAA
    return
  var gm = as_gm(unit)
  if gm == null
    return
  *gm |> set_search_radar_enabled(true)
  *gm |> set_check_visibility_target(false)
  *gm |> set_ignore_stop_for_fire(true)
  if length_sq(unit.vel) <= 2.25
    *unit |> changeSensorPowerModeByCond(false)
  if spec.hasAtgm || spec.isPureLauncher
    let maxR = max(spec.maxWeaponRangeM, WTO_AI_SPLIT_SAM_MAX_RANGE_M)
    *gm |> set_gun_properties_from_mission(int(WeaponTriggerGroups.TRIGGER_GROUP_SPECIAL_GUN), false, maxR, 400.0, maxR, -1.0, -1.0)
    if spec.isPureLauncher || !spec.isAutocannon
      *gm |> set_gun_properties_from_mission(int(WeaponTriggerGroups.TRIGGER_GROUP_PRIMARY), false, maxR, 400.0, maxR, -1.0, -1.0)

// SPAA vs aircraft delegates to stock fire_at_will air-target fire control (never attack_target,
// which only fires at mission-assigned target lists in aces.exe).
[never_inline]
def private wto_yield_air_fire(var unit : Unit?; var slot : WtoBotSlot&)
  wto_set_hull_aim(unit, "", false, 0.0, 0.0, unit.unitTm[0], slot)
  wto_fire_clear_aim_tracking(slot.fire)
  wto_fire_atgm_release_lock(slot)
  wto_trig_set_target(INVALID_ENTITY_ID, slot.trigger)
  var gm = as_gm(unit)
  if gm != null
    *gm |> set_search_radar_enabled(true)
    *gm |> set_check_visibility_target(false)
    *gm |> set_ignore_stop_for_fire(true)
  if length_sq(unit.vel) <= 2.25
    *unit |> changeSensorPowerModeByCond(false)
  set_unit_attack_type(unit, "fire_at_will")

[never_inline]
def private wto_fire_refresh_primary(world : WtoWorldSnap const&; var unit : Unit?; now : float; var slot : WtoBotSlot&)
  let wasReloading = slot.fire.reloading
  let wantSoft = wto_fire_wants_soft(world, slot)
  slot.fire.sightPrimaryIndex = wto_inspect_primary_weapon(unit, now, slot.spec, wantSoft, slot.fire)
  if wasReloading && !slot.fire.reloading && slot.fire.gunReady
    slot.nextTacticsAt = now
    slot.nextNavAt = now

[never_inline]
def private wto_fire_servo(var unit : Unit?; className : string; now, frameTime, dt, distXZ : float;
                           engage, guiding, muzzleReady : bool; muzzlePos, liveBarrelDir, gunWishDir : float3;
                           slotIndex : int; var slot : WtoBotSlot&; var yaw, pitch : float&) : bool
  for mount in slot.fire.mounts
    mount.aimRequested = false
  var missileAim = WtoMissileAim()
  let _missileAimed = wto_fire_atgm_aim(unit, className, now, dt, engage, guiding, slot, missileAim)
  let _auxAimed = engage && wto_fire_aux_aim(unit, className, dt, distXZ, slot)
  wto_world_to_hull_deg(gunWishDir, unit.unitTm[0], unit.unitTm[1], unit.unitTm[2], yaw, pitch)
  if guiding && slot.fire.saclosGroup == WTO_FIRE_CHECK_PRIMARY
    let delta = slot.fire.saclosAimPt - muzzlePos
    if length_sq(delta) > 1.0e-4
      missileAim.direction = normalize(delta)
      missileAim.sharedYaw = true
      missileAim.sharedPitch = true
  if missileAim.sharedYaw || missileAim.sharedPitch
    var missileYaw = 0.0
    var missilePitch = 0.0
    wto_world_to_hull_deg(missileAim.direction, unit.unitTm[0], unit.unitTm[1], unit.unitTm[2], missileYaw, missilePitch)
    if missileAim.sharedYaw
      yaw = missileYaw
    if missileAim.sharedPitch
      pitch = missilePitch
  let primaryAimed = wto_drive_mounted_gun(unit, className, dt, yaw, pitch, liveBarrelDir, muzzleReady, slot)
  if primaryAimed
    let primaryDir = wto_hull_deg_to_world(yaw, pitch, unit.unitTm[0], unit.unitTm[1], unit.unitTm[2])
    wto_drive_primary_siblings(unit, className, dt, primaryDir, slot.fire)
  return wto_apply_weapon_aim(unit, frameTime, dt, slotIndex, primaryAimed, slot)

[never_inline]
def public wto_fire_update(world : WtoWorldSnap const&; var unit : Unit?; className : string;
                           now, frameTime, dt : float; slotIndex : int; var slot : WtoBotSlot&; var fireBudget : WtoFireBudget&)
  if !WTO_AI_LAYER_FIRE_CONTROL || unit == null || unit.weap == null
    return
  if slot.tactics.spaaYieldAir
    wto_release_weapon_aim(slotIndex, slot)
    wto_yield_air_fire(unit, slot)
    return
  set_unit_attack_type(unit, "dont_aim")
  wto_fire_refresh_primary(world, unit, now, slot)
  var muzzlePos = unit.pos + float3(0.0, slot.spec.muzzleHeightM, 0.0)
  var liveBarrelDir = unit.unitTm[0]
  var muzzleReady = wto_fire_sample_primary(unit, slot.fire, muzzlePos, liveBarrelDir)
  let hFwd = unit.unitTm[0]
  var wishWorldDir = hFwd
  var aimPt = muzzlePos
  let engage = wto_fire_has_engagement(slot)
  let guidingSaclos = wto_fire_guiding_saclos(world, now, engage, slot)
  let distXZ = sqrt(wto_xz_dist_sq(unit.pos, slot.perceive.knownPos))
  let distToTgt = wto_fire_decide_aim(world, now, engage, muzzlePos, unit.pos, unit.vel, hFwd, slot, aimPt, wishWorldDir)
  var wishYaw = 0.0
  var wishPitch = 0.0
  if wto_fire_servo(unit, className, now, frameTime, dt, distXZ, engage, guidingSaclos, muzzleReady,
    muzzlePos, liveBarrelDir, wishWorldDir, slotIndex, slot, wishYaw, wishPitch)
    muzzleReady = wto_fire_sample_primary(unit, slot.fire, muzzlePos, liveBarrelDir)
  let maxRange = min(WTO_AI_FC_MAX_RANGE_M, max(200.0, slot.spec.maxWeaponRangeM))
  let canEngage = engage && distToTgt <= maxRange && muzzleReady
  let hullPitch = slot.fire.servoInit && slot.fire.traverse.known ? slot.fire.cmdPitchDeg : wishPitch
  wto_set_hull_aim(unit, className, canEngage, wishYaw, hullPitch, liveBarrelDir, slot)
  if engage
    wto_fire_atgm_update(world, unit, now, slotIndex, slot, fireBudget)
  else
    wto_fire_atgm_release_lock(slot)
  if canEngage
    wto_fire_gate_try_shoot(world, unit, className, now, distXZ, muzzlePos, aimPt, liveBarrelDir, wishWorldDir,
      slotIndex, slot, fireBudget)
  else
    wto_fire_hold(slot)
  if engage
    wto_fire_aux_update(world, unit, className, now, distXZ, slotIndex, slot, fireBudget)
