// Vehicles and wrecks on the path: what the baked mesh cannot know. Distances use each hull's
// length and width along the bot's heading, not a circle. A vehicle slower than stationarySpeedMps,
// a wreck or a parked player is an obstacle whatever its size: the bot passes it on the side where
// the mesh leaves room for its hull, or stops short and, after blockWaitSec, marks it for path
// searches and plans again. Moving traffic ahead is followed at its speed; oncoming traffic is
// passed in the open, and in narrow passages the bigger vehicle goes first.
options indenting = 2
options no_global_heap = true
module wto_ai_traffic_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_nav_types_common
require %appGame.wtoai.wto_ai_navquery_common
require %appGame.wtoai.wto_ai_navmesh_common
require %appGame.wtoai.wto_ai_terrain_common
require %appGame.wtoai.wto_ai_boundary_common
require %appGame.wtoai.wto_ai_world_common

require %appGame.wtoai.wto_ai_traffic_geometry_common
require %appGame.wtoai.wto_ai_math_common

// The nearest standing body (stopped vehicle or wreck) in the bot's lane within `lookM`.
[never_inline]
def private wto_traffic_find_standing(world : WtoWorldSnap const&; myPos, dir : float3; lookM : float;
                                      slot : WtoBotSlot const&; var best : WtoTrafficBody&) : bool
  var maxGap = lookM
  var found = false
  var body = WtoTrafficBody()
  for i in range(world.unitCount)
    assume u = world.units[i]
    let flatVel = float3(u.vel.x, 0.0, u.vel.z)
    if !u.isAlive || !u.isGround || u.eid == slot.eid || length(flatVel) >= WTO_AI_PF_STATIONARY_MPS
      continue
    wto_traffic_frame(myPos, dir, u.pos, flatVel, u.hullFwd, u.halfLen, u.halfWid, body)
    if wto_traffic_in_lane(body, slot.spec, maxGap)
      maxGap = wto_traffic_gap(body, slot.spec)
      body.idx = i
      body.isWreck = false
      best = body
      found = true
  let still = float3(0.0, 0.0, 0.0)
  for w in range(world.wreckCount)
    assume wr = world.wrecks[w]
    wto_traffic_frame(myPos, dir, wr.pos, still, wr.hullFwd, wr.halfLen, wr.halfWid, body)
    if wto_traffic_in_lane(body, slot.spec, maxGap)
      maxGap = wto_traffic_gap(body, slot.spec)
      body.idx = w
      body.isWreck = true
      best = body
      found = true
  return found

// Whether a moving body and the bot come within passing distance in the next trafficTtcSec.
[never_inline]
def private wto_traffic_meets(dir : float3; speedMps : float; body : WtoTrafficBody const&; spec : WtoVehicleSpec const&) : bool
  let left = float3(-dir.z, 0.0, dir.x)
  let closeAlong = dot(body.vel, dir) - speedMps
  let closeLat = dot(body.vel, left)
  let need = wto_traffic_need(body, spec)
  let reach = spec.halfLen + body.extAlong + WTO_AI_PF_PASS_MARGIN_M
  for k in range(5)
    let t = WTO_AI_PF_TRAFFIC_TTC_SEC * float(k) * 0.25
    if abs(body.lat + closeLat * t) < need && abs(body.along + closeAlong * t) < reach
      return true
  return false

