// Navigation layer per bot tick: turns the tactics goal into a drive command (stand/pivot,
// tactical reverse, unstick, or corridor following with traffic avoidance and threat guard).
options indenting = 2
options no_global_heap = true
module wto_ai_nav_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_nav_types_common
require %appGame.wtoai.wto_ai_terrain_common
require %appGame.wtoai.wto_ai_navquery_common
require %appGame.wtoai.wto_ai_navmesh_common
require %appGame.wtoai.wto_ai_route_common
require %appGame.wtoai.wto_ai_follow_common
require %appGame.wtoai.wto_ai_facing_common
require %appGame.wtoai.wto_ai_avoid_common
require %appGame.wtoai.wto_ai_traffic_common
require %appGame.wtoai.wto_ai_traffic_geometry_common
require %appGame.wtoai.wto_ai_unstick_common
require %appGame.wtoai.wto_ai_boundary_common
require %appGame.wtoai.wto_ai_boundary_drive_common

def private wto_nav_retreat_stalled(now : float; myPos : float3; var tac : WtoTacticsState&) : bool
  if tac.retreatMoveCheckAt < -50.0
    tac.retreatMoveOrigin = myPos
    tac.retreatMoveCheckAt = now + 0.75
    return false
  if now < tac.retreatMoveCheckAt
    return false
  let stalled = wto_xz_dist_sq(myPos, tac.retreatMoveOrigin) < 0.06
  tac.retreatMoveOrigin = myPos
  tac.retreatMoveCheckAt = stalled ? -100.0 : (now + 0.75)
  return stalled

// Ridge withdrawal and backing into cover: reverse to the goal when rear bumper & traffic are clear.
[never_inline]
def private wto_nav_tactical_reverse(navState : int; now : float; myPos, hullFwd : float3; var slot : WtoBotSlot&) : bool
  let st = slot.tactics.state
  if st != WTO_STATE_RIDGE_WITHDRAW && !(st == WTO_STATE_RETREAT_COVER && slot.tactics.retreatReverse)
    slot.tactics.retreatMoveCheckAt = -100.0
    return false
  let goal = slot.tactics.moveGoal
  let dist = sqrt(wto_xz_dist_sq(myPos, goal))
  if dist < WTO_AI_BHV_STANCE_ARRIVE_M
    slot.tactics.retreatMoveCheckAt = -100.0
    slot.nextTacticsAt = now
    wto_nav_stand(myPos, hullFwd, slot)
    return true
  let rearGapM = slot.nav.rearClearM - slot.spec.halfLen
  if rearGapM < 1.0 || slot.nav.rearTrafficSpeedCap < 0.55 || slot.spec.vMaxRev < 0.8
    slot.tactics.retreatMoveCheckAt = -100.0
    return false
  let dir = wto_xz_normalize(goal - myPos, -hullFwd)
  let scrapeCos = cos(WTO_AI_BHV_SIDESCRAPE_MAX_DEG * WTO_DEG_TO_RAD)
  let threatOk = (!slot.tactics.faceFromThreat ||
    (st == WTO_STATE_RETREAT_COVER ? dot(hullFwd, slot.tactics.faceThreatDir) >= scrapeCos : dot(dir, slot.tactics.faceThreatDir) <= -0.60))
  if dot(dir, -hullFwd) < 0.25 || !threatOk
    slot.tactics.retreatMoveCheckAt = -100.0
    return false
  if navState == WTO_NAVMESH_LOADED && slot.route.tier >= 0
    var frac = 0.0
    if wto_navq_raycast(slot.route.tier, slot.route.filter, myPos, goal, frac) == 0 && frac * dist < 3.0
      slot.tactics.retreatMoveCheckAt = -100.0
      return false
  if wto_nav_retreat_stalled(now, myPos, slot.tactics)
    return false
  slot.nav.steerDir = dir
  slot.nav.stuckCheckAt = -100.0
  slot.nav.orbitCheckAt = -100.0
  let speed = min(slot.spec.vMaxRev, slot.nav.rearTrafficSpeedCap)
  wto_drive_cmd_set(slot.driveCmd, WTO_DRIVE_REVERSE, goal, dir, speed, slot.nav.frontClearM, slot.nav.rearClearM)
  return true

