// Main weapon firing in the game: once wto_ai_fire_permit_common allows a shot, every primary barrel
// passes a fresh safety check and the shot is requested from the engine.
options indenting = 2
options no_global_heap = true
module wto_ai_fire_gate_common shared

require ecs
require math
require DagorMath
require Mission
require Unit
require Weapon
require %game.utils.utils_common
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_fire_checks_common
require %appGame.wtoai.wto_ai_weapon_profile_common
require %appGame.wtoai.wto_ai_fire_permit_common
require %appGame.wtoai.wto_ai_fire_budget_common

[never_inline]
def private wto_gate_check_sibling_mount(world : WtoWorldSnap const&; unit : Unit const?; className : string;
                                         tIdx : int; weapon : Weapon const?; fallbackShell : WtoShellProfile const&;
                                         aimPt : float3; checkMiss : bool;
                                         var slot : WtoBotSlot&; var outBlock : int&) : int
  let gun = as_gun(weapon)
  var useShell = fallbackShell
  if gun == null
    if !weapon.prop.launcher
      return WTO_DENY_MULTI_GUN
    if weapon.countBullets <= 0
      return WTO_DENY_OK
  else
    if gun.isInoperable || !gun.isReadyToShoot
      return WTO_DENY_OK
    if tIdx >= length(slot.fire.mounts)
      return WTO_DENY_MULTI_GUN
    assume cached = slot.fire.mounts[tIdx]
    if wto_mount_load_shell(unit, className, tIdx, gun, cached)
      useShell = cached.shell
    elif !slot.spec.hasAtgm
      return WTO_DENY_MULTI_GUN
  var gunTm : float3x4
  weapon_calcShootTm(weapon, unit.unitTm, gunTm)
  if length_sq(gunTm[0]) <= 0.25
    return WTO_DENY_MULTI_GUN
  let next = wto_fire_check_barrel(world, unit.pos, unit.vel, slot, gunTm[3], normalize(gunTm[0]), aimPt, useShell, checkMiss, outBlock)
  return next == WTO_DENY_OK ? WTO_DENY_OK : (next == WTO_DENY_FRIENDLY ? WTO_DENY_FRIENDLY : WTO_DENY_MULTI_GUN)

[never_inline]
def private wto_gate_check_all_primary_guns(world : WtoWorldSnap const&; unit : Unit const?; className : string;
                                            primaryMuzzle, primaryDir, aimPt : float3; checkMiss : bool;
                                            var slot : WtoBotSlot&; var outBlock : int&) : int
  var shell = WtoShellProfile()
  shell.speedMps = slot.fire.activeSpeedMps
  shell.dragCx = slot.fire.activeDragCx
  shell.massKg = slot.fire.activeMassKg
  shell.caliberM = slot.fire.activeCaliberM
  shell.guidance = slot.fire.activeGuidance
  let result = wto_fire_check_barrel(world, unit.pos, unit.vel, slot, primaryMuzzle, primaryDir, aimPt, shell, checkMiss, outBlock)
  if result != WTO_DENY_OK
    return result
  for tIdx, turret in iter_range(unit.weap.turret), unit.weap.turret
    if tIdx == slot.fire.turretNo || int(turret.triggerGroupNo) != int(WeaponTriggerGroups.TRIGGER_GROUP_PRIMARY)
      continue
    let weapon = get_weapon(unit.weap.Weapons, int(turret.triggerNo), int(turret.weaponIndex))
    if weapon == null || weapon.isDummyGun
      continue
    let sib = wto_gate_check_sibling_mount(world, unit, className, tIdx, weapon, shell, aimPt, checkMiss, slot, outBlock)
    if sib != WTO_DENY_OK
      return sib
  return WTO_DENY_OK

[never_inline]
def public wto_fire_gate_try_shoot(world : WtoWorldSnap const&; var unit : Unit?; className : string;
                                   now, distXZ : float; muzzlePos, aimPt, liveDir, wishDir : float3;
                                   slotIndex : int; var slot : WtoBotSlot&; var fireBudget : WtoFireBudget&)
  let speed = length(unit.vel)
  var started = false
  if !wto_permit_primary(world, now, distXZ, speed, unit.pos, liveDir, wishDir, slotIndex, slot, fireBudget, started)
    return
  var blk = WTO_BLOCK_NONE
  let gateRes = wto_gate_check_all_primary_guns(world, unit, className, muzzlePos, liveDir, aimPt, !slot.spec.isAutocannon, slot, blk)
  if gateRes != WTO_DENY_OK
    wto_permit_log_deny(now, distXZ, gateRes, blk, slot)
    return
  unit_single_shot(unit, int(WeaponTriggerGroups.TRIGGER_GROUP_PRIMARY))
  wto_permit_note_shot(now, distXZ, speed, started, slot)
