// Deterministic three-level unstick. A bot that wants to move but makes no progress within
// stuckWindowSec backs up along the corridor it came by (level 1). Stuck again soon after, it also
// marks the spot ahead as a jam that path searches avoid and plans again (level 2). After
// unstickMaxAttempts without real progress it logs the place, marks it harder and gives its order
// back to the commander (level 3).
options indenting = 2
options no_global_heap = true
module wto_ai_unstick_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_nav_types_common
require %appGame.wtoai.wto_ai_world_common
require %appGame.wtoai.wto_ai_polyline_common
require %appGame.wtoai.wto_ai_navquery_common
require %appGame.wtoai.wto_ai_navmesh_common
require %appGame.wtoai.wto_ai_terrain_common
require %appGame.wtoai.wto_ai_boundary_common
require %appGame.wtoai.wto_ai_follow_common

// Probe an escape step along `dir`: rejects boundary violations, occupied spots, walls, and cliffs.
[never_inline]
def private wto_unstick_probe_escape(world : WtoWorldSnap const&; navState : int; myPos, dir : float3;
                                     stepM : float; slot : WtoBotSlot const&; var outTarget : float3&) : bool
  var cand = myPos + dir * stepM
  if !wto_boundary_segment_allowed(slot.army, myPos, cand)
    return false
  let mid = lerp(myPos, cand, 0.5)
  for i in range(world.unitCount)
    assume u = world.units[i]
    if !u.isAlive || !u.isGround || u.eid == slot.eid
      continue
    let minSepSq = wto_sq(slot.spec.halfWid + u.halfWid + 0.9)
    if wto_xz_dist_sq(cand, u.pos) < minSepSq || wto_xz_dist_sq(mid, u.pos) < minSepSq
      return false
  if navState == WTO_NAVMESH_LOADED && slot.route.tier >= 0
    var frac = 0.0
    if wto_navq_raycast(slot.route.tier, slot.route.filter, myPos, cand, frac) != 0
      outTarget = cand
      return true
    if frac * stepM >= 1.8
      outTarget = lerp(myPos, cand, frac * 0.9)
      return true
    return false
  var destY = myPos.y
  if !wto_terrain_drivable_y(myPos, cand.x, cand.z, destY)
    return false
  if wto_terrain_has_cliff_ahead(myPos, dir, min(stepM, 12.0))
    return false
  if wto_terrain_hard_ray(myPos + float3(0.0, 1.0, 0.0), dir, stepM) < max(2.2, stepM - 0.4)
    return false
  cand.y = destY
  outTarget = cand
  return true

// Move against the previous direction of travel along the corridor, cut short
// where the mesh ends; false when there is no room behind.
[never_inline]
def private wto_unstick_reverse_target(navState : int; myPos, hullFwd : float3; forward : bool;
                                       revLimitM : float; slot : WtoBotSlot const&;
                                       var target : float3&) : bool
  let clear = forward ? slot.nav.frontClearM : slot.nav.rearClearM
  let gap = clear - slot.spec.halfLen
  if gap < 1.1
    return false
  assume rt = slot.route
  let leaveDir = forward ? hullFwd : -hullFwd
  let stepM = min(revLimitM, max(1.5, gap - 0.35))
  let straightBack = myPos + leaveDir * stepM
  target = rt.corridorLen >= 2 ? wto_poly_walk_back(rt.corridor, rt.corridorLen, rt.segIdx, rt.segT, stepM) : straightBack
  if wto_xz_dist_sq(myPos, target) < 2.25 || dot(target - myPos, leaveDir) <= 0.0
    target = straightBack
  if navState != WTO_NAVMESH_LOADED || rt.tier < 0
    let dir = wto_xz_normalize(target - myPos, leaveDir)
    let dist = wto_xz_len(target - myPos)
    var destY = myPos.y
    if !wto_boundary_segment_allowed(slot.army, myPos, target) || !wto_terrain_drivable_y(myPos, target.x, target.z, destY)
      return false
    if wto_terrain_has_cliff_ahead(myPos, dir, min(dist, 12.0))
      return false
    if wto_terrain_hard_ray(myPos + float3(0.0, 1.0, 0.0), dir, dist) < max(1.5, dist - 0.4)
      return false
    target.y = destY
    return true
  var frac = 0.0
  if wto_navq_raycast(rt.tier, rt.filter, myPos, target, frac) != 0
    return true
  if frac * sqrt(wto_xz_dist_sq(myPos, target)) < 1.5
    return false
  target = lerp(myPos, target, frac * 0.9)
  return true