// When backing out under threat gets blocked behind, hold frontal armor instead of turning broadside.
[never_inline]
def private wto_nav_abort_blocked_retreat(now : float; myPos, hullFwd : float3; var slot : WtoBotSlot&) : bool
  assume tac = slot.tactics
  if tac.state != WTO_STATE_RIDGE_WITHDRAW && !(tac.state == WTO_STATE_RETREAT_COVER && tac.retreatReverse)
    return false
  if tac.state == WTO_STATE_RIDGE_WITHDRAW
    tac.ridgeFailedAt = now
  tac.withdrawUntil = -100.0
  tac.retreatUntil = -100.0
  tac.retreatMoveCheckAt = -100.0
  tac.coverFailedAt = now
  slot.nextTacticsAt = now
  wto_nav_stand(myPos, hullFwd, slot)
  return true

// Prevents open-ground broadside turns while allowing diagonal sidescrape peek/pullback near cover.
[never_inline]
def private wto_nav_threat_guard(now : float; myPos, hullFwd, dir : float3;
                                 var reverse : bool&; var slot : WtoBotSlot&) : bool
  if wto_face_allow_move(myPos, hullFwd, dir, slot, reverse)
    return true
  if slot.tactics.state == WTO_STATE_PEEK_OUT
    slot.tactics.duel.peekUntil = -100.0
  if slot.tactics.state == WTO_STATE_REPOSITION
    slot.tactics.repositionActive = false
  slot.nextTacticsAt = now
  wto_nav_stand(myPos, hullFwd, slot)
  return false

// Surface, flags and room to the mesh edge under the bot (battles with a pack only).
[never_inline]
def private wto_nav_probe_mesh(navState : int; myPos : float3; var slot : WtoBotSlot&)
  assume nav = slot.nav
  nav.onMesh = false
  nav.wallDistM = 99.0
  nav.surfaceArea = 0
  nav.chokepoint = false
  if navState != WTO_NAVMESH_LOADED || slot.route.tier < 0
    return
  var probe = WtoNavProbeOut()
  if !wto_navq_probe(slot.route.tier, slot.route.filter, myPos, WTO_AI_PF_NARROW_WALL_M + 1.0, probe) || !probe.onMesh
    return
  nav.onMesh = true
  nav.wallDistM = probe.wallDistM
  nav.surfaceArea = probe.area
  nav.chokepoint = (probe.flags & WTO_NAVQ_FLAG_CHOKEPOINT) != 0

// Straight-line visible lookahead point, skipping any corner already under the hull.
[never_inline]
def private wto_nav_visible_target(navState : int; myPos : float3; lookM : float; slot : WtoBotSlot const&) : float3
  assume rt = slot.route
  var look = lookM
  var target = wto_follow_target(rt, look)
  let useMesh = navState == WTO_NAVMESH_LOADED && rt.tier >= 0 && rt.source == WTO_ROUTE_SRC_MESH
  for _try in range(3)
    var frac = 0.0
    if wto_boundary_segment_allowed(slot.army, myPos, target)
      if useMesh
        if wto_navq_raycast(rt.tier, rt.filter, myPos, target, frac) != 0
          return target
      else
        let seg = target - myPos
        let segDist = wto_xz_len(seg)
        if segDist <= 2.5
          return target
        let segDir = wto_xz_normalize(seg, float3(1.0, 0.0, 0.0))
        if (wto_terrain_hard_ray(myPos + float3(0.0, 1.0, 0.0), segDir, segDist) >= segDist - 0.5 &&
            !wto_terrain_has_cliff_ahead(myPos, segDir, min(segDist, 16.0)))
          return target
    look *= 0.5
    target = wto_follow_target(rt, look)
  let minSq = wto_sq(max(2.5, slot.spec.halfLen))
  var idx = min(rt.segIdx + 1, rt.corridorLen - 1)
  while idx < rt.corridorLen - 1 && wto_xz_dist_sq(myPos, rt.corridor[idx]) <= minSq
    idx++
  return rt.corridor[idx]

// A fresh obstacle in front for bumperBlockSec: mark it for path searches and plan again.
[never_inline]
def private wto_nav_bumper_block(navState : int; now : float; myPos, dir : float3; clear : float; var slot : WtoBotSlot&)
  assume nav = slot.nav
  if clear >= WTO_AI_PF_BUMPER_STOP_M + 0.5
    nav.bumperBlockedSince = -100.0
    return
  if nav.bumperBlockedSince < -50.0
    nav.bumperBlockedSince = now
    return
  if now - nav.bumperBlockedSince < WTO_AI_PF_BUMPER_BLOCK_SEC
    return
  nav.bumperBlockedSince = -100.0
  let spot = myPos + dir * (slot.spec.halfLen + clear + 1.0)
  if navState == WTO_NAVMESH_LOADED
    wto_navq_add_dynamic(spot, WTO_AI_PF_RUBBLE_RADIUS_M, WTO_AI_PF_RUBBLE_COST_MUL, now + WTO_AI_PF_RUBBLE_TTL_SEC)
  slot.route.replanRequested = true
  print("WTO_AI|NAV_BLOCKED|eid={uint(slot.eid)}|pos={myPos}|spot={spot}\n")

