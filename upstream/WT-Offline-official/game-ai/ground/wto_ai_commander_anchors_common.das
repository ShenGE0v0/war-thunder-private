// Vehicle suitability matching, death-zone queries, SPAA rear placement, and commander telemetry (Q3).
options indenting = 2
options no_global_heap = true
module wto_ai_commander_anchors_common shared

require ecs
require math
require DagorMath
require Dacoll
require PhysMat
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_terrain_common
require %appGame.wtoai.wto_ai_boundary_common
require %appGame.wtoai.wto_ai_navquery_common

// Friendly SPAA posts keep at least this spacing so two vehicles are never sent to one spot.
let public WTO_AI_CMD_SPAA_POST_SPACING_M : float = 40.0
// En-route watchdog of a SPAA driving to its post: closing in by less than this is no progress.
// Without progress for this long, while having barely moved and not sitting in a traffic jam,
// the SPAA switches to another post once and then takes root where it stands.
let public WTO_AI_CMD_SPAA_PROGRESS_M : float = 5.0
let public WTO_AI_CMD_SPAA_SETTLE_AFTER_SEC : float = 20.0
let public WTO_AI_CMD_SPAA_SETTLE_MOVE_M : float = 15.0
let public WTO_AI_CMD_SPAA_SETTLE_RING_M : float = 12.0

[never_inline]
def public wto_cmd_is_sniper_candidate(spec : WtoVehicleSpec const&) : bool
  if spec.hasAtgm || spec.role == WTO_ROLE_TD || !spec.hasTurret
    return true
  if spec.isAutocannon
    return false
  return spec.effectiveRangeM >= 780.0 || spec.hasApfsds || spec.hasLaserRf || spec.hasOpticalRf || spec.muzzleSpeedMps >= WTO_AI_CMD_SNIPER_MUZZLE_MIN_MPS

// Cost adjustment (in equivalent metres) matching vehicle traits from game files to Q3 tasks:
//   ASSAULT (0)   = enter circle to cap (fast lights/mediums; never casemate TDs or ATGMs)
//   FLANK (1)     = wide flank (lights & fast vehicles)
//   OVERWATCH (2) = cut enemy approach routes (MBTs, heavies, TDs)
//   DEFEND (3)    = watch capture circle from outside
//   RESERVE (4)   = long-range support / snipe (ATGMs, casemate, TDs & high-velocity MBTs)
[never_inline]
def public wto_cmd_vehicle_penalty(spec : WtoVehicleSpec const&; cmdRole : int) : float
  if cmdRole == WTO_CMD_ASSAULT
    if spec.hasAtgm || !spec.hasTurret
      return 520.0
    if spec.role == WTO_ROLE_HEAVY
      return 180.0
    let speedBonus = clamp((spec.vMaxFwd - 11.0) * 32.0, -60.0, 220.0)
    return (spec.role == WTO_ROLE_LIGHT ? -140.0 : -30.0) - speedBonus
  if cmdRole == WTO_CMD_FLANK
    if !spec.hasTurret || spec.role == WTO_ROLE_HEAVY
      return 340.0
    let speedBonus = clamp((spec.vMaxFwd - 11.5) * 28.0, -40.0, 180.0)
    return (spec.role == WTO_ROLE_LIGHT ? -160.0 : 0.0) - speedBonus
  if cmdRole == WTO_CMD_RESERVE
    if spec.hasAtgm
      return -380.0
    if spec.role == WTO_ROLE_TD || !spec.hasTurret
      return -220.0
    if !spec.isAutocannon && (spec.effectiveRangeM >= 780.0 || spec.hasApfsds || spec.hasLaserRf || spec.hasOpticalRf || spec.muzzleSpeedMps >= WTO_AI_CMD_SNIPER_MUZZLE_MIN_MPS)
      var bonus = -90.0
      if spec.hasLaserRf
        bonus -= 65.0
      elif spec.hasOpticalRf
        bonus -= 30.0
      if spec.hasApfsds
        bonus -= 45.0
      return bonus
    return spec.role == WTO_ROLE_LIGHT ? 160.0 : 40.0
  if cmdRole == WTO_CMD_OVERWATCH || cmdRole == WTO_CMD_DEFEND
    if spec.hasAtgm
      return cmdRole == WTO_CMD_OVERWATCH ? -60.0 : 90.0
    let rangeBonus = (cmdRole == WTO_CMD_OVERWATCH && spec.effectiveRangeM >= 780.0 && (spec.hasLaserRf || spec.hasApfsds)) ? -35.0 : 0.0
    if spec.role == WTO_ROLE_TD || spec.role == WTO_ROLE_HEAVY
      return -110.0 + rangeBonus
    if spec.role == WTO_ROLE_MEDIUM
      return -70.0 + rangeBonus
    return 90.0
  return 0.0

