// Fills the world snapshot from the game's units every frame: live units with their pose (and
// the gun on trace frames), wrecks, capture zones, battle bounds and spawns. Only the runtime
// uses it; the simulator fills the same snapshot from its own world.
options indenting = 2
options no_global_heap = true
module wto_ai_world_refresh_common shared

require ecs
require app
require math
require strings
require DagorMath
require DagorDataBlock
require Unit
require IGroundModel
require HeavyVehicleModel
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_world_zones_common
require %appGame.wtoai.wto_ai_unit_pose_common
require %appGame.wtoai.wto_ai_trace_common

[never_inline]
def private wto_record_wreck_once(var snap : WtoWorldSnap&; eid : EntityId; u : Unit const?; gm : IGroundModel const?)
  if gm == null || snap.wreckCount >= WTO_MAX_WRECKS
    return
  let box = gm.bodyBoundingBox
  let wIdx = snap.wreckCount
  snap.wrecks[wIdx].eid = eid
  snap.wrecks[wIdx].pos = u.pos
  snap.wrecks[wIdx].hullFwd = wto_xz_normalize(u.unitTm[0], float3(1.0, 0.0, 0.0))
  snap.wrecks[wIdx].halfLen = max(2.0, max(abs(box.boxMin.x), abs(box.boxMax.x)))
  snap.wrecks[wIdx].halfWid = max(1.1, max(abs(box.boxMin.z), abs(box.boxMax.z)))
  snap.wreckCount = wIdx + 1

// Pose of a live unit; when `sampleGun` is false, `prevHas` / `prevGun` keep the last barrel read.
def private wto_unit_pose(var su : WtoUnitSnap&; u : Unit const?; sampleGun, prevHas : bool; prevGun : float3)
  su.pos = u.pos
  su.vel = u.vel
  su.hullFwd = wto_xz_normalize(u.unitTm[0], float3(1.0, 0.0, 0.0))
  su.hullFwd3 = u.unitTm[0]
  su.hullLeft = u.unitTm[2]
  if sampleGun
    su.hasGun = wto_pose_gun_dir(u, su.gunDir)
  else
    su.hasGun = prevHas
    su.gunDir = prevGun

def private wto_prev_unit_idx(prev : EntityId[96]; prevCount, idx : int; eid : EntityId) : int
  if idx < prevCount && prev[idx] == eid
    return idx
  for i in range(prevCount)
    if prev[i] == eid
      return i
  return -1

// Live units, bots and players alike; a ground unit's first appearance writes its model and hull
// size to the trace (wto_trace_unit).
[never_inline]
def private wto_refresh_units(var snap : WtoWorldSnap&; sampleGuns : bool)
  var prev : EntityId[96]
  var prevHas : bool[96]
  var prevGun : float3[96]
  let prevCount = snap.unitCount
  for i in range(prevCount)
    prev[i] = snap.units[i].eid
    prevHas[i] = snap.units[i].hasGun
    prevGun[i] = snap.units[i].gunDir
  snap.unitCount = 0
  snap.wreckCount = 0
  let maxDistSq = wto_sq(max(snap.battleRadius * 2.5, 2200.0))
  query() <| $ [es] (eid : EntityId; unit__ref : UnitRef; unit__className : string = "")
    let u = unit__ref.unit
    if u == null || u.isDelayed
      return
    let gm = as_gm(u)
    if snap.battleRadius > 1.0 && gm != null && wto_xz_dist_sq(u.pos, snap.battleCenter) > maxDistSq
      return
    if !u.isAlive
      wto_record_wreck_once(snap, eid, u, gm)
      return
    if snap.unitCount >= WTO_MAX_UNITS
      return
    let army = int(u.army)
    let isGround = gm != null && as_hv(u) != null
    if (army != 1 && army != 2) || (!isGround && !u.isFlightModelWrap)
      return
    let idx = snap.unitCount
    let pIdx = wto_prev_unit_idx(prev, prevCount, idx, eid)
    let pHas = pIdx >= 0 ? prevHas[pIdx] : false
    let pGun = pIdx >= 0 ? prevGun[pIdx] : float3(0.0, 0.0, 0.0)
    wto_add_unit(snap, eid, u, gm, army, isGround, sampleGuns, pHas, pGun, unit__className)
    if isGround && pIdx < 0
      wto_trace_unit(snap.time, eid, army, unit__className, snap.units[idx].halfLen, snap.units[idx].halfWid, u.isHumanPlayer)
  for i in range(snap.unitCount)
    if snap.units[i].isGround
      snap.units[i].isLightTag = has(snap.units[i].eid, "unit_tag__light_vehicle")

// A live unit at the end of the snapshot's unit list.
// Fighter/attacker/bomber models report a non-helicopter `fightAiBehaviour`; rotary-wing models
// report `helicopter`. Class names are flight-model names, optionally behind a folder prefix.
def private wto_refresh_air_is_fixed_wing(className : string) : bool
  var bare = className
  var sep = find(bare, "/", 0)
  while sep >= 0
    bare = slice(bare, sep + 1)
    sep = find(bare, "/", 0)
  if empty(bare)
    return false
  var fixedWing = false
  datablock_load_cached("gameData/flightModels/{bare}.blk", DataBlockReadFlag.ROBUST) <| $(fmBlk)
    let behaviour = datablock_getStr(fmBlk, "fightAiBehaviour", "")
    if !empty(behaviour) && behaviour != "helicopter"
      fixedWing = true
  return fixedWing

def private wto_add_unit(var snap : WtoWorldSnap&; eid : EntityId; u : Unit const?; gm : IGroundModel const?;
                         army : int; isGround, sampleGuns, prevHas : bool; prevGun : float3; className : string)
  let isAir = u.isFlightModelWrap
  var halfLen = 3.4
  var halfWid = 1.75
  if gm != null
    let box = gm.bodyBoundingBox
    halfLen = max(1.8, max(abs(box.boxMin.x), abs(box.boxMax.x)))
    halfWid = max(0.9, max(abs(box.boxMin.z), abs(box.boxMax.z)))
  let idx = snap.unitCount
  snap.units[idx].eid = eid
  snap.units[idx].army = army
  wto_unit_pose(snap.units[idx], u, sampleGuns && isGround, prevHas, prevGun)
  snap.units[idx].halfLen = halfLen
  snap.units[idx].halfWid = halfWid
  snap.units[idx].engineRpm = gm != null ? clamp(abs(gm.engineRelativeRPM), 0.0, 1.2) : 0.0
  snap.units[idx].isAlive = true
  snap.units[idx].isGround = isGround
  snap.units[idx].isAir = isAir
  snap.units[idx].isFixedWing = isAir && wto_refresh_air_is_fixed_wing(className)
  snap.units[idx].isLightTag = false
  snap.units[idx].isShooting = gm != null && (gm.isShooting || gm.hasMissilesInFlight)
  snap.units[idx].isBurn = u.isBurn
  snap.units[idx].isHuman = u.isHumanPlayer
  snap.unitCount = idx + 1

[never_inline]
def public wto_world_refresh(now : float; sampleGuns : bool; var snap : WtoWorldSnap&)
  snap.time = now
  if snap.matchStartAt < -50.0
    snap.matchStartAt = now
  let doGuns = sampleGuns || now >= snap.nextGunSampleAt
  if doGuns
    snap.nextGunSampleAt = now + 0.1
  wto_refresh_units(snap, doGuns)
  if now >= snap.nextCapRefreshAt
    snap.nextCapRefreshAt = now + 0.5
    wto_world_refresh_caps(snap)
    wto_world_refresh_bounds_and_spawns(snap)
  snap.valid = true
