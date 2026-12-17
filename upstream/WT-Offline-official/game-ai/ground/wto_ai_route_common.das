// Corridor of every bot: which mesh tier and cost filter fit the vehicle, when to plan again
// (goal moved, off the corridor, timer, obstacle reported) and where the path comes from — queued
// native searches on the battle's pack, or the stock road mesh when the battle fell back.
options indenting = 2
options no_global_heap = true
module wto_ai_route_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_nav_types_common
require %appGame.wtoai.wto_ai_polyline_common
require %appGame.wtoai.wto_ai_navquery_common
require %appGame.wtoai.wto_ai_navmesh_common
require %appGame.wtoai.wto_ai_stockpath_common
require %appGame.wtoai.wto_ai_follow_common
require %appGame.wtoai.wto_ai_boundary_common

// Mesh tier by vehicle width as baked: narrow up to 2.9 m, standard up to 3.6 m, wide above.
// spec.halfWid carries the 0.18 m collision margin of wto_specs_load, removed here.
[never_inline]
def public wto_route_tier(spec : WtoVehicleSpec const&) : int
  let width = max(0.0, spec.halfWid - 0.18) * 2.0
  if width <= 2.9
    return 0
  if width <= 3.6
    return 1
  return 2

[never_inline]
def public wto_route_filter(spec : WtoVehicleSpec const&) : int
  return spec.isTracked ? 0 : 1

def private wto_route_waypoint_allowed(pos : float3; slot : WtoBotSlot const&) : bool
  return (wto_boundary_allows(slot.army, pos) &&
    (!slot.route.goalUnreachable || wto_xz_dist_sq(pos, slot.route.unreachableGoal) > wto_sq(WTO_AI_PF_REPLAN_GOAL_MOVE_M)))

// Destination of this tick: active order waypoint or relay (flank or rally) while marching,
// latching progress permanently so the bot never jumps backward to an already-visited point.
[never_inline]
def public wto_route_active_goal(myPos, finalGoal : float3; var slot : WtoBotSlot&) : float3
  let st = slot.tactics.state
  if (st != WTO_STATE_MARCH && st != WTO_STATE_RUN_AND_GUN) || slot.nav.preciseArrival
    return finalGoal
  assume ord = slot.order
  let reachSq = wto_sq(22.0)
  if ord.corridorGateValid && !ord.corridorGateReached && !wto_route_waypoint_allowed(ord.corridorGatePos, slot)
    ord.corridorGateReached = true
  if ord.corridorGateValid && !ord.corridorGateReached
    let gateDistSq = wto_xz_dist_sq(myPos, ord.corridorGatePos)
    let gateToGoal = wto_xz_normalize(finalGoal - ord.corridorGatePos, float3(1.0, 0.0, 0.0))
    let pastGate = gateDistSq <= wto_sq(68.0) && dot(myPos - ord.corridorGatePos, gateToGoal) >= -25.0
    let closerThanGate = gateDistSq <= wto_sq(110.0) && wto_xz_dist_sq(myPos, finalGoal) < wto_xz_dist_sq(ord.corridorGatePos, finalGoal)
    if gateDistSq <= 784.0 || pastGate || closerThanGate
      ord.corridorGateReached = true
    else
      return ord.corridorGatePos
  if ord.routeRelayValid && !wto_route_waypoint_allowed(ord.routeRelayPos, slot)
    ord.routeRelayValid = false
  if ord.routeRelayValid && !ord.relayReached && wto_xz_dist_sq(myPos, ord.routeRelayPos) <= reachSq
    ord.relayReached = true
  if ord.routeRelayValid && ord.rallyHold
    return ord.routeRelayPos
  let wpCount = clamp(ord.routeWaypointCount, 0, 8)
  if wpCount > 0
    while ord.routeWaypointIdx < wpCount
      let idx = max(0, ord.routeWaypointIdx)
      let wp = ord.routeWaypoints[idx]
      let nextPt = (idx + 1 < wpCount) ? ord.routeWaypoints[idx + 1] : finalGoal
      let segDir = wto_xz_normalize(nextPt - wp, float3(1.0, 0.0, 0.0))
      let wpDistSq = wto_xz_dist_sq(myPos, wp)
      let passed = dot(myPos - wp, segDir) >= 0.0 && (wpDistSq <= wto_sq(45.0) || wto_xz_dist_sq(myPos, nextPt) < wto_xz_dist_sq(wp, nextPt))
      if wpDistSq <= reachSq || passed || !wto_route_waypoint_allowed(wp, slot)
        ord.routeWaypointIdx = idx + 1
        continue
      return wp
    return finalGoal
  if ord.routeRelayValid && !ord.relayReached
    if wto_xz_dist_sq(myPos, finalGoal) > wto_xz_dist_sq(ord.routeRelayPos, finalGoal)
      return ord.routeRelayPos
    ord.relayReached = true
  return finalGoal

