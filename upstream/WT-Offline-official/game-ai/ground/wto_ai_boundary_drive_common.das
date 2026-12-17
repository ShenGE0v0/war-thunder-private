// Brake before a legal route turns into an illegal movement, and return vehicles pushed outside.
options indenting = 2
options no_global_heap = true
module wto_ai_boundary_drive_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_boundary_common
require %appGame.wtoai.wto_ai_navmesh_common
require %appGame.wtoai.wto_ai_navquery_common
require %appGame.wtoai.wto_ai_follow_common
require %appGame.wtoai.wto_ai_route_common
require %appGame.wtoai.wto_ai_avoid_common
require %appGame.wtoai.wto_ai_terrain_common

def private wto_boundary_stopping_distance(speed : float) : float
  return speed * WTO_AI_NAV_TICK_SEC + wto_sq(speed) / (2.0 * WTO_AI_PF_BRAKE_DECEL)

def private wto_boundary_clear_distance(army : int; pos, dir : float3; dist, margin : float) : float
  let steps = max(1, int(ceil(dist / WTO_AI_NAV_BOUNDARY_STEP_M)))
  let stepM = dist / float(steps)
  for i in range(1, steps + 1)
    let check = pos + dir * (stepM * float(i))
    if !wto_boundary_allows(army, check, margin)
      return stepM * float(i - 1)
  return dist

// The fixed sampling increments also bound the number of margins the game caches for polygonal areas.
def private wto_boundary_hull_margin(spec : WtoVehicleSpec const&) : float
  let increment = WTO_AI_NAV_BOUNDARY_STEP_M * 0.5
  let hullRadius = sqrt(wto_sq(spec.halfLen) + wto_sq(spec.halfWid))
  return ceil(hullRadius / increment) * increment + increment

[never_inline]
def public wto_boundary_limit_drive(myPos, hullFwd, velocity : float3; var slot : WtoBotSlot&)
  assume cmd = slot.driveCmd
  if !cmd.valid || cmd.mode == WTO_DRIVE_HALT
    return
  let hullMargin = wto_boundary_hull_margin(slot.spec)
  let margin = wto_boundary_allows(slot.army, myPos, hullMargin) ? hullMargin : 0.0
  let speedNow = length(velocity.xz)
  if speedNow > 0.0
    let stoppingM = wto_boundary_stopping_distance(speedNow)
    let motion = wto_xz_normalize(velocity, hullFwd)
    if wto_boundary_clear_distance(slot.army, myPos, motion, stoppingM, margin) < stoppingM
      wto_nav_halt(myPos, hullFwd, slot)
      return
  if cmd.mode == WTO_DRIVE_PIVOT
    // A clutch or three-point turn can move the vehicle along either end of the hull.
    let turnStepM = WTO_AI_NAV_BOUNDARY_STEP_M
    if wto_boundary_clear_distance(slot.army, myPos, hullFwd, turnStepM, margin) < turnStepM
      cmd.frontClearM = min(cmd.frontClearM, slot.spec.halfLen)
    if wto_boundary_clear_distance(slot.army, myPos, -hullFwd, turnStepM, margin) < turnStepM
      cmd.rearClearM = min(cmd.rearClearM, slot.spec.halfLen)
    return
  let dir = wto_xz_normalize(cmd.desiredDir, cmd.mode == WTO_DRIVE_REVERSE ? -hullFwd : hullFwd)
  let brakingM = wto_boundary_stopping_distance(cmd.speedMps)
  let clearM = wto_boundary_clear_distance(slot.army, myPos, dir, brakingM, margin)
  if clearM < brakingM
    let decel = WTO_AI_PF_BRAKE_DECEL
    let reaction = decel * WTO_AI_NAV_TICK_SEC
    cmd.speedMps = max(0.0, sqrt(wto_sq(reaction) + 2.0 * decel * clearM) - reaction)
    if clearM <= 0.0
      slot.nav.avoidActive = false
      slot.nav.passUntil = -100.0
      slot.route.replanRequested = true
      wto_nav_halt(myPos, hullFwd, slot)

