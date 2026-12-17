// 5-corridor opening spread, left-to-right spawn lateral ranking, and opening corridor gates.
options indenting = 2
options no_global_heap = true
module wto_ai_commander_corridors_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_terrain_common
require %appGame.wtoai.wto_ai_navquery_common
require %appGame.wtoai.wto_ai_navmesh_common
require %appGame.wtoai.wto_ai_lanes_common
require %appGame.wtoai.wto_ai_commander_anchors_common

[never_inline]
def public wto_cmd_battle_lat_axis(world : WtoWorldSnap const&; army : int) : float3
  let mySpawn = world.teamSpawnValid[army] ? world.teamSpawnCenter[army] : world.battleCenter
  let enemy = army == 1 ? 2 : 1
  var fwdRef = mySpawn + float3(1.0, 0.0, 0.0)
  if wto_xz_dist_sq(mySpawn, world.battleCenter) > 100.0
    fwdRef = world.battleCenter
  elif world.teamSpawnValid[enemy] && wto_xz_dist_sq(mySpawn, world.teamSpawnCenter[enemy]) > 100.0
    fwdRef = world.teamSpawnCenter[enemy]
  elif world.capCount > 0 && wto_xz_dist_sq(mySpawn, world.caps[0].center) > 100.0
    fwdRef = world.caps[0].center
  let fwd = wto_xz_normalize(fwdRef - mySpawn, float3(1.0, 0.0, 0.0))
  return float3(-fwd.z, 0.0, fwd.x)

def public wto_cmd_corridor_lat_offset(world : WtoWorldSnap const&; corridorId : int) : float
  let rad = world.battleRadius > 50.0 ? world.battleRadius : 800.0
  return float(corridorId) * 0.5 * rad * WTO_AI_CMD_CORRIDOR_WIDTH_FRAC

def private wto_cmd_is_outer_role(role : int) : bool
  return role == WTO_CMD_RESERVE || role == WTO_CMD_FLANK

[never_inline]
def private wto_cmd_assign_outer_corridors(army, dCount, nOuter : int; dRole : int[64];
                                           capLat : float[64]; var dCorridor : int[64]&)
  var left2 = (army & 1) == 0 ? ((nOuter + 1) / 2) : (nOuter / 2)
  var right2 = nOuter - left2
  for di in range(dCount)
    if !wto_cmd_is_outer_role(dRole[di])
      continue
    if capLat[di] < -80.0 && left2 > 0
      dCorridor[di] = -2
      left2--
    elif capLat[di] > 80.0 && right2 > 0
      dCorridor[di] = 2
      right2--
  var sideIdx = left2 >= right2 ? 0 : 1
  for di in range(dCount)
    if !wto_cmd_is_outer_role(dRole[di]) || dCorridor[di] != 0
      continue
    if (sideIdx & 1) == 0 && left2 > 0
      dCorridor[di] = -2
      left2--
    elif right2 > 0
      dCorridor[di] = 2
      right2--
    elif left2 > 0
      dCorridor[di] = -2
      left2--
    sideIdx++

[never_inline]
def private wto_cmd_pick_inner_slot(pref : int; var left1, right1, center0 : int&) : int
  if pref < 0 && left1 > 0
    left1--
    return -1
  if pref > 0 && right1 > 0
    right1--
    return 1
  if pref == 0 && center0 > 0
    center0--
    return 0
  if center0 > 0
    center0--
    return 0
  if left1 >= right1 && left1 > 0
    left1--
    return -1
  if right1 > 0
    right1--
    return 1
  return 0

