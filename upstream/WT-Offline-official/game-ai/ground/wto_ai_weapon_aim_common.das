// Send the selected mount commands to the stock actuator before sampling the barrel.
options indenting = 2
options no_global_heap = true
module wto_ai_weapon_aim_common shared

require ecs
require math
require DagorMath
require DagorDataBlock
require Mission
require Unit
require Weapon
require %game.utils.utils_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_traverse_common
require %appGame.wtoai.wto_ai_math_common

// The native action uses one bit per mount.
let private WTO_AIM_MASK_BITS = 64

// Some primary groups have several mounts. Each has its own stock limits and needs a step.
[never_inline]
def public wto_drive_primary_siblings(var unit : Unit?; className : string; dt : float; direction : float3; var fc : WtoFireState&)
  for i, turret in iter_range(unit.weap.turret), unit.weap.turret
    if i == fc.turretNo || i >= length(fc.mounts) || int(turret.triggerGroupNo) != int(WeaponTriggerGroups.TRIGGER_GROUP_PRIMARY)
      continue
    let weapon = get_weapon(unit.weap.Weapons, int(turret.triggerNo), int(turret.weaponIndex))
    if weapon != null && !weapon.isDummyGun
      var gunTm : float3x4
      weapon_calcShootTm(weapon, unit.unitTm, gunTm)
      let _aimed = wto_aim_aux_mount(unit, className, i, dt, direction, gunTm[0], length_sq(gunTm[0]) > 0.25, fc.mounts[i])

[never_inline]
def private wto_send_aim_step(eid : EntityId; frameTime, dt : float; slotIndex : int; mounts : uint64) : bool
  var stepped = false
  using() <| $(var blk : DataBlock)
    add(blk, "eid", "{uint(eid)}")
    add(blk, "index", "{slotIndex}")
    add(blk, "time", "{frameTime}")
    add(blk, "dt", "{dt}")
    add(blk, "mounts", "{mounts}")
    call_mission_action("wtoGroundAiAim", blk)
    stepped = datablock_getInt(blk, "stepped", 0) == 1
  return stepped

[never_inline]
def public wto_release_weapon_aim(slotIndex : int; var slot : WtoBotSlot&)
  if slot.fire.nativeAimActive
    let _released = wto_send_aim_step(slot.eid, 0.0, 0.0, slotIndex, uint64(0))
    slot.fire.nativeAimActive = false

[never_inline]
def public wto_apply_weapon_aim(var unit : Unit?; frameTime, dt : float; slotIndex : int;
                                primaryAimed : bool; var slot : WtoBotSlot&) : bool
  if dt <= 0.0 || !wto_is_finite(frameTime) || !wto_is_finite(dt)
    return false
  assume fc = slot.fire
  var mounts = uint64(0)
  if primaryAimed && fc.turretNo >= 0 && fc.turretNo < WTO_AIM_MASK_BITS
    mounts |= uint64(1) << uint64(fc.turretNo)
  for i in range(length(fc.mounts))
    if fc.mounts[i].aimRequested
      mounts |= uint64(1) << uint64(i)
  let dtStep = min(dt, 0.12)
  if mounts != uint64(0) || fc.nativeAimActive
    fc.nativeAimActive = wto_send_aim_step(slot.eid, frameTime, dtStep, slotIndex, mounts)
  if mounts == uint64(0)
    return false
  // The first argument is the frame clock, and the second caps the animation time step.
  var pos = unit.pos
  updateWeaponAnims(*unit.weap, frameTime, dtStep, pos)
  return true
