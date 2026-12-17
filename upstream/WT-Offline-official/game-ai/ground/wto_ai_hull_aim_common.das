// The chassis helps a fixed mount that runs out of yaw, or opens an elevation sector for a turret.
options indenting = 2
options no_global_heap = true
module wto_ai_hull_aim_common shared

require ecs
require math
require DagorMath
require DagorDataBlock
require Unit
require Weapon
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_traverse_common

def private wto_pitch_reaches(pitch : float2; wanted : float) : bool
  return wto_valid_angle_range(pitch) && wanted >= pitch.x && wanted <= pitch.y

// Keep some space from a boundary shared by two pitch sectors.
def private wto_pitch_sector_yaw(preferred : float; arc : float2) : float
  let margin = min(WTO_AI_FC_BASE_ALIGN_DEG, (arc.y - arc.x) * 0.5)
  return clamp(wto_yaw_in_mount_coordinates(preferred, arc), arc.x + margin, arc.y - margin)

[never_inline]
def private wto_find_pitch_yaw(className : string; triggerNo, weaponIndex : int;
                               preferred, wantedPitch : float; var traverse : WtoGunTraverse&;
                               var outYaw : float&) : bool
  let arc = traverse.yaw
  let preferredYaw = wto_pitch_sector_yaw(preferred, arc)
  let preferredPitch = wto_gun_pitch_at_yaw(className, triggerNo, weaponIndex, preferredYaw, traverse)
  if wto_pitch_reaches(preferredPitch, wantedPitch)
    outYaw = preferredYaw
    return true
  var best = 360.0
  wto_read_gunner_mount(className, triggerNo, weaponIndex) <| $(mount)
    let pitchTable = mount |> datablock_get_block_by_name("limitsTable")
    if pitchTable == null
      return
    for i in 0u..pitchTable.paramCount
      if (*pitchTable |> datablock_getParamType(i)) != int(DataBlockParamType.TYPE_POINT4)
        continue
      let sector = *pitchTable |> datablock_getPoint4(int(i))
      if !wto_pitch_reaches(float2(sector.z, sector.w), wantedPitch)
        continue
      let yaw = float2(max(arc.x, sector.x), min(arc.y, sector.y))
      if !wto_valid_angle_range(yaw)
        continue
      let candidate = wto_pitch_sector_yaw(preferred, yaw)
      let cost = abs(wto_wrap_deg(candidate - preferred))
      if cost < best
        best = cost
        outYaw = candidate
  return best < 360.0

// Prefer a solution that preserves frontal armor if the hull channel has a threat facing.
[never_inline]
def private wto_pitch_turn(unit : Unit const?; className : string; wantedYaw, wantedPitch : float;
                            var slot : WtoBotSlot&; var outYaw : float&) : bool
  assume fc = slot.fire
  if !fc.traverse.hasPitchTable || fc.turretNo < 0 || fc.turretNo >= length(unit.weap.turret)
    return false
  var preferred = wantedYaw
  if slot.tactics.faceFromThreat
    var armorYaw = 0.0
    var armorPitch = 0.0
    wto_world_to_hull_deg(slot.tactics.faceDir, unit.unitTm[0], unit.unitTm[1], unit.unitTm[2], armorYaw, armorPitch)
    preferred = wto_wrap_deg(wantedYaw - armorYaw)
  assume turret = unit.weap.turret[fc.turretNo]
  return wto_find_pitch_yaw(className, int(turret.triggerNo), int(turret.weaponIndex), preferred, wantedPitch, fc.traverse, outYaw)

[never_inline]
def public wto_set_hull_aim(unit : Unit const?; className : string; active : bool;
                            wishYaw, wishPitch : float; liveBarrelDir : float3; var slot : WtoBotSlot&)
  assume fc = slot.fire
  var target = INVALID_ENTITY_ID
  var pitchTurn = false
  fc.mountCanAim = true
  if active
    var arc = fc.traverse.yaw
    let hasLimits = fc.traverse.known
    let hullMounted = !fc.servoInit || (hasLimits && arc.y - arc.x <= WTO_AI_TURRET_FIXED_MOUNT_SPAN_DEG)
    if !fc.servoInit
      var fixedYaw = 0.0
      var barrelPitch = 0.0
      wto_world_to_hull_deg(liveBarrelDir, unit.unitTm[0], unit.unitTm[1], unit.unitTm[2], fixedYaw, barrelPitch)
      arc = float2(fixedYaw, fixedYaw)
    let yaw = wto_yaw_in_mount_coordinates(wishYaw, arc)
    let tolerance = arc.x == arc.y ? WTO_AI_FC_BASE_ALIGN_DEG : 0.0
    let limited = hasLimits || !fc.servoInit
    let yawBlocked = limited && !wto_full_gun_traverse(arc) && (yaw < arc.x - tolerance || yaw > arc.y + tolerance)
    fc.mountCanAim = !yawBlocked && !fc.pitchAtLimit
    var mountYaw = 0.5 * (arc.x + arc.y)
    let fixedTurn = hullMounted && yawBlocked
    if !yawBlocked && fc.pitchAtLimit
      pitchTurn = wto_pitch_turn(unit, className, wishYaw, wishPitch, slot, mountYaw)
    if fixedTurn || pitchTurn
      target = slot.perceive.targetEid
      let turn = wto_wrap_deg(wishYaw - mountYaw)
      fc.hullAimDir = wto_hull_deg_to_world(turn, 0.0, unit.unitTm[0], unit.unitTm[1], unit.unitTm[2])
  if target != fc.hullAimTarget || pitchTurn != fc.hullAimForPitch
    slot.nextNavAt = 0.0
    if WTO_AI_DIAG_TELEMETRY && !!target
      print("WTO_AI|HULL_AIM|eid={uint(slot.eid)}|target={uint(target)}|pitch={pitchTurn}\n")
  fc.hullAimTarget = target
  fc.hullAimForPitch = pitchTurn