[never_inline]
def private wto_route_accept(myPos : float3; halfLen : float; var rt : WtoRouteState&;
                             count : int; goal : float3; truncated : bool; source : int)
  rt.corridorLen = count
  rt.segIdx = 0
  rt.segT = 0.0
  rt.offTrackM = 0.0
  rt.goal = goal
  rt.truncated = truncated
  rt.source = source
  rt.goalUnreachable = false
  if count < 2
    return
  wto_follow_track(myPos, rt)
  let footSq = wto_sq(max(2.5, halfLen))
  while rt.segIdx + 1 < rt.corridorLen - 1
    let c1 = rt.corridor[rt.segIdx + 1]
    let c2 = rt.corridor[rt.segIdx + 2]
    let d1Sq = wto_xz_dist_sq(myPos, c1)
    if d1Sq <= footSq || (d1Sq <= 25.0 && dot(c1 - myPos, c2 - c1) <= 0.0)
      rt.segIdx++
      rt.segT = 0.0
    else
      break

// Straight two-point corridor (stock fallback without a road path, or back onto the mesh).
[never_inline]
def private wto_route_straight(myPos : float3; halfLen : float; var rt : WtoRouteState&; goal : float3; source : int)
  rt.corridor[0] = myPos
  rt.corridor[1] = goal
  wto_route_accept(myPos, halfLen, rt, 2, goal, source == WTO_ROUTE_SRC_RECOVER, source)

[never_inline]
def private wto_route_no_safe_goal(now : float; myPos, goal : float3; var slot : WtoBotSlot&)
  assume rt = slot.route
  rt.corridorLen = 0
  let newFailure = !rt.goalUnreachable || wto_xz_dist_sq(rt.unreachableGoal, goal) > wto_sq(WTO_AI_PF_REPLAN_GOAL_MOVE_M)
  rt.goalUnreachable = true
  rt.unreachableGoal = goal
  rt.lastStatus = WTO_PATH_NO_GOAL
  rt.noGoalCount++
  if newFailure
    if slot.order.valid && (slot.tactics.state == WTO_STATE_MARCH || slot.tactics.state == WTO_STATE_RUN_AND_GUN)
      slot.order.expiresAt = min(slot.order.expiresAt, now)
    print("WTO_AI|ROUTE_NO_GOAL|eid={uint(slot.eid)}|tier={rt.tier}|pos={myPos}|goal={goal}\n")

[never_inline]
def private wto_route_request(navState, slotIdx : int; now : float; myPos, goal : float3; var slot : WtoBotSlot&)
  assume rt = slot.route
  rt.tier = wto_route_tier(slot.spec)
  rt.filter = wto_route_filter(slot.spec)
  rt.nextReplanAt = now + WTO_AI_PF_REPLAN_SEC
  rt.replanRequested = false
  rt.requests++
  if navState == WTO_NAVMESH_LOADED
    rt.ticket = wto_navq_path_request(slotIdx, rt.tier, rt.filter, slot.army, myPos, goal)
    rt.pending = rt.ticket > 0
    rt.pendingGoal = goal
    return
  var count = 0
  if wto_stock_path(slot.army, myPos, goal, rt.corridor, count)
    wto_route_accept(myPos, slot.spec.halfLen, rt, count, goal, false, WTO_ROUTE_SRC_STOCK)
  elif wto_boundary_segment_allowed(slot.army, myPos, goal)
    wto_route_straight(myPos, slot.spec.halfLen, rt, goal, WTO_ROUTE_SRC_STOCK)
  else
    wto_route_no_safe_goal(now, myPos, goal, slot)

// The bot stands off the mesh: head for the nearest walkable point, then plan again from there.
[never_inline]
def private wto_route_recover(now : float; myPos : float3; var slot : WtoBotSlot&)
  assume rt = slot.route
  var onMesh = myPos
  rt.nextReplanAt = now + 1.0
  if (wto_navq_nearest(rt.tier, rt.filter, myPos, WTO_AI_NAVMESH_GOAL_SNAP_M, onMesh, slot.army) &&
      wto_boundary_segment_allowed(slot.army, myPos, onMesh))
    wto_route_straight(myPos, slot.spec.halfLen, rt, onMesh, WTO_ROUTE_SRC_RECOVER)
  else
    rt.corridorLen = 0