// Moving vehicles: one ahead in the lane going the same way caps the speed so the bot can still
// stop behind it; the nearest one the bot would meet is returned in `oncoming`.
[never_inline]
def private wto_traffic_moving(world : WtoWorldSnap const&; myPos, dir : float3; speedMps : float;
                               var slot : WtoBotSlot&; var oncoming : WtoTrafficBody&) : bool
  let lookM = max(WTO_AI_PF_BUMPER_RAY_M, speedMps * WTO_AI_PF_TRAFFIC_TTC_SEC)
  var nearest = 99999.0
  var body = WtoTrafficBody()
  for i in range(world.unitCount)
    assume u = world.units[i]
    let flatVel = float3(u.vel.x, 0.0, u.vel.z)
    let speed = length(flatVel)
    if !u.isAlive || !u.isGround || u.eid == slot.eid || speed < WTO_AI_PF_STATIONARY_MPS
      continue
    wto_traffic_frame(myPos, dir, u.pos, flatVel, u.hullFwd, u.halfLen, u.halfWid, body)
    let ahead = dot(flatVel, dir)
    if ahead > 0.7 * speed
      if wto_traffic_in_lane(body, slot.spec, lookM)
        let followStop = ahead < 4.5 ? max(WTO_AI_PF_BUMPER_STOP_M + 2.5, 4.0) : WTO_AI_PF_BUMPER_STOP_M
        let room = max(0.0, wto_traffic_gap(body, slot.spec) - followStop)
        slot.nav.avoidSpeedCap = min(slot.nav.avoidSpeedCap, ahead + sqrt(2.0 * WTO_AI_PF_BRAKE_DECEL * room))
      continue
    if body.along > 0.0 && body.along < nearest && wto_traffic_meets(dir, speedMps, body, slot.spec)
      nearest = body.along
      body.idx = i
      oncoming = body
  return nearest < 99990.0

// Side room for the hull: boundary, occupied destination check, mesh raycast or fallback terrain/wall rays.
[never_inline]
def private wto_traffic_room(world : WtoWorldSnap const&; navState : int; fromPos, toPos : float3; slot : WtoBotSlot const&) : bool
  if !wto_boundary_segment_allowed(slot.army, fromPos, toPos)
    return false
  let delta = toPos - fromPos
  let dist = wto_xz_len(delta)
  if dist <= 0.1
    return true
  for i in range(world.unitCount)
    assume u = world.units[i]
    if !u.isAlive || !u.isGround || u.eid == slot.eid
      continue
    let minSep = slot.spec.halfWid + u.halfWid + WTO_AI_PF_PASS_MARGIN_M
    if wto_xz_dist_sq(toPos, u.pos) < wto_sq(minSep)
      return false
  let dir = wto_xz_normalize(delta, float3(1.0, 0.0, 0.0))
  var body = WtoTrafficBody()
  if wto_traffic_find_standing(world, fromPos, dir, dist, slot, body)
    return false
  if navState == WTO_NAVMESH_LOADED && slot.route.tier >= 0
    var frac = 0.0
    return wto_navq_raycast(slot.route.tier, slot.route.filter, fromPos, toPos, frac) != 0
  var destY = fromPos.y
  if !wto_terrain_drivable_y(fromPos, toPos.x, toPos.z, destY)
    return false
  if wto_terrain_has_cliff_ahead(fromPos, dir, min(dist, 18.0))
    return false
  let left = float3(-dir.z, 0.0, dir.x)
  let side = max(0.4, slot.spec.halfWid - 0.15)
  let rayBase = fromPos + float3(0.0, 1.0, 0.0)
  let minClear = max(0.5, dist - 0.3)
  if wto_terrain_hard_ray(rayBase + left * side, dir, dist) < minClear
    return false
  if wto_terrain_hard_ray(rayBase - left * side, dir, dist) < minClear
    return false
  return true