[never_inline]
def private wto_nav_speed(navState : int; now : float; myPos, dir : float3; lookM : float; narrow, precise : bool;
                          var slot : WtoBotSlot&) : float
  var speed = min(slot.tactics.desiredSpeedMps, wto_follow_speed_cap(slot.route, slot.spec, lookM, precise))
  if narrow
    speed = min(speed, WTO_AI_PF_NARROW_SPEED_MPS)
  speed = min(speed, slot.nav.avoidSpeedCap)
  let clear = wto_avoid_bumper(myPos, dir, slot.spec)
  slot.nav.bumperClearM = clear
  if clear < WTO_AI_PF_BUMPER_RAY_M
    speed = min(speed, max(0.0, clear - WTO_AI_PF_BUMPER_STOP_M) * 1.2)
  wto_nav_bumper_block(navState, now, myPos, dir, clear, slot)
  return speed

[never_inline]
def private wto_nav_follow(var world : WtoWorldSnap&; navState : int; now : float; myPos, hullFwd : float3;
                           var slot : WtoBotSlot&)
  assume rt = slot.route
  let precise = wto_follow_is_precise(slot)
  if rt.corridorLen == 0 || wto_follow_arrived(rt, myPos, wto_follow_arrive_radius(slot.spec, precise))
    wto_nav_halt(myPos, hullFwd, slot)
    return
  wto_follow_track(myPos, rt)
  wto_face_reverse_update(now, myPos, hullFwd, slot)
  var reverse = slot.tactics.reverseTravel
  let lead = reverse ? -hullFwd : hullFwd
  let speedNow = abs(slot.drive.lastVFwd)
  let lookM = wto_follow_lookahead(slot.spec, speedNow)
  let pathTarget = wto_nav_visible_target(navState, myPos, lookM, slot)
  if !wto_boundary_segment_allowed(slot.army, myPos, pathTarget)
    slot.route.replanRequested = true
    wto_nav_halt(myPos, hullFwd, slot)
    return
  let pathDir = wto_xz_normalize(pathTarget - myPos, lead)
  let narrow = slot.nav.wallDistM < WTO_AI_PF_NARROW_WALL_M || slot.nav.chokepoint
  wto_traffic_update(world, navState, now, myPos, pathDir, speedNow, narrow, slot)
  if wto_traffic_in_contact(now, slot.nav)
    wto_unstick_contact(world, navState, now, myPos, hullFwd, slot)
    if !wto_unstick_reversing(now, myPos, slot)
      wto_nav_halt(myPos, hullFwd, slot)
    return
  if slot.nav.avoidActive && !wto_boundary_segment_allowed(slot.army, myPos, slot.nav.avoidTarget)
    slot.nav.avoidActive = false
    slot.nav.passUntil = -100.0
  let target = slot.nav.avoidActive ? slot.nav.avoidTarget : pathTarget
  let dir = wto_xz_normalize(target - myPos, lead)
  if !wto_nav_threat_guard(now, myPos, hullFwd, dir, reverse, slot)
    return
  var speed = wto_nav_speed(navState, now, myPos, dir, lookM, narrow, precise, slot)
  speed = min(speed, reverse ? min(slot.spec.vMaxRev, slot.nav.rearTrafficSpeedCap) : slot.nav.frontTrafficSpeedCap)
  slot.nav.steerDir = dir
  var cmdDir = dir
  let mode = wto_follow_drive_mode(dir, hullFwd, reverse, cmdDir)
  if mode == WTO_DRIVE_PIVOT && !wto_face_allow_pivot(myPos, cmdDir, slot)
    wto_nav_stand(myPos, hullFwd, slot)
    return
  wto_drive_cmd_set(slot.driveCmd, mode, target, cmdDir, mode == WTO_DRIVE_PIVOT ? 0.0 : speed, slot.nav.frontClearM, slot.nav.rearClearM)
  let ahead = myPos + dir * 6.0
  wto_unstick_watch(world, navState, now, myPos, hullFwd, ahead, slot.tactics.desiredSpeedMps > 1.2 && now >= slot.nav.yieldUntil, slot)
  wto_unstick_orbit_watch(world, navState, now, myPos, hullFwd, ahead, slot.tactics.desiredSpeedMps > 1.0 && now >= slot.nav.yieldUntil, slot)

