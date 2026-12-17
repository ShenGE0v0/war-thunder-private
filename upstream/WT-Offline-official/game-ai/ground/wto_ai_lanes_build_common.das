// Builds the flank lanes of every team x capture zone and releases their 40% rally points.
// With the battle's navigation pack the paths are queued native searches (one step per call until
// built); without it (fallback) they come from the stock road mesh at once. Center: spawn to the
// zone. Flanks: spawn to a walkable relay beside the center path's middle, then on to the zone;
// a flank longer than flankMaxLengthRatio times the center path is dropped.
options indenting = 2
options no_global_heap = true
module wto_ai_lanes_build_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_nav_types_common
require %appGame.wtoai.wto_ai_terrain_common
require %appGame.wtoai.wto_ai_world_common
require %appGame.wtoai.wto_ai_polyline_common
require %appGame.wtoai.wto_ai_navquery_common
require %appGame.wtoai.wto_ai_navmesh_common
require %appGame.wtoai.wto_ai_stockpath_common
require %appGame.wtoai.wto_ai_lanes_common

[never_inline]
def private wto_lanes_slot(k, leg : int) : int
  return WTO_NAVQ_LANE_SLOT0 + k * 5 + leg

// Center path known: length and middle of the path.
[never_inline]
def private wto_lanes_set_center(k : int; pts : float3[96]; count : int; var lanes : WtoTeamLanes&)
  lanes.centerLen[k] = wto_poly_length(pts, count)
  lanes.centerMid[k] = wto_poly_sample(pts, count, 0.5)

// No center path: straight-line stand-ins, no flanks.
[never_inline]
def private wto_lanes_set_straight(world : WtoWorldSnap const&; army, capIdx, k : int; var lanes : WtoTeamLanes&)
  let spawnPt = world.teamSpawnCenter[army]
  let capPt = world.caps[capIdx].center
  lanes.centerLen[k] = max(80.0, sqrt(wto_xz_dist_sq(spawnPt, capPt)))
  lanes.centerMid[k] = lerp(spawnPt, capPt, 0.5)

// Relay of one side beside the center path's middle, on walkable ground; false when unusable.
[never_inline]
def private wto_lanes_relay(world : WtoWorldSnap const&; army, capIdx, k, side : int;
                            lanes : WtoTeamLanes const&; var relay : float3&) : bool
  let spawnPt = world.teamSpawnCenter[army]
  let capPt = world.caps[capIdx].center
  let toCap = wto_xz_normalize(capPt - spawnPt, float3(1.0, 0.0, 0.0))
  let lat = float3(-toCap.z, 0.0, toCap.x)
  let swing = clamp(sqrt(wto_xz_dist_sq(spawnPt, capPt)) * 0.34, 80.0, 260.0)
  let sign = side == 0 ? 1.0 : -1.0
  relay = wto_clamp_battle_xz(lerp(spawnPt, capPt, 0.5) + lat * (sign * swing), world.battleCenter, world.battleRadius, 45.0)
  if lanes.navState == WTO_NAVMESH_LOADED
    var onMesh = relay
    if !wto_navq_nearest(WTO_NAVMESH_TIER_STANDARD, WTO_NAVMESH_FILTER_TRACKED, relay, WTO_AI_NAVMESH_GOAL_SNAP_M, onMesh, army)
      return false
    relay = onMesh
  if !wto_terrain_point_valid(army, relay)
    return false
  return sqrt(wto_xz_dist_sq(relay, lanes.centerMid[k])) >= WTO_AI_CMD_FLANK_MIN_SEP_M

// A flank whose two legs are known: keep it when it is not too long.
[never_inline]
def private wto_lanes_accept_flank(k, side : int; leg1 : float3[96]; count1 : int; len2 : float;
                                   relay : float3; var lanes : WtoTeamLanes&)
  let fKey = k * 2 + side
  lanes.flankValid[fKey] = false
  if (wto_poly_length(leg1, count1) + len2) > lanes.centerLen[k] * WTO_AI_CMD_FLANK_MAX_RATIO
    return
  lanes.flankValid[fKey] = true
  lanes.flankRelay[fKey] = relay

