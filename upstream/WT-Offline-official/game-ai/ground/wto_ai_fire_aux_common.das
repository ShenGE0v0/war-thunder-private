// Secondary guns, coaxial guns and machine guns have their own aim solution, readiness, burst timer
// and safety checks. Missile launchers on their own trigger are handled in wto_ai_fire_atgm_common.
options indenting = 2
options no_global_heap = true
module wto_ai_fire_aux_common shared

require ecs
require math
require DagorMath
require Mission
require Unit
require Weapon
require %game.utils.utils_common
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_world_common
require %appGame.wtoai.wto_ai_estimate_common
require %appGame.wtoai.wto_ai_trigger_common
require %appGame.wtoai.wto_ai_traverse_common
require %appGame.wtoai.wto_ai_weapon_profile_common
require %appGame.wtoai.wto_ai_fire_checks_common
require %appGame.wtoai.wto_ai_fire_budget_common
require %appGame.wtoai.wto_ai_missile_types_common

def private wto_aux_in_range(groupNo : int; dist : float) : bool
  let isMg = groupNo == int(WeaponTriggerGroups.TRIGGER_GROUP_MACHINE_GUN)
  let rangeM = isMg ? WTO_AI_FC_MG_MAX_RANGE_M : WTO_AI_FC_AUX_MAX_RANGE_M
  return WTO_AI_FC_AUX_ENABLED && dist <= min(rangeM, WTO_AI_FC_MAX_RANGE_M)

def private wto_aux_group(groupNo : int) : bool
  return (groupNo == int(WeaponTriggerGroups.TRIGGER_GROUP_SECONDARY) ||
          groupNo == int(WeaponTriggerGroups.TRIGGER_GROUP_COAXIAL_GUN) ||
          groupNo == int(WeaponTriggerGroups.TRIGGER_GROUP_MACHINE_GUN))

[never_inline]
def public wto_fire_aux_aim(var unit : Unit?; className : string; dt, dist : float; var slot : WtoBotSlot&) : bool
  if !WTO_AI_FC_AUX_ENABLED
    return false
  var changed = false
  for tIdx, turret in iter_range(unit.weap.turret), unit.weap.turret
    let groupNo = int(turret.triggerGroupNo)
    if !wto_aux_group(groupNo) || !wto_aux_in_range(groupNo, dist) || tIdx >= length(slot.fire.mounts)
      continue
    let weapon = get_weapon(unit.weap.Weapons, int(turret.triggerNo), int(turret.weaponIndex))
    if weapon == null || weapon.isDummyGun || weapon.prop.launcher
      continue
    let gun = as_gun(weapon)
    assume mount = slot.fire.mounts[tIdx]
    if gun == null || gun.isInoperable || !wto_mount_load_shell(unit, className, tIdx, gun, mount)
      continue
    if mount.shell.guidance != WTO_GUIDANCE_NONE
      continue
    var gunTm : float3x4
    weapon_calcShootTm(weapon, unit.unitTm, gunTm)
    if length_sq(gunTm[0]) <= 0.25
      continue
    let base = slot.perceive.visibleAimPt
    var aimPt = base
    var direction = gunTm[0]
    let _range = wto_solve_ballistic_aim(gunTm[3], unit.vel, base, mount.shell.speedMps, mount.shell.dragCx, mount.shell.massKg, mount.shell.caliberM, slot, aimPt, direction)
    if wto_aim_aux_mount(unit, className, tIdx, dt, direction, gunTm[0], true, mount)
      changed = true
  return changed

let private WTO_AUX_BARREL_BAD = 0
let private WTO_AUX_BARREL_SAFE = 1
let private WTO_AUX_BARREL_ON_TARGET = 2

// WTO_AUX_BARREL_ON_TARGET when the barrel is on the target and its shot is clear. With
// `allowOffAim` a barrel that cannot bear (a hull machine gun beside a turret one) only has to be
// safe to fire along where it points: WTO_AUX_BARREL_SAFE.
[never_inline]
def private wto_aux_check_barrel(world : WtoWorldSnap const&; unit : Unit const?; weapon : Weapon const?;
                                  now, dist : float; target : WtoUnitSnap const&; mount : WtoMountFire const&;
                                  inBurst, allowOffAim : bool; var slot : WtoBotSlot&) : int
  var gunTm : float3x4
  weapon_calcShootTm(weapon, unit.unitTm, gunTm)
  if length_sq(gunTm[0]) <= 0.25
    return WTO_AUX_BARREL_BAD
  let actual = normalize(gunTm[0])
  let base = slot.perceive.visibleAimPt
  var aimPt = base
  var direction = actual
  let _range = wto_solve_ballistic_aim(gunTm[3], unit.vel, base, mount.shell.speedMps, mount.shell.dragCx, mount.shell.massKg, mount.shell.caliberM, slot, aimPt, direction)
  let error = wto_trig_aim_error(actual, direction)
  let onTarget = wto_trig_aux_aim_ok(now, dist, length(unit.vel), error, unit.pos, target, mount, inBurst, slot)
  if !onTarget && !allowOffAim
    return WTO_AUX_BARREL_BAD
  var blockCode = WTO_BLOCK_NONE
  let checkMiss = onTarget && !mount.automatic
  if wto_fire_check_barrel(world, unit.pos, unit.vel, slot, gunTm[3], actual, aimPt, mount.shell, checkMiss, blockCode) != WTO_DENY_OK
    return WTO_AUX_BARREL_BAD
  return onTarget ? WTO_AUX_BARREL_ON_TARGET : WTO_AUX_BARREL_SAFE