[never_inline]
def public wto_cmd_log_summary(world : WtoWorldSnap const&; army : int; now : float;
                               candCount : int; cands : int[64]; candPos : float3[64];
                               capAssigned, capInsiders : int[8]; spaaCount : int;
                               bots : WtoBotSlot[64])
  if !WTO_AI_DIAG_TELEMETRY
    return
  var rCnt : int[6]
  for r in range(6)
    rCnt[r] = 0
  rCnt[WTO_CMD_SPAA] = spaaCount
  var atFront = 0
  for ci in range(candCount)
    assume b = bots[cands[ci]]
    rCnt[clamp(b.order.role, 0, 5)]++
    if b.order.capIndex >= 0 && wto_xz_dist_sq(candPos[ci], world.caps[b.order.capIndex].center) <= 90000.0
      atFront++
  print("WTO_AI|CMD|t={now}|army={army}|mode={world.battleMode}|n={candCount}|roles={rCnt[0]}/{rCnt[1]}/{rCnt[2]}/{rCnt[3]}/{rCnt[4]}/{rCnt[5]}|caps={capAssigned[0]}/{capAssigned[1]}/{capAssigned[2]}|in={capInsiders[0]}/{capInsiders[1]}/{capInsiders[2]}|front={atFront}\n")

[never_inline]
def public wto_cmd_death_zone_kills(world : WtoWorldSnap const&; army : int; pos : float3; now : float) : int
  let radSq = wto_sq(WTO_AI_MACRO_DEATH_ZONE_RAD_M)
  var kills = 0
  for i in range(WTO_MAX_DEATHS)
    assume d = world.deaths[i]
    if d.army == army && (now - d.at) <= WTO_AI_MACRO_DEATH_ZONE_TTL_SEC && wto_xz_dist_sq(pos, d.pos) <= radSq
      kills++
  return kills

[never_inline]
def public wto_cmd_clamp_away_enemy_spawn(world : WtoWorldSnap const&; army : int; pos : float3) : float3
  let enemyArmy = army == 1 ? 2 : 1
  if enemyArmy < 1 || enemyArmy > 2 || !world.teamSpawnValid[enemyArmy]
    return pos
  let eSpawn = world.teamSpawnCenter[enemyArmy]
  let minDist = WTO_AI_MACRO_ENEMY_SPAWN_AVOID_M
  let dSq = wto_xz_dist_sq(pos, eSpawn)
  if dSq >= minDist * minDist
    return pos
  let away = wto_xz_normalize(pos - eSpawn, float3(1.0, 0.0, 0.0))
  return float3(eSpawn.x + away.x * minDist, pos.y, eSpawn.z + away.z * minDist)

[never_inline]
def private wto_cmd_has_open_sky(pos : float3) : bool
  var p0 = pos + float3(0.0, 2.5, 0.0)
  let up = float3(0.0, 1.0, 0.0)
  return !rayhit_normalized(p0, up, 45.0, ETF_ALL, PHYSMAT_INVALID)