// A stationary obstruction must be passed in two legs: get to its side before the near end,
// then drive past its far end. Keeping those points prevents a premature return to the path.
[never_inline]
def private wto_traffic_pass(world : WtoWorldSnap const&; navState : int; now : float; myPos, dir : float3; body : WtoTrafficBody const&;
                             persistent : bool; var slot : WtoBotSlot&) : bool
  assume nav = slot.nav
  let left = float3(-dir.z, 0.0, dir.x)
  let need = wto_traffic_need(body, slot.spec)
  var side = abs(body.lat + need) <= abs(body.lat - need) ? 1.0 : -1.0
  if now < nav.avoidSideUntil && nav.avoidSide != 0.0
    side = nav.avoidSide
  let front = max(0.0, wto_traffic_gap(body, slot.spec) - WTO_AI_PF_BUMPER_STOP_M)
  let back = body.along + body.extAlong + slot.spec.halfLen + WTO_AI_PF_BUMPER_STOP_M
  for _i in range(2)
    let lateral = left * (body.lat + side * (need + WTO_AI_PF_PASS_MARGIN_M))
    let entry = myPos + dir * front + lateral
    let exit = myPos + dir * back + lateral
    if wto_traffic_room(world, navState, myPos, entry, slot) && wto_traffic_room(world, navState, entry, exit, slot)
      nav.avoidActive = true
      nav.avoidTarget = entry
      nav.avoidSide = side
      nav.avoidSideUntil = now + WTO_AI_PF_BLOCK_WAIT_SEC
      nav.avoidSpeedCap = min(nav.avoidSpeedCap, WTO_AI_PF_PASS_SPEED_MPS)
      if persistent
        nav.passEntry = entry
        nav.passExit = exit
        nav.passAtSide = false
        nav.passUntil = now + WTO_AI_PF_BLOCK_TTL_SEC + max(0.0, back) / WTO_AI_PF_PASS_SPEED_MPS
      return true
    side = -side
  return false

[never_inline]
def private wto_traffic_follow_pass(now : float; myPos, routeDir : float3; var slot : WtoBotSlot&) : bool
  assume nav = slot.nav
  if now >= nav.passUntil
    return false
  let passDir = wto_xz_normalize(nav.passExit - nav.passEntry, routeDir)
  let passLeft = float3(-passDir.z, 0.0, passDir.x)
  let reachSq = wto_sq(max(3.6, slot.spec.halfLen))
  if dot(passDir, routeDir) < 0.0 || wto_xz_dist_sq(myPos, nav.passExit) <= reachSq || dot(myPos - nav.passExit, passDir) >= 0.0
    nav.passUntil = -100.0
    return false
  let relEntry = myPos - nav.passEntry
  let entryAlong = dot(relEntry, passDir)
  let crossedEntry = entryAlong >= 1.0 || (entryAlong >= -0.5 && abs(dot(relEntry, passLeft)) <= max(3.2, slot.spec.halfWid + 1.2))
  if !nav.passAtSide && (wto_xz_dist_sq(myPos, nav.passEntry) <= reachSq || crossedEntry)
    nav.passAtSide = true
  nav.avoidActive = true
  nav.avoidTarget = nav.passAtSide ? nav.passExit : nav.passEntry
  nav.avoidSpeedCap = min(nav.avoidSpeedCap, WTO_AI_PF_PASS_SPEED_MPS)
  return true

// No way past: stop short; after blockWaitSec block the body's place for path searches (they go
// around it, crossing only when there is no other way) and plan again.
[never_inline]
def private wto_traffic_blocked(var world : WtoWorldSnap&; navState : int; now : float; body : WtoTrafficBody const&; var slot : WtoBotSlot&)
  assume nav = slot.nav
  let standOff = max(WTO_AI_PF_BUMPER_STOP_M + 2.5, 4.0)
  nav.avoidSpeedCap = min(nav.avoidSpeedCap, max(0.0, wto_traffic_gap(body, slot.spec) - standOff))
  if nav.blockedSince < -50.0
    nav.blockedSince = now
    return
  if now - nav.blockedSince < WTO_AI_PF_BLOCK_WAIT_SEC
    return
  nav.blockedSince = -100.0
  nav.blockEvents++
  wto_world_record_jam(world, body.pos, now)
  if navState == WTO_NAVMESH_LOADED
    wto_navq_add_dynamic(body.pos, wto_traffic_need(body, slot.spec), WTO_AI_PF_BLOCK_COST_MUL, now + WTO_AI_PF_BLOCK_TTL_SEC)
  slot.route.replanRequested = true
  print("WTO_AI|NAV_BLOCKED_BY|eid={uint(slot.eid)}|wreck={body.isWreck}|pos={body.pos}\n")