[never_inline]
def private wto_cmd_assign_inner_corridors(army, dCount, nInner : int; dRole : int[64];
                                           capLat : float[64]; var dCorridor : int[64]&)
  let nMidHalf = clamp(int(round(float(dCount) * 0.16)), 0, nInner / 2)
  var left1 = nMidHalf
  var right1 = nMidHalf
  var center0 = max(0, nInner - 2 * nMidHalf)
  var assigned : bool[64]
  for z in range(WTO_MAX_BOTS)
    assigned[z] = wto_cmd_is_outer_role(dRole[z])
  for di in range(dCount)
    if !assigned[di] && dRole[di] == WTO_CMD_ASSAULT
      let pref = capLat[di] < -80.0 ? -1 : (capLat[di] > 80.0 ? 1 : 0)
      dCorridor[di] = wto_cmd_pick_inner_slot(pref, left1, right1, center0)
      assigned[di] = true
  for di in range(dCount)
    if !assigned[di] && abs(capLat[di]) > 80.0
      let pref = capLat[di] < -80.0 ? -1 : 1
      dCorridor[di] = wto_cmd_pick_inner_slot(pref, left1, right1, center0)
      assigned[di] = true
  var phase = army & 1
  for di in range(dCount)
    if !assigned[di]
      let m = phase % 3
      let pref = m == 0 ? -1 : (m == 1 ? 1 : 0)
      dCorridor[di] = wto_cmd_pick_inner_slot(pref, left1, right1, center0)
      assigned[di] = true
      phase++

[never_inline]
def public wto_cmd_assign_corridors(world : WtoWorldSnap const&; army, dCount : int;
                                    dCap, dRole : int[64]; var dCorridor : int[64]&)
  let latAxis = wto_cmd_battle_lat_axis(world, army)
  let mySpawn = world.teamSpawnValid[army] ? world.teamSpawnCenter[army] : world.battleCenter
  var capLat : float[64]
  var nOuter = 0
  for z in range(WTO_MAX_BOTS)
    dCorridor[z] = 0
    capLat[z] = 0.0
  for di in range(dCount)
    let c = clamp(dCap[di], 0, max(0, world.capCount - 1))
    if world.capCount > 0
      capLat[di] = dot(float3(world.caps[c].center.x - mySpawn.x, 0.0, world.caps[c].center.z - mySpawn.z), latAxis)
    if wto_cmd_is_outer_role(dRole[di])
      nOuter++
  wto_cmd_assign_outer_corridors(army, dCount, nOuter, dRole, capLat, dCorridor)
  wto_cmd_assign_inner_corridors(army, dCount, dCount - nOuter, dRole, capLat, dCorridor)

[never_inline]
def public wto_cmd_compute_lat_ranks(world : WtoWorldSnap const&; army, candCount : int;
                                     candPos : float3[64]; var normBotLat : float[64]&)
  let latAxis = wto_cmd_battle_lat_axis(world, army)
  let mySpawn = world.teamSpawnValid[army] ? world.teamSpawnCenter[army] : world.battleCenter
  var botLat : float[64]
  for z in range(WTO_MAX_BOTS)
    botLat[z] = 0.0
    normBotLat[z] = 0.0
  for ci in range(candCount)
    botLat[ci] = dot(float3(candPos[ci].x - mySpawn.x, 0.0, candPos[ci].z - mySpawn.z), latAxis)
  for ci in range(candCount)
    var rank = 0
    for cj in range(candCount)
      if cj != ci && (botLat[cj] < botLat[ci] || (botLat[cj] == botLat[ci] && cj < ci))
        rank++
    normBotLat[ci] = candCount > 1 ? (2.0 * float(rank) / float(candCount - 1) - 1.0) : 0.0