// How well the vehicle can be expected to reach a post: 2 = straight drivable line on the
// navigation mesh, 1 = on the mesh (the path may bend), 0 = off the mesh or no mesh to tell.
[never_inline]
def private wto_cmd_spaa_post_reach(start, cand : float3; filter : int) : int
  var frac = 0.0
  if wto_navq_raycast(1, filter, start, cand, frac) > 0
    return 2
  var snapped = cand
  return wto_navq_nearest(1, filter, cand, 12.0, snapped) ? 1 : 0

// Squared distance from `cand` to the closest post already held by another friendly SPAA.
[never_inline]
def private wto_cmd_spaa_post_gap_sq(army : int; cand : float3; selfIdx : int; bots : WtoBotSlot[64] const&) : float
  var gapSq = 1.0e12
  for i in range(WTO_MAX_BOTS)
    if i == selfIdx || !bots[i].used || bots[i].army != army
      continue
    assume other = bots[i].order
    if other.spaaAnchorValid && other.role == WTO_CMD_SPAA
      gapSq = min(gapSq, wto_xz_dist_sq(cand, other.spaaAnchorPos))
  return gapSq

// One sky-clear air-defense post for a single SPAA: five lateral slots on the rear line, ranked by
// how well this vehicle can reach it, then open sky, then spacing from the posts other friendly
// SPAAs hold. Candidates inside `avoid` (a post that just failed or drew fire) rank below the rest.
[never_inline]
def private wto_cmd_pick_spaa_anchor(world : WtoWorldSnap const&; army : int; eid : EntityId;
                                     offsetStep : int; myPos, frontPt : float3; airActive : bool;
                                     filter, selfIdx : int; bots : WtoBotSlot[64] const&;
                                     avoidSq : float; avoid : float3) : float3
  let spawnPt = world.teamSpawnValid[army] ? world.teamSpawnCenter[army] : myPos
  let toFront = wto_xz_normalize(frontPt - spawnPt, float3(1.0, 0.0, 0.0))
  let lat = float3(-toFront.z, 0.0, toFront.x)
  let followOff = airActive ? (WTO_AI_CMD_SPAA_FOLLOW_OFFSET_M * 1.15) : WTO_AI_CMD_SPAA_FOLLOW_OFFSET_M
  let base = lerp(spawnPt, frontPt, 0.32) - toFront * (followOff * 0.25)
  let spacingSq = wto_sq(WTO_AI_CMD_SPAA_POST_SPACING_M)
  var picked = myPos
  var pickedKey = -1000000
  for attempt in range(5)
    let phase = int((uint(eid) + uint(offsetStep) + uint(attempt)) % 5u)
    var cand = wto_clamp_battle_xz(base + lat * (float(phase - 2) * 44.0), world.battleCenter, world.battleRadius, 45.0)
    cand = wto_cmd_clamp_away_enemy_spawn(world, army, cand)
    if !wto_terrain_point_valid(army, cand)
      continue
    var key = wto_cmd_spaa_post_reach(myPos, cand, filter) * 100
    if wto_cmd_has_open_sky(cand)
      key += 10
    if wto_cmd_spaa_post_gap_sq(army, cand, selfIdx, bots) >= spacingSq
      key += 1
    if avoidSq > 0.0 && wto_xz_dist_sq(cand, avoid) <= avoidSq
      key -= 100000
    if key > pickedKey
      picked = cand
      pickedKey = key
  return picked