// The bigger vehicle goes first; equal sizes by entity id. Players always keep their way.
[never_inline]
def private wto_traffic_has_priority(slot : WtoBotSlot const&; other : WtoUnitSnap const&) : bool
  if other.isHuman
    return false
  let mine = slot.spec.halfLen * slot.spec.halfWid
  let theirs = other.halfLen * other.halfWid
  if abs(mine - theirs) > 0.5
    return mine > theirs
  return uint(slot.eid) < uint(other.eid)

// Waits for the vehicle with priority, at most yieldWaitMaxSec, then not again for as long.
[never_inline]
def private wto_traffic_yield(now : float; var nav : WtoNavState&)
  if nav.yieldUntil < now && now >= nav.yieldCooldownUntil
    nav.yieldUntil = now + WTO_AI_PF_YIELD_WAIT_SEC
    nav.yieldCooldownUntil = nav.yieldUntil + WTO_AI_PF_YIELD_WAIT_SEC
  nav.avoidSpeedCap = min(nav.avoidSpeedCap, now < nav.yieldUntil ? 0.0 : WTO_AI_PF_PASS_SPEED_MPS)

// Hull pressed against a standing body: when that started (cleared once there is room again),
// and where the body is and how much room passing it takes, for marking it on repeats.
[never_inline]
def private wto_traffic_contact(now, speedMps : float; body : WtoTrafficBody const&; var slot : WtoBotSlot&)
  assume nav = slot.nav
  let contactGap = max(WTO_AI_PF_CONTACT_GAP_M, 1.35)
  if wto_traffic_gap(body, slot.spec) >= contactGap || speedMps >= WTO_AI_PF_STATIONARY_MPS
    nav.contactSince = -100.0
    return
  if nav.contactSince < -50.0
    nav.contactSince = now
  nav.contactBodyPos = body.pos
  nav.contactBodyRadiusM = wto_traffic_need(body, slot.spec)

// True after contactReverseSec pressed against a vehicle or wreck: the caller backs off at once.
[never_inline]
def public wto_traffic_in_contact(now : float; nav : WtoNavState const&) : bool
  return nav.contactSince > -50.0 && now - nav.contactSince >= WTO_AI_PF_CONTACT_REVERSE_SEC

// Per nav tick: sets slot.nav.avoidActive / avoidTarget (a point beside an obstacle to steer at)
// and avoidSpeedCap for the bot heading along `dir` on its path.
[never_inline]
def public wto_traffic_update(var world : WtoWorldSnap&; navState : int; now : float; myPos, dir : float3;
                              speedMps : float; narrow : bool; var slot : WtoBotSlot&)
  assume nav = slot.nav
  nav.avoidActive = false
  nav.avoidSpeedCap = 99.0
  var oncoming = WtoTrafficBody()
  let meets = wto_traffic_moving(world, myPos, dir, speedMps, slot, oncoming)
  var standing = WtoTrafficBody()
  let lookM = max(WTO_AI_PF_BUMPER_RAY_M, speedMps * WTO_AI_PF_TRAFFIC_TTC_SEC)
  let blockedAhead = wto_traffic_find_standing(world, myPos, dir, lookM, slot, standing)
  if blockedAhead
    wto_traffic_contact(now, speedMps, standing, slot)
  else
    nav.contactSince = -100.0
  if wto_traffic_follow_pass(now, myPos, dir, slot)
    return
  if blockedAhead
    if !wto_traffic_pass(world, navState, now, myPos, dir, standing, true, slot)
      wto_traffic_blocked(world, navState, now, standing, slot)
    return
  nav.blockedSince = -100.0
  if !meets
    nav.yieldUntil = -100.0
    return
  if !narrow
    if !wto_traffic_pass(world, navState, now, myPos, dir, oncoming, false, slot)
      wto_traffic_yield(now, nav)
    return
  if !wto_traffic_has_priority(slot, world.units[oncoming.idx])
    wto_traffic_yield(now, nav)