[never_inline]
def public wto_cmd_assign_corridor_gate(world : WtoWorldSnap const&; army, capIdx : int; now : float;
                                        myPos : float3; navState : int; isTracked : bool;
                                        var ord : WtoTaskOrder&)
  ord.corridorGateValid = false
  ord.corridorGateReached = false
  ord.corridorGatePos = float3(0.0, 0.0, 0.0)
  if ord.corridorId == 0 || capIdx < 0 || capIdx >= world.capCount
    return
  if (now - world.matchStartAt) >= 75.0 && wto_xz_dist_sq(myPos, ord.goalPos) <= wto_sq(220.0)
    return
  if wto_xz_dist_sq(myPos, ord.goalPos) <= wto_sq(140.0)
    return
  let capPt = world.caps[capIdx].center
  let latAxis = wto_cmd_battle_lat_axis(world, army)
  let basePt = lerp(myPos, capPt, 0.42)
  let fullLat = wto_cmd_corridor_lat_offset(world, ord.corridorId)
  let filter = isTracked ? 0 : 1
  for step in range(3)
    let frac = step == 0 ? 1.0 : (step == 1 ? 0.68 : 0.40)
    var rawGate = wto_clamp_battle_xz(basePt + latAxis * (fullLat * frac), world.battleCenter, world.battleRadius, 45.0)
    rawGate = wto_cmd_clamp_away_enemy_spawn(world, army, rawGate)
    var snappedGate = rawGate
    let ok = navState == WTO_NAVMESH_LOADED ? wto_navq_nearest(1, filter, rawGate, 65.0, snappedGate) : wto_terrain_point_valid(army, snappedGate)
    if !ok
      continue
    snappedGate = wto_cmd_clamp_away_enemy_spawn(world, army, snappedGate)
    if dot(float3(snappedGate.x - myPos.x, 0.0, snappedGate.z - myPos.z), float3(ord.goalPos.x - myPos.x, 0.0, ord.goalPos.z - myPos.z)) > 20.0
      if wto_xz_dist_sq(snappedGate, ord.goalPos) > wto_sq(55.0)
        ord.corridorGateValid = true
        ord.corridorGatePos = snappedGate
        ord.corridorGateReached = false
        return

[never_inline]
def public wto_cmd_stagger_departure(world : WtoWorldSnap const&; now : float;
                                      candCount : int; cands : int[64]; candPos : float3[64];
                                      var bots : WtoBotSlot[64]&)
  if (now - world.matchStartAt) > 20.0
    return
  for i in range(candCount)
    assume ord = bots[cands[i]].order
    if !ord.valid || ord.role == WTO_CMD_ASSAULT
      ord.departHoldUntil = -100.0
      continue
    let myPos = candPos[i]
    let firstAim = (ord.corridorGateValid && !ord.corridorGateReached) ? ord.corridorGatePos : (ord.routeWaypointCount > 0 ? ord.routeWaypoints[0] : ord.goalPos)
    let dir = wto_xz_normalize(firstAim - myPos, float3(1.0, 0.0, 0.0))
    let lat = float3(-dir.z, 0.0, dir.x)
    var ahead = 0
    for j in range(candCount)
      if i != j
        let delta = candPos[j] - myPos
        let along = dot(delta, dir)
        if along > 1.5 && along < 28.0 && abs(dot(delta, lat)) < 5.2
          ahead++
    if ahead > 0 && ord.departHoldUntil < 0.0
      ord.departHoldUntil = now + min(7.0, float(ahead) * 1.5)

[never_inline]
def public wto_cmd_no_caps(world : WtoWorldSnap const&; army : int; now : float; airActive : bool;
                           candCount : int; cands : int[64]; spaaCount : int; spaaIdx : int[64];
                           spaaPos : float3[64]; var bots : WtoBotSlot[64]&)
  for ci in range(candCount)
    assume ord = bots[cands[ci]].order
    ord.role = WTO_CMD_OVERWATCH
    ord.capIndex = -1
    ord.laneId = WTO_LANE_CENTER
    ord.corridorId = 0
    ord.corridorGateValid = false
    ord.corridorGateReached = false
    ord.corridorGatePos = float3(0.0, 0.0, 0.0)
    ord.routeIdx = -1
    ord.routeRelayValid = false
    ord.routeWaypointCount = 0
    ord.routeWaypointIdx = 0
    ord.rallyHold = false
    ord.hasCover = false
    ord.preciseStance = false
    ord.hasAltGoal = false
    ord.retreatPtCount = 0
    ord.hasWatchDir = false
    ord.goalPos = wto_cmd_clamp_away_enemy_spawn(world, army, world.battleCenter)
    ord.urgency = WTO_URGENCY_MED
    ord.maxStopRangeM = WTO_AI_FC_MAX_RANGE_M
    ord.assignedAt = now
    ord.expiresAt = now + 30.0
    ord.valid = true
  for si in range(spaaCount)
    wto_cmd_assign_spaa(world, now, spaaPos[si], world.battleCenter, airActive, bots[spaaIdx[si]])