// Where a SPAA takes root after failing to reach its post: its own spot, or the closest point of
// a short ring drivable from where it stands, preferring open sky over navigation-mesh standing.
[never_inline]
def private wto_cmd_pick_spaa_settle(army : int; filter : int; myPos : float3) : float3
  var best = myPos
  var bestKey = -1000000
  for k in range(9)
    var cand = myPos
    if k > 0
      let dir = float3(cos(float(k - 1) * 0.7853982), 0.0, sin(float(k - 1) * 0.7853982))
      cand = float3(myPos.x + dir.x * WTO_AI_CMD_SPAA_SETTLE_RING_M, myPos.y, myPos.z + dir.z * WTO_AI_CMD_SPAA_SETTLE_RING_M)
      if !wto_boundary_segment_allowed(army, myPos, cand) || wto_terrain_has_cliff_ahead(myPos, dir, WTO_AI_CMD_SPAA_SETTLE_RING_M)
        continue
      if wto_terrain_hard_ray(myPos + float3(0.0, 1.15, 0.0), dir, WTO_AI_CMD_SPAA_SETTLE_RING_M) < WTO_AI_CMD_SPAA_SETTLE_RING_M - 0.5
        continue
    if !wto_terrain_point_valid(army, cand)
      continue
    var groundY = 0.0
    if !wto_terrain_drivable_y(myPos, cand.x, cand.z, groundY)
      continue
    var key = wto_cmd_spaa_post_reach(myPos, cand, filter)
    if wto_cmd_has_open_sky(cand)
      key += 10
    if key > bestKey
      best = cand
      bestKey = key
  return best

[never_inline]
def private wto_cmd_spaa_watch_reset(now : float; myPos : float3; var ord : WtoTaskOrder&)
  ord.spaaWatchBestM = sqrt(wto_xz_dist_sq(myPos, ord.spaaAnchorPos))
  ord.spaaWatchAt = now
  ord.spaaWatchPos = myPos

// En-route watchdog of a SPAA driving to its post, sampled on every commander pass. Reaching the
// post zeroes it and re-arms the switch; so does anything but a stalled march (evading, repairing,
// engaging aircraft, or still closing in).
[never_inline]
def private wto_cmd_spaa_watch(world : WtoWorldSnap const&; now : float; myPos, frontPt : float3;
                               airActive : bool; filter, selfIdx : int; var bots : WtoBotSlot[64]&)
  assume slot = bots[selfIdx]
  assume ord = slot.order
  let distSq = wto_xz_dist_sq(myPos, ord.spaaAnchorPos)
  let arriveSq = wto_sq(ord.spaaSettleArrive ? WTO_ORDER_SPAA_ARRIVE_M : WTO_ORDER_SPAA_HOLD_RADIUS_M)
  let marching = (slot.tactics.state == WTO_STATE_MARCH || slot.tactics.state == WTO_STATE_DISPERSE) && !slot.tactics.spaaYieldAir
  if distSq <= arriveSq
    ord.spaaSettleArrive = false
    ord.spaaPostSwitched = false
    wto_cmd_spaa_watch_reset(now, myPos, ord)
    return
  if !marching || sqrt(distSq) < ord.spaaWatchBestM - WTO_AI_CMD_SPAA_PROGRESS_M
    wto_cmd_spaa_watch_reset(now, myPos, ord)
    return
  if (now - ord.spaaWatchAt) < WTO_AI_CMD_SPAA_SETTLE_AFTER_SEC || wto_xz_dist_sq(myPos, ord.spaaWatchPos) >= wto_sq(WTO_AI_CMD_SPAA_SETTLE_MOVE_M) || slot.crowd.clusterAllyCount >= 3
    return
  // No way forward. Switch once to another post ranked from where the vehicle stands; if that
  // was already tried, take root right here instead of pressing the obstacle forever.
  let failed = ord.spaaAnchorPos
  var settled = true
  if !ord.spaaPostSwitched
    ord.spaaPostSwitched = true
    let post = wto_cmd_pick_spaa_anchor(world, slot.army, slot.eid, 3, myPos, frontPt, airActive, filter, selfIdx, bots, wto_sq(WTO_AI_CMD_SPAA_POST_SPACING_M), failed)
    if wto_xz_dist_sq(post, failed) > wto_sq(WTO_AI_CMD_SPAA_POST_SPACING_M)
      ord.spaaAnchorPos = post
      settled = false
      if WTO_AI_DIAG_TELEMETRY
        print("WTO_AI|SPAA_POST|t={now}|eid={uint(slot.eid)}|army={slot.army}|post={post}|why=switch\n")
  if settled
    ord.spaaAnchorPos = ord.spaaSettleArrive ? myPos : wto_cmd_pick_spaa_settle(slot.army, filter, myPos)
    ord.spaaSettleArrive = true
    if WTO_AI_DIAG_TELEMETRY
      print("WTO_AI|SPAA_POST|t={now}|eid={uint(slot.eid)}|army={slot.army}|post={ord.spaaAnchorPos}|why=settle\n")
  ord.spaaRelocateAt = now + max(15.0, WTO_AI_MACRO_SPAA_RELOCATE_SEC)
  wto_cmd_spaa_watch_reset(now, myPos, ord)

