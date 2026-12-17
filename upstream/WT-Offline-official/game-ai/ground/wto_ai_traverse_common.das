// Mechanical angles of the selected ground weapon, read from the original mount definition.
options indenting = 2
options no_global_heap = true
module wto_ai_traverse_common shared

require ecs
require app
require math
require strings
require DagorMath
require DagorDataBlock
require Unit
require Weapon
require %game.utils.utils_common
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_combat_types_common

// The engine's weapon trigger parser maps "gunnerN" to N + 0x13.
let private WTO_FIRST_GUNNER_TRIGGER = int(0x13)

def public wto_unit_model_path(className : string) : string
  return find(className, "/") >= 0 ? ("gamedata/units/" + className + ".blk") : ("gamedata/units/tankModels/" + className + ".blk")

def public wto_valid_angle_range(angles : float2) : bool
  return wto_is_finite(angles.x) && wto_is_finite(angles.y) && angles.x <= angles.y

[never_inline]
def public wto_read_gunner_mount(className : string; triggerNo, weaponIndex : int;
                                  readMount : block<(mount : DataBlock) : void>)
  if empty(className) || triggerNo < WTO_FIRST_GUNNER_TRIGGER || weaponIndex < 0
    return
  let trigger = "gunner{triggerNo - WTO_FIRST_GUNNER_TRIGGER}"
  datablock_load_cached(wto_unit_model_path(className), DataBlockReadFlag.ROBUST) <| $(unitBlk)
    let common = unitBlk |> datablock_get_block_by_name("commonWeapons")
    if common == null
      return
    var index = 0
    datablock_for_each_block(*common, "Weapon") <| $(mount)
      if (mount |> datablock_getStr("trigger", "")) != trigger
        return
      if index == weaponIndex
        invoke(readMount, mount)
      index++

[never_inline]
def private wto_load_gun_traverse(className : string; triggerNo, weaponIndex : int; var traverse : WtoGunTraverse&)
  traverse = WtoGunTraverse()
  wto_read_gunner_mount(className, triggerNo, weaponIndex) <| $(mount)
    let limits = mount |> datablock_get_block_by_name("limits")
    if limits == null
      return
    let yaw = *limits |> datablock_getPoint2("yaw", float2(1.0, 0.0))
    if !wto_valid_angle_range(yaw) || abs(yaw.x) > 360.0 || abs(yaw.y) > 360.0
      return
    traverse.known = true
    traverse.yaw = yaw
    let pitch = *limits |> datablock_getPoint2("pitch", float2(1.0, 0.0))
    if wto_valid_angle_range(pitch)
      traverse.pitch = pitch
    let sectors = mount |> datablock_get_block_by_name("limitsTable")
    traverse.hasPitchTable = sectors != null && sectors.paramCount > 0u

def public wto_full_gun_traverse(yaw : float2) : bool
  return yaw.y - yaw.x >= 360.0

def public wto_yaw_in_mount_coordinates(yaw : float; arc : float2) : float
  let center = (arc.x + arc.y) * 0.5
  return center + wto_wrap_deg(yaw - center)

[never_inline]
def public wto_gun_pitch_at_yaw(className : string; triggerNo, weaponIndex : int; yaw : float;
                                var traverse : WtoGunTraverse&) : float2
  if !traverse.hasPitchTable
    return traverse.pitch
  if yaw >= traverse.pitchSector.x && yaw < traverse.pitchSector.y
    return float2(traverse.pitchSector.z, traverse.pitchSector.w)
  var sector = float4(traverse.yaw.x, traverse.yaw.y, traverse.pitch.x, traverse.pitch.y)
  wto_read_gunner_mount(className, triggerNo, weaponIndex) <| $(mount)
    let sectors = mount |> datablock_get_block_by_name("limitsTable")
    if sectors == null
      return
    // A DataBlock can repeat a parameter name. Read each sector by its original index.
    for index in 0u..sectors.paramCount
      if (*sectors |> datablock_getParamType(index)) != int(DataBlockParamType.TYPE_POINT4)
        continue
      let entry = *sectors |> datablock_getPoint4(int(index))
      if !wto_valid_angle_range(float2(entry.x, entry.y)) || !wto_valid_angle_range(float2(entry.z, entry.w))
        continue
      if yaw < entry.x
        sector.y = min(sector.y, entry.x)
      elif yaw > entry.y
        sector.x = max(sector.x, entry.y)
      else
        sector = entry
        break
  traverse.pitchSector = sector
  return float2(sector.z, sector.w)