// Fallback battles: every path from the stock road mesh at once.
[never_inline]
def private wto_lanes_build_stock(world : WtoWorldSnap const&; army, capIdx, k : int; var lanes : WtoTeamLanes&)
  lanes.phase[k] = WTO_LANES_BUILT
  var pts : float3[96]
  var count = 0
  if !wto_stock_path(army, world.teamSpawnCenter[army], world.caps[capIdx].center, pts, count)
    wto_lanes_set_straight(world, army, capIdx, k, lanes)
    return
  wto_lanes_set_center(k, pts, count, lanes)
  var leg2 : float3[96]
  for side in range(2)
    var relay = float3(0.0, 0.0, 0.0)
    lanes.flankValid[k * 2 + side] = false
    if !wto_lanes_relay(world, army, capIdx, k, side, lanes, relay)
      continue
    var count2 = 0
    if !wto_stock_path(army, world.teamSpawnCenter[army], relay, pts, count) || !wto_stock_path(army, relay, world.caps[capIdx].center, leg2, count2)
      continue
    wto_lanes_accept_flank(k, side, pts, count, wto_poly_length(leg2, count2), pts[count - 1], lanes)

// Queues both legs of each usable flank (slots k*5+1..4).
[never_inline]
def private wto_lanes_request_legs(world : WtoWorldSnap const&; army, capIdx, k : int; var lanes : WtoTeamLanes&)
  for side in range(2)
    var relay = float3(0.0, 0.0, 0.0)
    lanes.flankValid[k * 2 + side] = false
    lanes.ticket[k * 5 + 1 + side * 2] = 0
    lanes.ticket[k * 5 + 2 + side * 2] = 0
    if !wto_lanes_relay(world, army, capIdx, k, side, lanes, relay)
      continue
    lanes.flankRelay[k * 2 + side] = relay
    lanes.ticket[k * 5 + 1 + side * 2] = wto_navq_path_request(wto_lanes_slot(k, 1 + side * 2), WTO_NAVMESH_TIER_STANDARD,
                                                               WTO_NAVMESH_FILTER_TRACKED, army, world.teamSpawnCenter[army], relay)
    lanes.ticket[k * 5 + 2 + side * 2] = wto_navq_path_request(wto_lanes_slot(k, 2 + side * 2), WTO_NAVMESH_TIER_STANDARD,
                                                               WTO_NAVMESH_FILTER_TRACKED, army, relay, world.caps[capIdx].center)
  lanes.phase[k] = WTO_LANES_LEGS

// Center path queued: take it once found and queue the flank legs.
[never_inline]
def private wto_lanes_mesh_center(world : WtoWorldSnap const&; army, capIdx, k : int; var lanes : WtoTeamLanes&)
  var pts : float3[96]
  var count = 0
  var lenM = 0.0
  var truncated = false
  let status = wto_navq_path_result(wto_lanes_slot(k, 0), lanes.ticket[k * 5], pts, count, lenM, truncated)
  if status == WTO_PATH_PENDING
    return
  if (status != WTO_PATH_FULL && status != WTO_PATH_PARTIAL) || count < 2
    wto_lanes_set_straight(world, army, capIdx, k, lanes)
    lanes.phase[k] = WTO_LANES_BUILT
    return
  wto_lanes_set_center(k, pts, count, lanes)
  wto_lanes_request_legs(world, army, capIdx, k, lanes)