def private wto_unstick_rot_dir(baseDir : float3; angRad : float) : float3
  let c = cos(angRad)
  let s = sin(angRad)
  return float3(baseDir.x * c - baseDir.z * s, 0.0, baseDir.x * s + baseDir.z * c)

[never_inline]
def private wto_unstick_start_reverse(world : WtoWorldSnap const&; navState : int; now : float; myPos, hullFwd : float3; var slot : WtoBotSlot&)
  var target = myPos
  var forward = slot.tactics.reverseTravel
  let revLimitM = slot.crowd.nearPersonalCount > 0 ? max(WTO_AI_PF_UNSTICK_REV_M, 8.5) : WTO_AI_PF_UNSTICK_REV_M
  var found = wto_unstick_reverse_target(navState, myPos, hullFwd, forward, revLimitM, slot, target)
  let leaveDir = wto_xz_normalize(forward ? hullFwd : -hullFwd, float3(-1.0, 0.0, 0.0))
  let repLeft = float3(-leaveDir.z, 0.0, leaveDir.x)
  let sideBias = (slot.crowd.nearPersonalCount > 0 && dot(slot.crowd.repulseDirXZ, repLeft) < 0.0) ? -1.0 : 1.0
  // Try 2: oblique reverse fan (±35°, ±65° around -hullFwd)
  if !found
    let revAngles = fixed_array<float>(0.61, -0.61, 1.13, -1.13)
    for k in range(4)
      let d = wto_unstick_rot_dir(leaveDir, revAngles[k] * sideBias)
      if wto_unstick_probe_escape(world, navState, myPos, d, 5.5, slot, target) || wto_unstick_probe_escape(world, navState, myPos, d, 3.5, slot, target)
        found = true
        break
  // Try 3: oblique forward/lateral fan (±45°, ±75° around hullFwd) when rear is blocked
  if !found
    let fwdBase = wto_xz_normalize(-leaveDir, hullFwd)
    let fwdAngles = fixed_array<float>(0.78, -0.78, 1.31, -1.31)
    for k in range(4)
      let d = wto_unstick_rot_dir(fwdBase, fwdAngles[k] * sideBias)
      if wto_unstick_probe_escape(world, navState, myPos, d, 5.5, slot, target)
        forward = !forward
        found = true
        break
  // Try 4: completely boxed in — yield/brake briefly so outer tanks can clear room
  if !found
    slot.nav.yieldUntil = max(slot.nav.yieldUntil, now + 1.5)
    slot.nav.avoidSpeedCap = 0.0
    return
  slot.nav.passUntil = -100.0
  slot.nav.avoidActive = false
  slot.nav.orbitCheckAt = -100.0
  slot.nav.reverseTarget = target
  slot.nav.unstickForward = forward
  slot.nav.reverseUntil = now + WTO_AI_PF_UNSTICK_REV_SEC
  slot.nav.reverseCount++

[never_inline]
def private wto_unstick_mark(var world : WtoWorldSnap&; navState : int; now : float; pos : float3; radiusM, costMul : float)
  wto_world_record_jam(world, pos, now)
  if navState == WTO_NAVMESH_LOADED
    wto_navq_add_dynamic(pos, radiusM, costMul, now + WTO_AI_PF_JAM_TTL_SEC)

[never_inline]
def private wto_unstick_give_up(var world : WtoWorldSnap&; navState : int; now : float; myPos, ahead : float3;
                                var slot : WtoBotSlot&)
  print("WTO_AI|NAV_UNREACHABLE|eid={uint(slot.eid)}|tier={slot.route.tier}|pos={myPos}|goal={slot.route.goal}|attempts={slot.nav.unstickAttempts}\n")
  wto_unstick_mark(world, navState, now, ahead, WTO_AI_PF_GIVE_UP_RADIUS_M, WTO_AI_PF_GIVE_UP_COST_MUL)
  slot.order.expiresAt = now
  slot.nav.unreachableEvents++
  slot.nav.unstickAttempts = 0
  slot.nav.unstickLevel = 0