def private wto_boundary_can_return(myPos, candidate, hullFwd : float3; slot : WtoBotSlot const&) : bool
  if !wto_boundary_allows(slot.army, candidate, WTO_AI_NAV_BOUNDARY_STEP_M * 0.5)
    return false
  let dir = wto_xz_normalize(candidate - myPos, hullFwd)
  return wto_avoid_bumper(myPos, dir, slot.spec) >= WTO_AI_PF_BUMPER_STOP_M

[never_inline]
def private wto_boundary_find_return(navState : int; myPos, hullFwd : float3; slot : WtoBotSlot const&; var goal : float3&) : bool
  var nearest = myPos
  var found = false
  if navState == WTO_NAVMESH_LOADED
    found = (wto_navq_nearest(wto_route_tier(slot.spec), wto_route_filter(slot.spec), myPos,
                            WTO_AI_NAVMESH_GOAL_SNAP_M, nearest, slot.army) &&
      wto_boundary_can_return(myPos, nearest, hullFwd, slot))
  if (slot.nav.lastBattlePosValid && wto_boundary_can_return(myPos, slot.nav.lastBattlePos, hullFwd, slot) &&
      (!found || wto_xz_dist_sq(myPos, slot.nav.lastBattlePos) < wto_xz_dist_sq(myPos, nearest)))
    goal = slot.nav.lastBattlePos
    return true
  if found
    goal = nearest
    return true
  let stepM = WTO_AI_NAV_BOUNDARY_STEP_M
  let rings = int(ceil(WTO_AI_NAVMESH_GOAL_SNAP_M / stepM))
  for ring in range(1, rings + 1)
    let dist = min(float(ring) * stepM, WTO_AI_NAVMESH_GOAL_SNAP_M)
    for side in range(8)
      // Try the current heading and the other directions around the vehicle in compass order.
      let angle = float(side) * 45.0 * WTO_DEG_TO_RAD
      let dir = float3(hullFwd.x * cos(angle) - hullFwd.z * sin(angle), 0.0,
                       hullFwd.x * sin(angle) + hullFwd.z * cos(angle))
      var candidate = myPos + dir * dist
      if wto_boundary_can_return(myPos, candidate, hullFwd, slot) && wto_terrain_point_valid(slot.army, candidate)
        goal = candidate
        return true
  return false

[never_inline]
def public wto_boundary_return_to_battle(navState : int; myPos, hullFwd : float3; var slot : WtoBotSlot&) : bool
  assume nav = slot.nav
  if wto_boundary_allows(slot.army, myPos)
    if nav.returningToBattle
      nav.returningToBattle = false
      print("WTO_AI|NAV_BOUNDARY_BACK|eid={uint(slot.eid)}|pos={myPos}\n")
    if wto_boundary_allows(slot.army, myPos, WTO_AI_NAV_BOUNDARY_STEP_M * 0.5)
      nav.lastBattlePos = myPos
      nav.lastBattlePosValid = true
    return false
  if !nav.returningToBattle
    nav.returningToBattle = true
    nav.reverseUntil = -100.0
    nav.avoidActive = false
    nav.passUntil = -100.0
    slot.route.corridorLen = 0
    slot.route.pending = false
    slot.route.replanRequested = true
    print("WTO_AI|NAV_BOUNDARY_RETURN|eid={uint(slot.eid)}|pos={myPos}\n")
  var goal = myPos
  if !wto_boundary_find_return(navState, myPos, hullFwd, slot, goal)
    wto_nav_halt(myPos, hullFwd, slot)
    return true
  let dir = wto_xz_normalize(goal - myPos, hullFwd)
  let reverse = dot(dir, hullFwd) < 0.0 && slot.spec.vMaxRev > 0.0 && nav.rearClearM > slot.spec.halfLen
  var cmdDir = dir
  let mode = wto_follow_drive_mode(dir, hullFwd, reverse, cmdDir)
  let vMax = reverse ? slot.spec.vMaxRev : slot.spec.vMaxFwd
  let dist = sqrt(wto_xz_dist_sq(myPos, goal))
  let speed = min(vMax, sqrt(2.0 * WTO_AI_PF_BRAKE_DECEL * dist))
  wto_drive_cmd_set(slot.driveCmd, mode, goal, cmdDir, mode == WTO_DRIVE_PIVOT ? 0.0 : speed,
                    nav.frontClearM, nav.rearClearM)
  return true