// Flank legs queued: once none is pending, keep the flanks whose legs both arrived.
[never_inline]
def private wto_lanes_mesh_legs(k : int; var lanes : WtoTeamLanes&)
  var leg1 : float3[96]
  var leg2 : float3[96]
  for side in range(2)
    var count1 = 0
    var count2 = 0
    var len1 = 0.0
    var len2 = 0.0
    var trunc1 = false
    var trunc2 = false
    let t1 = lanes.ticket[k * 5 + 1 + side * 2]
    let t2 = lanes.ticket[k * 5 + 2 + side * 2]
    if t1 == 0 || t2 == 0
      continue
    let s1 = wto_navq_path_result(wto_lanes_slot(k, 1 + side * 2), t1, leg1, count1, len1, trunc1)
    let s2 = wto_navq_path_result(wto_lanes_slot(k, 2 + side * 2), t2, leg2, count2, len2, trunc2)
    if s1 == WTO_PATH_PENDING || s2 == WTO_PATH_PENDING
      return
    lanes.ticket[k * 5 + 1 + side * 2] = 0
    lanes.ticket[k * 5 + 2 + side * 2] = 0
    if s1 == WTO_PATH_FULL && s2 == WTO_PATH_FULL && count1 >= 2
      wto_lanes_accept_flank(k, side, leg1, count1, len2, lanes.flankRelay[k * 2 + side], lanes)
  lanes.phase[k] = WTO_LANES_BUILT

// Builds (or advances the building of) the lanes of one team x capture zone.
[never_inline]
def public wto_lanes_ensure_cap(world : WtoWorldSnap const&; army, capIdx : int; var lanes : WtoTeamLanes&)
  let k = wto_lanes_cap_key(army, capIdx)
  if lanes.phase[k] == WTO_LANES_BUILT || capIdx < 0 || capIdx >= world.capCount || !world.teamSpawnValid[army]
    return
  if lanes.navState != WTO_NAVMESH_LOADED
    if lanes.navState == WTO_NAVMESH_FALLBACK || lanes.navState == WTO_NAVMESH_OFF
      wto_lanes_build_stock(world, army, capIdx, k, lanes)
    return
  if lanes.phase[k] == WTO_LANES_IDLE
    lanes.ticket[k * 5] = wto_navq_path_request(wto_lanes_slot(k, 0), WTO_NAVMESH_TIER_STANDARD, WTO_NAVMESH_FILTER_TRACKED,
                                                army, world.teamSpawnCenter[army], world.caps[capIdx].center)
    lanes.phase[k] = WTO_LANES_CENTER
  elif lanes.phase[k] == WTO_LANES_CENTER
    wto_lanes_mesh_center(world, army, capIdx, k, lanes)
  else
    wto_lanes_mesh_legs(k, lanes)

[never_inline]
def private wto_lanes_sample_wps(myPos : float3; rtOut : WtoVantageRouteOut const&; var ord : WtoTaskOrder&)
  if !rtOut.found || rtOut.pointCount < 2
    return
  let toGoal = wto_xz_normalize(ord.goalPos - myPos, float3(1.0, 0.0, 0.0))
  let myGoalDist = sqrt(wto_xz_dist_sq(myPos, ord.goalPos))
  if myGoalDist <= 140.0
    return
  var validPts : float3[24]
  for z in range(24)
    validPts[z] = float3(0.0, 0.0, 0.0)
  var validN = 0
  for i in range(rtOut.pointCount)
    let wp = rtOut.points[i]
    let wpGoalDist = sqrt(wto_xz_dist_sq(wp, ord.goalPos))
    let along = dot(float3(wp.x - myPos.x, 0.0, wp.z - myPos.z), toGoal)
    if along > 35.0 && wpGoalDist < myGoalDist - 45.0 && wpGoalDist > 95.0
      validPts[validN] = wp
      validN++
  if validN <= 0
    return
  let take = min(4, validN)
  var prevDistSq = wto_sq(myGoalDist)
  for k in range(take)
    let idx = take == 1 ? (validN / 2) : ((k * (validN - 1)) / (take - 1))
    let wp = validPts[idx]
    let dSq = wto_xz_dist_sq(wp, ord.goalPos)
    if dSq + 900.0 >= prevDistSq
      continue
    if ord.routeWaypointCount > 0 && wto_xz_dist_sq(wp, ord.routeWaypoints[ord.routeWaypointCount - 1]) < 1225.0
      continue
    ord.routeWaypoints[ord.routeWaypointCount] = wp
    ord.routeWaypointCount++
    prevDistSq = dSq