// Pressed against the same body again: mark it for path searches and try its other side; after
// unstickMaxAttempts repeats give the order up like a bot stuck for good.
[never_inline]
def private wto_unstick_contact_repeat(var world : WtoWorldSnap&; navState : int; now : float; myPos : float3;
                                       var slot : WtoBotSlot&)
  assume nav = slot.nav
  nav.contactRepeats++
  if nav.contactRepeats >= WTO_AI_PF_UNSTICK_MAX_ATTEMPTS
    nav.unstickAttempts = nav.contactRepeats
    nav.contactRepeats = 0
    wto_unstick_give_up(world, navState, now, myPos, nav.contactBodyPos, slot)
    return
  if navState == WTO_NAVMESH_LOADED
    wto_navq_add_dynamic(nav.contactBodyPos, nav.contactBodyRadiusM, WTO_AI_PF_RUBBLE_COST_MUL, now + WTO_AI_PF_BLOCK_TTL_SEC)
  if nav.avoidSide != 0.0
    nav.avoidSide = -nav.avoidSide
  nav.avoidSideUntil = now + WTO_AI_PF_UNSTICK_REV_SEC + WTO_AI_PF_BLOCK_WAIT_SEC

// Pressed against a vehicle or wreck: back up at once instead of waiting for the stuck window,
// and plan again. Pressed again near the same place within contactRepeatSec escalates.
[never_inline]
def public wto_unstick_contact(var world : WtoWorldSnap&; navState : int; now : float; myPos, hullFwd : float3;
                               var slot : WtoBotSlot&)
  assume nav = slot.nav
  let again = (now - nav.lastContactAt <= WTO_AI_PF_CONTACT_REPEAT_SEC &&
    wto_xz_dist_sq(myPos, nav.lastContactPos) <= WTO_AI_PF_JAM_RADIUS_M * WTO_AI_PF_JAM_RADIUS_M)
  nav.lastContactAt = now
  nav.lastContactPos = myPos
  nav.contactSince = -100.0
  nav.contactEvents++
  nav.stuckCheckAt = -100.0
  slot.route.replanRequested = true
  if again
    wto_unstick_contact_repeat(world, navState, now, myPos, slot)
  else
    nav.contactRepeats = 0
  print("WTO_AI|NAV_CONTACT|eid={uint(slot.eid)}|repeat={nav.contactRepeats}|pos={myPos}|body={nav.contactBodyPos}\n")
  wto_unstick_start_reverse(world, navState, now, myPos, hullFwd, slot)

// True while moving away from a blockage, with the drive command set.
[never_inline]
def public wto_unstick_reversing(now : float; myPos : float3; var slot : WtoBotSlot&) : bool
  assume nav = slot.nav
  if now >= nav.reverseUntil
    return false
  let clear = nav.unstickForward ? nav.frontClearM : nav.rearClearM
  if wto_xz_dist_sq(myPos, nav.reverseTarget) < 1.0 || (clear - slot.spec.halfLen) < 0.6
    nav.reverseUntil = -100.0
    nav.stuckCheckAt = -100.0
    nav.orbitCheckAt = -100.0
    return false
  let dir = wto_xz_normalize(nav.reverseTarget - myPos, -nav.steerDir)
  nav.steerDir = dir
  let mode = nav.unstickForward ? WTO_DRIVE_CRUISE : WTO_DRIVE_REVERSE
  let axisCap = nav.unstickForward ? nav.frontTrafficSpeedCap : nav.rearTrafficSpeedCap
  let speed = min(slot.spec.vMaxRev, axisCap)
  wto_drive_cmd_set(slot.driveCmd, mode, nav.reverseTarget, dir, speed, nav.frontClearM, nav.rearClearM)
  return true