[never_inline]
def public wto_world_to_hull_deg(worldDir, hullFwd, hullUp, hullLeft : float3;
                                  var outYawDeg, outPitchDeg : float&)
  let len = length(worldDir)
  if !wto_is_finite3(worldDir) || len < 1.0e-5
    outYawDeg = 0.0
    outPitchDeg = 0.0
    return
  let d = worldDir / len
  let f = dot(d, hullFwd)
  let u = dot(d, hullUp)
  let l = dot(d, hullLeft)
  let horiz = sqrt(f * f + l * l)
  outYawDeg = horiz > 1.0e-5 ? (-atan2(l, f) * WTO_RAD_TO_DEG) : 0.0
  outPitchDeg = atan2(u, max(1.0e-5, horiz)) * WTO_RAD_TO_DEG

[never_inline]
def public wto_hull_deg_to_world(yawDeg, pitchDeg : float; hullFwd, hullUp, hullLeft : float3) : float3
  let yr = yawDeg * WTO_DEG_TO_RAD
  let pr = pitchDeg * WTO_DEG_TO_RAD
  let cp = cos(pr)
  let dir = hullFwd * (cp * cos(yr)) - hullLeft * (cp * sin(yr)) + hullUp * sin(pr)
  let l = length(dir)
  return l > 1.0e-5 ? (dir / l) : hullFwd

// A full-traverse command never leads the turret by more than this, so the stock servo always
// takes the short way round; any value below 180 keeps that, it does not set the speed.
let private WTO_SERVO_MAX_LEAD_DEG = 90.0
// Bound closed-loop hull-to-mount compensation to plausible static turret-ring / mount tilt.
let private WTO_MOUNT_OFFSET_MAX_DEG = 6.0
let private WTO_YAW_OFFSET_MAX_PITCH_DEG = 60.0

// Measure hull-frame mount tilt from the live barrel vector and smooth out single-frame jitter.
def private wto_update_mount_offset(unit : Unit const?; curYaw, curPitch, dtStep : float;
                                    liveBarrelDir : float3; hasLive, allowYaw : bool;
                                    var yawOff, pitchOff : float&; var ready : bool&)
  if !hasLive || !wto_is_finite3(liveBarrelDir) || length_sq(liveBarrelDir) <= 0.25
    return
  var liveYaw = 0.0
  var livePitch = 0.0
  wto_world_to_hull_deg(liveBarrelDir, unit.unitTm[0], unit.unitTm[1], unit.unitTm[2], liveYaw, livePitch)
  let rawPitch = clamp(curPitch - livePitch, -WTO_MOUNT_OFFSET_MAX_DEG, WTO_MOUNT_OFFSET_MAX_DEG)
  let updateYaw = allowYaw && abs(livePitch) < WTO_YAW_OFFSET_MAX_PITCH_DEG
  let rawYaw = updateYaw ? clamp(wto_wrap_deg(curYaw - liveYaw), -WTO_MOUNT_OFFSET_MAX_DEG, WTO_MOUNT_OFFSET_MAX_DEG) : yawOff
  let alpha = ready ? clamp(dtStep * 12.0, 0.15, 0.5) : 1.0
  pitchOff += (rawPitch - pitchOff) * alpha
  yawOff = allowYaw ? (yawOff + (rawYaw - yawOff) * alpha) : 0.0
  ready = true

// Yaw command for the stock servo: the wished yaw itself, inside the mount's arc. The servo then
// turns at the vehicle's own traverse speed instead of being led one frame's step at a time.
def private wto_servo_yaw(current, desired : float; arc : float2) : float
  if wto_full_gun_traverse(arc)
    let lead = clamp(wto_wrap_deg(desired - current), -WTO_SERVO_MAX_LEAD_DEG, WTO_SERVO_MAX_LEAD_DEG)
    return wto_wrap_deg(current + lead)
  return clamp(wto_yaw_in_mount_coordinates(desired, arc), arc.x, arc.y)

// `atYaw` is where the barrel points now: elevation counts as blocked only once it is there.
def private wto_track_blocked_pitch(wishPitch, wishYaw, atYaw, dtStep : float; pitch : float2; var slot : WtoBotSlot&)
  assume fc = slot.fire
  let pitchSpd = abs(fc.curPitchDeg - fc.prevPitchDeg) / dtStep
  fc.prevPitchDeg = fc.curPitchDeg
  let align = WTO_AI_FC_BASE_ALIGN_DEG
  let aimedYaw = abs(wto_wrap_deg(atYaw - wishYaw)) <= align
  let outside = wishPitch < pitch.x - align || wishPitch > pitch.y + align
  fc.pitchAtLimit = aimedYaw && wto_valid_angle_range(pitch) && outside
  if slot.perceive.hasClearLos && fc.pitchAtLimit && pitchSpd < 0.8
    fc.pitchClampSec = min(2.0, fc.pitchClampSec + dtStep)
    fc.pitchBlocked = fc.pitchClampSec >= 0.75
  else
    fc.pitchClampSec = max(0.0, fc.pitchClampSec - dtStep * 2.5)
    if fc.pitchClampSec <= 0.05
      fc.pitchBlocked = false

