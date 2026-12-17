// World observation layer: one flat per-frame snapshot of units, wrecks, capture zones, respawn
// anchors, and ring buffers for deaths, jams, and radio spots. Filling it from the game is
// wto_ai_world_refresh_common's job; this module only keeps and queries it, so the simulator
// loads it unchanged.
options indenting = 2
options no_global_heap = true
module wto_ai_world_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_types_common


[never_inline]
def public wto_world_reset(var snap : WtoWorldSnap&)
  snap.valid = false
  snap.time = 0.0
  snap.matchStartAt = -100.0
  snap.unitCount = 0
  snap.wreckCount = 0
  snap.deadIdCursor = 0
  snap.battleMode = WTO_MODE_UNKNOWN
  snap.pveMode = false
  snap.zoneVersion = 0
  snap.capCount = 0
  snap.nextCapRefreshAt = -100.0
  snap.battleCenter = float3(0.0, 0.0, 0.0)
  snap.battleRadius = 0.0
  snap.deathCursor = 0
  snap.jamCursor = 0
  snap.radioCursor = 0
  for a in range(3)
    snap.teamSpawnFromPoints[a] = false
    snap.teamSpawnValid[a] = false
    snap.teamSpawnCenter[a] = float3(0.0, 0.0, 0.0)
  for i in range(WTO_MAX_WRECKS)
    snap.recordedDeadEids[i] = INVALID_ENTITY_ID
  for i in range(WTO_MAX_DEATHS)
    snap.deaths[i] = WtoDeathEvent()
  for i in range(WTO_MAX_JAMS)
    snap.jams[i] = WtoJamZone()
  for i in range(WTO_MAX_RADIO)
    snap.radioSpots[i] = WtoRadioSpot()

[never_inline]
def public wto_world_record_death(var snap : WtoWorldSnap&; eid : EntityId; army : int; pos : float3; now : float)
  if !wto_is_finite3(pos)
    return
  if !!eid
    for i in range(WTO_MAX_WRECKS)
      if snap.recordedDeadEids[i] == eid
        return
    snap.recordedDeadEids[snap.deadIdCursor % WTO_MAX_WRECKS] = eid
    snap.deadIdCursor = (snap.deadIdCursor + 1) % 100000
  let idx = snap.deathCursor % WTO_MAX_DEATHS
  snap.deaths[idx].pos = pos
  snap.deaths[idx].army = army
  snap.deaths[idx].at = now
  snap.deathCursor = (snap.deathCursor + 1) % 100000

[never_inline]
def public wto_world_record_jam(var snap : WtoWorldSnap&; pos : float3; now : float)
  if !wto_is_finite3(pos)
    return
  for i in range(WTO_MAX_JAMS)
    if snap.jams[i].untilAt > now && wto_xz_dist_sq(snap.jams[i].pos, pos) <= 324.0
      snap.jams[i].pos = lerp(snap.jams[i].pos, pos, 0.35)
      snap.jams[i].untilAt = now + 26.0
      snap.jams[i].hits = min(snap.jams[i].hits + 1, 12)
      return
  let idx = snap.jamCursor % WTO_MAX_JAMS
  snap.jams[idx].pos = pos
  snap.jams[idx].untilAt = now + 24.0
  snap.jams[idx].hits = 1
  snap.jamCursor = (snap.jamCursor + 1) % 100000

[never_inline]
def public wto_world_active_jams(snap : WtoWorldSnap const&; now : float) : int
  var cnt = 0
  for i in range(WTO_MAX_JAMS)
    if snap.jams[i].untilAt > now
      cnt++
  return cnt

[never_inline]
def public wto_world_jam_penalty(snap : WtoWorldSnap const&; pt : float3; now : float) : float
  var pen = 0.0
  for i in range(WTO_MAX_JAMS)
    if snap.jams[i].untilAt <= now
      continue
    let dSq = wto_xz_dist_sq(pt, snap.jams[i].pos)
    if dSq < 676.0
      let frac = 1.0 - sqrt(dSq) / 26.0
      pen += frac * (16.0 + float(snap.jams[i].hits) * 4.0)
  return pen

[never_inline]
def public wto_world_broadcast_radio(var snap : WtoWorldSnap&; army : int;
                                     targetEid : EntityId; pos : float3; now : float)
  for i in range(WTO_MAX_RADIO)
    if snap.radioSpots[i].untilAt > now && snap.radioSpots[i].army == army && snap.radioSpots[i].targetEid == targetEid
      snap.radioSpots[i].pos = pos
      snap.radioSpots[i].untilAt = now + 14.0
      return
  let idx = snap.radioCursor % WTO_MAX_RADIO
  snap.radioSpots[idx].pos = pos
  snap.radioSpots[idx].army = army
  snap.radioSpots[idx].targetEid = targetEid
  snap.radioSpots[idx].untilAt = now + 14.0
  snap.radioCursor = (snap.radioCursor + 1) % 100000

[never_inline]
def public wto_world_find_unit(snap : WtoWorldSnap const&; eid : EntityId) : int
  if !eid
    return -1
  for i in range(snap.unitCount)
    if snap.units[i].eid == eid
      return i
  return -1