// Check both ends in the chassis frame at low (0.75m) and mid (1.40m) heights plus traffic.
[never_inline]
def private wto_nav_clearance(world : WtoWorldSnap const&; myPos, rawHullFwd, hullFwd : float3; var slot : WtoBotSlot&)
  let slopeY = clamp(rawHullFwd.y, -0.30, 0.38)
  let fwdRayDir = normalize(float3(hullFwd.x, slopeY, hullFwd.z))
  let probeLo = myPos + float3(0.0, 0.75, 0.0)
  let probeHi = myPos + float3(0.0, 1.40, 0.0)
  var traffic = WtoTrafficClearance()
  wto_traffic_clearance(world, myPos, hullFwd, slot, traffic)
  assume nav = slot.nav
  let frontLo = wto_terrain_hard_ray(probeLo, fwdRayDir, 12.0)
  let rearLo = wto_terrain_hard_ray(probeLo, -fwdRayDir, 12.0)
  let frontRay = min(frontLo < 11.95 ? frontLo : 24.0, wto_terrain_hard_ray(probeHi, fwdRayDir, 24.0))
  let rearRay = min(rearLo < 11.95 ? rearLo : 18.0, wto_terrain_hard_ray(probeHi, -fwdRayDir, 18.0))
  nav.frontClearM = min(frontRay, traffic.frontM)
  nav.rearClearM = min(rearRay, traffic.rearM)
  let speed = slot.drive.lastVFwd
  nav.frontTrafficSpeedCap = wto_traffic_brake_speed(traffic.frontM, traffic.frontSpeed, max(0.0, speed), slot.spec.halfLen)
  nav.rearTrafficSpeedCap = wto_traffic_brake_speed(traffic.rearM, traffic.rearSpeed, max(0.0, -speed), slot.spec.halfLen)

[never_inline]
def private wto_nav_choose_drive(var world : WtoWorldSnap&; navState, slotIdx : int; now : float;
                                  myPos, hullFwd : float3; var slot : WtoBotSlot&)
  let st = slot.tactics.state
  if st == WTO_STATE_RETREAT_COVER && slot.tactics.retreatReverse
    slot.tactics.reverseTravel = true
  elif st != WTO_STATE_MARCH && st != WTO_STATE_RUN_AND_GUN
    slot.tactics.reverseTravel = false
  if st == WTO_STATE_HULL_ANGLE || st == WTO_STATE_SHORT_HALT || st == WTO_STATE_COVER_RELOAD
    slot.tactics.retreatMoveCheckAt = -100.0
    wto_nav_stand(myPos, hullFwd, slot)
    return
  if slot.tactics.desiredSpeedMps <= 0.05
    slot.tactics.retreatMoveCheckAt = -100.0
    wto_nav_halt(myPos, hullFwd, slot)
    return
  if wto_nav_tactical_reverse(navState, now, myPos, hullFwd, slot) || wto_unstick_reversing(now, myPos, slot)
    return
  if wto_nav_abort_blocked_retreat(now, myPos, hullFwd, slot)
    return
  if navState == WTO_NAVMESH_UNDECIDED
    wto_nav_halt(myPos, hullFwd, slot)
    return
  let moveGoal = slot.tactics.moveGoal
  let goal = wto_route_active_goal(myPos, moveGoal, slot)
  wto_route_update(navState, slotIdx, now, myPos, goal, slot)
  wto_nav_probe_mesh(navState, myPos, slot)
  wto_nav_follow(world, navState, now, myPos, hullFwd, slot)

[never_inline]
def public wto_nav_update(var world : WtoWorldSnap&; navState, slotIdx : int; now : float;
                          myPos, rawHullFwd, velocity : float3; var slot : WtoBotSlot&)
  if !WTO_AI_LAYER_NAVIGATION
    slot.driveCmd.valid = false
    return
  let hullFwd = wto_xz_normalize(rawHullFwd, float3(1.0, 0.0, 0.0))
  wto_nav_clearance(world, myPos, rawHullFwd, hullFwd, slot)
  if wto_boundary_return_to_battle(navState, myPos, hullFwd, slot)
    return
  wto_nav_choose_drive(world, navState, slotIdx, now, myPos, hullFwd, slot)
  wto_boundary_limit_drive(myPos, hullFwd, velocity, slot)