[never_inline]
def public wto_drive_mounted_gun(var unit : Unit?; className : string; dt : float;
                                  wishYawDeg, wishPitchDeg : float; liveBarrelDir : float3;
                                  hasLive : bool; var slot : WtoBotSlot&) : bool
  assume fc = slot.fire
  let dtStep = clamp(dt, 0.005, 0.12)
  fc.pitchAtLimit = false
  if fc.traverseTurretNo != fc.turretNo
    fc.traverseTurretNo = fc.turretNo
    fc.traverse = WtoGunTraverse()
    fc.servoInit = false
    fc.pitchBlocked = false
    fc.pitchClampSec = 0.0
    fc.yawOffsetDeg = 0.0
    fc.pitchOffsetDeg = 0.0
    fc.offsetReady = false
  for tIdx, turret in iter_range(unit.weap.turret), unit.weap.turret
    if tIdx != fc.turretNo
      continue
    let triggerNo = int(turret.triggerNo)
    let weaponIndex = int(turret.weaponIndex)
    if !fc.servoInit
      wto_load_gun_traverse(className, triggerNo, weaponIndex, fc.traverse)
      fc.prevPitchDeg = turret.currentState.pitch
      fc.servoInit = true
    fc.curYawDeg = turret.currentState.yaw
    fc.curPitchDeg = turret.currentState.pitch
    if !fc.traverse.known
      return false
    let yaw = fc.traverse.yaw
    let hereYaw = wto_yaw_in_mount_coordinates(fc.curYawDeg, yaw)
    let pitch = wto_gun_pitch_at_yaw(className, triggerNo, weaponIndex, hereYaw, fc.traverse)
    wto_update_mount_offset(unit, fc.curYawDeg, fc.curPitchDeg, dtStep, liveBarrelDir, hasLive, yaw.y > yaw.x,
      fc.yawOffsetDeg, fc.pitchOffsetDeg, fc.offsetReady)
    let cmdYaw = yaw.y > yaw.x ? wto_wrap_deg(wishYawDeg + fc.yawOffsetDeg) : wishYawDeg
    let cmdPitch = pitch.y > pitch.x ? (wishPitchDeg + fc.pitchOffsetDeg) : wishPitchDeg
    fc.cmdYawDeg = cmdYaw
    fc.cmdPitchDeg = cmdPitch
    wto_track_blocked_pitch(cmdPitch, cmdYaw, fc.curYawDeg, dtStep, pitch, slot)
    turret.yawLim = wto_servo_yaw(fc.curYawDeg, cmdYaw, yaw)
    if pitch.x <= pitch.y
      turret.pitchLim = clamp(cmdPitch, pitch.x, pitch.y)
    return true
  return false

// Secondary mounts with their own limits can track independently. Coaxial mounts with no
// limits follow the main turret through the stock weapon animation.
[never_inline]
def public wto_aim_aux_mount(var unit : Unit?; className : string; turretNo : int; dt : float;
                             wishDir, liveBarrelDir : float3; hasLive : bool; var cached : WtoMountFire&) : bool
  assume turret = unit.weap.turret[turretNo]
  let triggerNo = int(turret.triggerNo)
  let weaponIndex = int(turret.weaponIndex)
  if !cached.traverseReady
    wto_load_gun_traverse(className, triggerNo, weaponIndex, cached.traverse)
    cached.traverseReady = true
  if !cached.traverse.known
    return false
  var wishYaw = 0.0
  var wishPitch = 0.0
  wto_world_to_hull_deg(wishDir, unit.unitTm[0], unit.unitTm[1], unit.unitTm[2], wishYaw, wishPitch)
  let arc = cached.traverse.yaw
  let hereYaw = wto_yaw_in_mount_coordinates(turret.currentState.yaw, arc)
  let pitch = wto_gun_pitch_at_yaw(className, triggerNo, weaponIndex, hereYaw, cached.traverse)
  wto_update_mount_offset(unit, turret.currentState.yaw, turret.currentState.pitch, clamp(dt, 0.005, 0.12),
    liveBarrelDir, hasLive, arc.y > arc.x, cached.yawOffsetDeg, cached.pitchOffsetDeg, cached.offsetReady)
  let cmdYaw = arc.y > arc.x ? wto_wrap_deg(wishYaw + cached.yawOffsetDeg) : wishYaw
  let cmdPitch = pitch.y > pitch.x ? (wishPitch + cached.pitchOffsetDeg) : wishPitch
  turret.yawLim = wto_servo_yaw(turret.currentState.yaw, cmdYaw, arc)
  if pitch.x <= pitch.y
    turret.pitchLim = clamp(cmdPitch, pitch.x, pitch.y)
  cached.aimRequested = true
  return true