[never_inline]
def public wto_cmd_assign_spaa(world : WtoWorldSnap const&; now : float; myPos, frontPt : float3;
                               airActive : bool; selfIdx : int; var bots : WtoBotSlot[64]&)
  assume slot = bots[selfIdx]
  let army = slot.army
  assume ord = slot.order
  let filter = slot.spec.isTracked ? 0 : 1
  // Pick one sky-clear air-defense post per SPAA and hold it steadily; only shift posts if the
  // unit takes damage at its current anchor while not actively engaging aircraft.
  let hitAtPost = ord.spaaAnchorValid && !slot.tactics.spaaYieldAir && slot.perceive.lastDamagedAt > 0.0 && (now - slot.perceive.lastDamagedAt) <= 4.0 && now >= ord.spaaRelocateAt && wto_xz_dist_sq(myPos, ord.spaaAnchorPos) <= 900.0
  if !ord.spaaAnchorValid || hitAtPost
    ord.spaaAnchorPos = wto_cmd_pick_spaa_anchor(world, army, slot.eid, hitAtPost ? 2 : 0, myPos, frontPt, airActive, filter, selfIdx, bots, hitAtPost ? wto_sq(WTO_AI_CMD_SPAA_POST_SPACING_M) : 0.0, ord.spaaAnchorPos)
    ord.spaaAnchorValid = true
    ord.spaaPostSwitched = false
    ord.spaaSettleArrive = false
    ord.spaaRelocateAt = now + max(15.0, WTO_AI_MACRO_SPAA_RELOCATE_SEC)
    wto_cmd_spaa_watch_reset(now, myPos, ord)
    if WTO_AI_DIAG_TELEMETRY
      if hitAtPost
        print("WTO_AI|SPAA_POST|t={now}|eid={uint(slot.eid)}|army={army}|post={ord.spaaAnchorPos}|why=hit\n")
      else
        print("WTO_AI|SPAA_POST|t={now}|eid={uint(slot.eid)}|army={army}|post={ord.spaaAnchorPos}|why=assign\n")
  else
    wto_cmd_spaa_watch(world, now, myPos, frontPt, airActive, filter, selfIdx, bots)
  ord.role = WTO_CMD_SPAA
  ord.capIndex = -1
  ord.laneId = 0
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
  ord.hasWatchDir = true
  ord.watchDir = wto_xz_normalize(frontPt - ord.spaaAnchorPos, float3(1.0, 0.0, 0.0))
  ord.goalPos = ord.spaaAnchorPos
  ord.urgency = airActive ? WTO_URGENCY_MED : WTO_URGENCY_LOW
  ord.maxStopRangeM = wto_order_max_stop_range(WTO_CMD_SPAA, ord.urgency, WTO_AI_FC_MAX_RANGE_M)
  ord.overwatchOutside = true
  ord.cautious = false
  ord.assignedAt = now
  ord.expiresAt = now + WTO_AI_MACRO_SPAA_RELOCATE_SEC
  ord.valid = true