// Anti-orbit watchdog: breaks small-circle or yaw-thrash loops within orbitWindowSec.
[never_inline]
def public wto_unstick_orbit_watch(var world : WtoWorldSnap&; navState : int; now : float;
                                   myPos, hullFwd, ahead : float3; movingIntent : bool; var slot : WtoBotSlot&)
  assume nav = slot.nav
  let curYaw = atan2(hullFwd.z, hullFwd.x)
  let netMaxSq = wto_sq(WTO_AI_PF_ORBIT_MAX_NET_M)
  if !movingIntent || nav.orbitCheckAt < -50.0
    nav.orbitOrigin = myPos
    nav.orbitCheckAt = now + WTO_AI_PF_ORBIT_WINDOW_SEC
    nav.orbitAccumYaw = 0.0
    nav.orbitPrevYaw = curYaw
    return
  nav.orbitAccumYaw += abs(wto_wrap_rad(curYaw - nav.orbitPrevYaw))
  nav.orbitPrevYaw = curYaw
  let netSq = wto_xz_dist_sq(myPos, nav.orbitOrigin)
  if netSq >= netMaxSq
    nav.orbitOrigin = myPos
    nav.orbitCheckAt = now + WTO_AI_PF_ORBIT_WINDOW_SEC
    nav.orbitAccumYaw = 0.0
    return
  if nav.orbitAccumYaw < 4.18
    if now >= nav.orbitCheckAt
      nav.orbitOrigin = myPos
      nav.orbitCheckAt = now + WTO_AI_PF_ORBIT_WINDOW_SEC
      nav.orbitAccumYaw = 0.0
    return
  nav.orbitCheckAt = -100.0
  nav.orbitAccumYaw = 0.0
  nav.passUntil = -100.0
  nav.passAtSide = false
  nav.avoidActive = false
  nav.unstickAttempts++
  nav.unstickEvents++
  nav.lastUnstickAt = now
  nav.unstickAnchor = myPos
  print("WTO_AI|NAV_ORBIT|eid={uint(slot.eid)}|attempt={nav.unstickAttempts}|pos={myPos}\n")
  if nav.unstickAttempts >= WTO_AI_PF_UNSTICK_MAX_ATTEMPTS
    wto_unstick_give_up(world, navState, now, myPos, ahead, slot)
  else
    wto_unstick_mark(world, navState, now, ahead, WTO_AI_PF_JAM_RADIUS_M, WTO_AI_PF_JAM_COST_MUL)
  slot.route.replanRequested = true
  wto_unstick_start_reverse(world, navState, now, myPos, hullFwd, slot)
  wto_unstick_reversing(now, myPos, slot)

// Per nav tick while following: detects no progress and escalates through the three levels.
[never_inline]
def public wto_unstick_watch(var world : WtoWorldSnap&; navState : int; now : float; myPos, hullFwd, ahead : float3;
                             movingIntent : bool; var slot : WtoBotSlot&)
  assume nav = slot.nav
  if !movingIntent || nav.stuckCheckAt < -50.0
    nav.stuckOrigin = myPos
    nav.stuckCheckAt = now + WTO_AI_PF_STUCK_WINDOW_SEC
    return
  if now < nav.stuckCheckAt
    return
  let moved = sqrt(wto_xz_dist_sq(myPos, nav.stuckOrigin))
  nav.stuckOrigin = myPos
  nav.stuckCheckAt = now + WTO_AI_PF_STUCK_WINDOW_SEC
  if moved >= WTO_AI_PF_STUCK_MIN_PROGRESS_M
    if wto_xz_dist_sq(myPos, nav.unstickAnchor) > 144.0
      nav.unstickAttempts = 0
      nav.unstickLevel = 0
    return
  nav.unstickAttempts++
  nav.unstickEvents++
  nav.unstickLevel = (now - nav.lastUnstickAt) <= WTO_AI_PF_UNSTICK_REPEAT_SEC ? min(nav.unstickLevel + 1, 2) : 1
  nav.lastUnstickAt = now
  nav.unstickAnchor = myPos
  print("WTO_AI|NAV_STUCK|eid={uint(slot.eid)}|level={nav.unstickLevel}|attempt={nav.unstickAttempts}|pos={myPos}\n")
  if nav.unstickAttempts >= WTO_AI_PF_UNSTICK_MAX_ATTEMPTS
    wto_unstick_give_up(world, navState, now, myPos, ahead, slot)
    slot.route.replanRequested = true
  elif nav.unstickLevel >= 2
    wto_unstick_mark(world, navState, now, ahead, WTO_AI_PF_JAM_RADIUS_M, WTO_AI_PF_JAM_COST_MUL)
    slot.route.replanRequested = true
  wto_unstick_start_reverse(world, navState, now, myPos, hullFwd, slot)
  wto_unstick_reversing(now, myPos, slot)