[never_inline]
def private wto_route_poll(slotIdx : int; now : float; myPos : float3; var slot : WtoBotSlot&)
  assume rt = slot.route
  var count = 0
  var lenM = 0.0
  var truncated = false
  let status = wto_navq_path_result(slotIdx, rt.ticket, rt.corridor, count, lenM, truncated)
  if status == WTO_PATH_PENDING
    return
  rt.pending = false
  rt.lastStatus = status
  if status == WTO_PATH_FULL || status == WTO_PATH_PARTIAL
    let arriveM = wto_follow_arrive_radius(slot.spec, wto_follow_is_precise(slot))
    let canAdvance = count > 0 && (status == WTO_PATH_FULL || wto_xz_dist_sq(myPos, rt.corridor[count - 1]) > wto_sq(arriveM))
    if canAdvance && wto_boundary_corridor_allowed(slot.army, rt.corridor[0], rt.corridor, count)
      wto_route_accept(myPos, slot.spec.halfLen, rt, count, rt.pendingGoal, truncated, WTO_ROUTE_SRC_MESH)
    else
      let goal = rt.pendingGoal
      wto_route_no_safe_goal(now, myPos, goal, slot)
  elif status == WTO_PATH_NO_START
    wto_route_recover(now, myPos, slot)
  elif status == WTO_PATH_NO_GOAL
    let goal = rt.pendingGoal
    wto_route_no_safe_goal(now, myPos, goal, slot)
  else
    rt.nextReplanAt = now + 1.0

[never_inline]
def private wto_route_needs_plan(now : float; goal : float3; slot : WtoBotSlot const&) : bool
  assume rt = slot.route
  let moveSq = wto_sq(WTO_AI_PF_REPLAN_GOAL_MOVE_M)
  if rt.goalUnreachable && wto_xz_dist_sq(rt.unreachableGoal, goal) <= moveSq
    return now >= rt.nextReplanAt
  return (rt.corridorLen == 0 || rt.replanRequested || now >= rt.nextReplanAt ||
          wto_xz_dist_sq(rt.goal, goal) > moveSq || rt.offTrackM > WTO_AI_PF_OFF_TRACK_REPLAN_M ||
          rt.tier != wto_route_tier(slot.spec) || rt.filter != wto_route_filter(slot.spec))

// Per nav tick: collect a finished search, then plan again when the corridor no longer fits.
[never_inline]
def public wto_route_update(navState, slotIdx : int; now : float; myPos, goal : float3; var slot : WtoBotSlot&)
  assume rt = slot.route
  if rt.pending
    wto_route_poll(slotIdx, now, myPos, slot)
    if rt.pending && wto_xz_dist_sq(rt.pendingGoal, goal) <= wto_sq(WTO_AI_PF_REPLAN_GOAL_MOVE_M)
      return
  if wto_route_needs_plan(now, goal, slot)
    wto_route_request(navState, slotIdx, now, myPos, goal, slot)

// Bots whose corridor ahead passes near a new obstacle (wreck, rubble) plan again next tick.
[never_inline]
def public wto_route_note_obstacle(pos : float3; radiusM : float; var bots : WtoBotSlot[64]&)
  let reachSq = wto_sq(radiusM + 4.0)
  for i in range(WTO_MAX_BOTS)
    assume rt = bots[i].route
    if !bots[i].used || rt.corridorLen < 2
      continue
    let last = min(rt.corridorLen - 2, rt.segIdx + 8)
    for k in range(rt.segIdx, last + 1)
      var t = 0.0
      if wto_poly_seg_closest(rt.corridor[k], rt.corridor[k + 1], pos, t) <= reachSq
        rt.replanRequested = true
        break

// A vehicle died at `pos`: later path searches route around its wreck, nearby bots plan again.
// Where it joins other wrecks (pathFollow.wreckClusterMin within wreckClusterRadiusM) the cluster's
// centre is blocked: searches go around it and cross only when there is no other way.
[never_inline]
def public wto_route_report_wreck(world : WtoWorldSnap const&; navState : int; now : float; pos : float3;
                                  var bots : WtoBotSlot[64]&)
  if navState != WTO_NAVMESH_LOADED
    return
  wto_navq_add_dynamic(pos, WTO_AI_PF_WRECK_RADIUS_M, WTO_AI_PF_WRECK_COST_MUL, now + WTO_AI_PF_WRECK_TTL_SEC)
  var count = 1
  var sum = pos
  let rSq = wto_sq(WTO_AI_PF_WRECK_CLUSTER_M)
  for w in range(world.wreckCount)
    let d = wto_xz_dist_sq(world.wrecks[w].pos, pos)
    if d > 1.0 && d <= rSq
      count++
      sum += world.wrecks[w].pos
  if count < WTO_AI_PF_WRECK_CLUSTER_MIN
    wto_route_note_obstacle(pos, WTO_AI_PF_WRECK_RADIUS_M, bots)
    return
  let centre = sum / float(count)
  wto_navq_add_dynamic(centre, WTO_AI_PF_BLOCK_RADIUS_M, WTO_AI_PF_BLOCK_COST_MUL, now + WTO_AI_PF_WRECK_TTL_SEC)
  wto_route_note_obstacle(centre, WTO_AI_PF_BLOCK_RADIUS_M, bots)