[never_inline]
def private wto_lanes_fallback_relay(world : WtoWorldSnap const&; army, capIdx : int; myPos : float3;
                                     lanes : WtoTeamLanes const&; var ord : WtoTaskOrder&)
  let ck = wto_lanes_cap_key(army, capIdx)
  let capPt = world.caps[capIdx].center
  let gRel = float3(ord.goalPos.x - capPt.x, 0.0, ord.goalPos.z - capPt.z)
  let toGoal = wto_xz_normalize(ord.goalPos - myPos, float3(1.0, 0.0, 0.0))
  let myGoalSq = wto_xz_dist_sq(myPos, ord.goalPos)
  var bestSide = -1
  var bestDot = 0.0
  for side in range(2)
    if lanes.flankValid[ck * 2 + side]
      let relay = lanes.flankRelay[ck * 2 + side]
      let sideDot = dot(float3(relay.x - capPt.x, 0.0, relay.z - capPt.z), gRel)
      if sideDot > bestDot
        bestDot = sideDot
        bestSide = side
  if bestSide >= 0
    let relay = lanes.flankRelay[ck * 2 + bestSide]
    let ahead = dot(float3(relay.x - myPos.x, 0.0, relay.z - myPos.z), toGoal) > 25.0
    if ahead && wto_xz_dist_sq(relay, ord.goalPos) + 1225.0 < myGoalSq
      ord.laneId = bestSide + 1
      ord.routeRelayValid = true
      ord.routeRelayPos = relay

[never_inline]
def public wto_lanes_assign_route(world : WtoWorldSnap const&; army, capIdx, cmdRole, slotRank : int;
                                  myPos : float3; vantLoaded : bool; lanes : WtoTeamLanes const&;
                                  var ord : WtoTaskOrder&)
  ord.laneId = WTO_LANE_CENTER
  ord.routeRelayValid = false
  ord.relayReached = false
  ord.rallyHold = false
  ord.routeWaypointCount = 0
  ord.routeWaypointIdx = 0
  if abs(ord.corridorId) == 2
    ord.routeIdx = -1
    ord.laneId = ord.corridorId < 0 ? WTO_LANE_LEFT : WTO_LANE_RIGHT
    return
  if !vantLoaded
    if cmdRole == WTO_CMD_FLANK
      wto_lanes_fallback_relay(world, army, capIdx, myPos, lanes, ord)
    return
  var rtOut = WtoVantageRouteOut()
  var pickedRank = slotRank % 3
  if cmdRole == WTO_CMD_FLANK || ord.corridorId != 0
    let mySpawn = world.teamSpawnValid[army] ? world.teamSpawnCenter[army] : myPos
    let capPt = world.caps[capIdx].center
    let axis = wto_xz_normalize(capPt - mySpawn, float3(1.0, 0.0, 0.0))
    let lat = float3(-axis.z, 0.0, axis.x)
    let wantSign = ord.corridorId != 0 ? (ord.corridorId > 0 ? 1.0 : -1.0) : (dot(float3(ord.goalPos.x - capPt.x, 0.0, ord.goalPos.z - capPt.z), lat) >= 0.0 ? 1.0 : -1.0)
    var bestSc = -1.0e12
    for r in range(3)
      var cand = WtoVantageRouteOut()
      if wto_navq_vantage_route(army, capIdx, r, cand) && cand.pointCount >= 2
        let mid = (cand.points[cand.pointCount / 3] + cand.points[(cand.pointCount * 2) / 3]) * 0.5
        let sc = dot(float3(mid.x - capPt.x, 0.0, mid.z - capPt.z), lat) * wantSign
        if sc > bestSc
          bestSc = sc
          pickedRank = r
          rtOut = cand
    ord.laneId = wantSign >= 0.0 ? WTO_LANE_LEFT : WTO_LANE_RIGHT
  else
    wto_navq_vantage_route(army, capIdx, pickedRank, rtOut)
    ord.laneId = pickedRank % 3
  ord.routeIdx = pickedRank
  wto_lanes_sample_wps(myPos, rtOut, ord)