// Count all guns the native trigger would fire, including barrels without a usable turret entry.
def private wto_aux_ready_count(unit : Unit const?; group : WeaponTriggerGroups) : int
  var ready = 0
  var supported = true
  get_weapons_by_trigger_group(unit.weap.Weapons, group) <| $(weapons : array<Weapon const? const> const#)
    for i in range(length(weapons))
      assume weapon = weapons[i]
      if weapon == null || weapon.isDummyGun
        continue
      let gun = as_gun(weapon)
      if weapon.prop.launcher || gun == null
        supported = false
      elif !gun.isInoperable && gun.isReadyToShoot
        ready++
  return supported ? ready : 0

[never_inline]
def private wto_aux_fire_group(world : WtoWorldSnap const&; var unit : Unit?; className : string;
                                group : WeaponTriggerGroups; now, dist : float; target : WtoUnitSnap const&;
                                slotIndex, checkGroup : int; var slot : WtoBotSlot&; var burst : WtoWeaponBurst&;
                                var fireBudget : WtoFireBudget&)
  let inBurst = now < burst.untilAt
  if !wto_aux_in_range(int(group), dist) || (!inBurst && now < burst.pauseUntil)
    return
  let needed = wto_aux_ready_count(unit, group)
  if needed <= 0
    return
  // Every ready barrel of the group fires together: all must be safe, at least one on the target.
  let allowOffAim = group == WeaponTriggerGroups.TRIGGER_GROUP_MACHINE_GUN
  var checked = 0
  var onTarget = 0
  var rapid = true
  for tIdx, turret in iter_range(unit.weap.turret), unit.weap.turret
    if int(turret.triggerGroupNo) != int(group) || tIdx >= length(slot.fire.mounts)
      continue
    let weapon = get_weapon(unit.weap.Weapons, int(turret.triggerNo), int(turret.weaponIndex))
    if weapon == null || weapon.isDummyGun
      continue
    let gun = as_gun(weapon)
    if gun == null || gun.isInoperable || !gun.isReadyToShoot
      continue
    assume mount = slot.fire.mounts[tIdx]
    if !wto_mount_load_shell(unit, className, tIdx, gun, mount)
      return
    if mount.shell.guidance != WTO_GUIDANCE_NONE
      return
    if !mount.automatic && now - burst.lastShotAt < WTO_AI_FC_MIN_SHOT_INTERVAL_SEC
      return
    if checked == 0 && !wto_fire_budget_take(slotIndex, checkGroup, slot, fireBudget)
      return
    let barrel = wto_aux_check_barrel(world, unit, weapon, now, dist, target, mount, inBurst, allowOffAim, slot)
    if barrel == WTO_AUX_BARREL_BAD
      return
    checked++
    onTarget += barrel == WTO_AUX_BARREL_ON_TARGET ? 1 : 0
    rapid = rapid && mount.automatic
  if checked != needed || onTarget == 0
    return
  unit_single_shot(unit, int(group))
  if rapid && !inBurst
    wto_trig_start_burst(now, burst.untilAt, burst.pauseUntil)
  burst.lastShotAt = now
  slot.trigger.auxShots++

[never_inline]
def public wto_fire_aux_update(world : WtoWorldSnap const&; var unit : Unit?; className : string;
                                now, dist : float; slotIndex : int; var slot : WtoBotSlot&; var fireBudget : WtoFireBudget&)
  if !WTO_AI_FC_AUX_ENABLED
    return
  let idx = wto_world_find_unit(world, slot.perceive.targetEid)
  if idx < 0
    return
  assume target = world.units[idx]
  var secondary = slot.trigger.secondary
  wto_aux_fire_group(world, unit, className, WeaponTriggerGroups.TRIGGER_GROUP_SECONDARY, now, dist, target,
    slotIndex, WTO_FIRE_CHECK_SECONDARY, slot, secondary, fireBudget)
  slot.trigger.secondary = secondary
  if !(WTO_AI_FC_AUX_FIRE_AT_ARMOR || target.isLightTag || target.halfWid < 1.35)
    return
  var coaxial = slot.trigger.coaxial
  wto_aux_fire_group(world, unit, className, WeaponTriggerGroups.TRIGGER_GROUP_COAXIAL_GUN, now, dist, target,
    slotIndex, WTO_FIRE_CHECK_COAXIAL, slot, coaxial, fireBudget)
  slot.trigger.coaxial = coaxial
  var machineGun = slot.trigger.machineGun
  wto_aux_fire_group(world, unit, className, WeaponTriggerGroups.TRIGGER_GROUP_MACHINE_GUN, now, dist, target,
    slotIndex, WTO_FIRE_CHECK_MACHINE_GUN, slot, machineGun, fireBudget)
  slot.trigger.machineGun = machineGun
