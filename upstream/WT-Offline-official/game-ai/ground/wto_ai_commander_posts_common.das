// Vantage-driven station assignment (Q3 + D4 + WP5): picks unique non-overlapping stations from
// `.wtovant` (`wto_navq_vantage_post`) with live hard-occlusion verification, retreat polylines,
// alternate posts, exposed-station cooldowns, and forward enemy-half press; falls back to `posts`.
options indenting = 2
options no_global_heap = true
module wto_ai_commander_posts_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_nav_types_common
require %appGame.wtoai.wto_ai_terrain_common
require %appGame.wtoai.wto_ai_sight_common
require %appGame.wtoai.wto_ai_navquery_common
require %appGame.wtoai.wto_ai_lanes_common
require %appGame.wtoai.wto_ai_commander_anchors_common
require %appGame.wtoai.wto_ai_commander_corridors_common

[safe_when_uninitialized]
struct public WtoClaimedPosts
  count : int = 0
  pos : float3[64]

def public wto_posts_claim(pt : float3; var claimed : WtoClaimedPosts&)
  for i in range(claimed.count)
    if wto_xz_dist_sq(pt, claimed.pos[i]) < 16.0
      return
  if claimed.count < 64
    claimed.pos[claimed.count] = pt
    claimed.count++

[never_inline]
def public wto_posts_seed_hazards(world : WtoWorldSnap const&; army : int; now : float;
                                  bots : WtoBotSlot[64] const&; var claimed : WtoClaimedPosts&)
  for i in range(WTO_MAX_BOTS)
    if bots[i].used && bots[i].army == army && bots[i].tactics.stationExposedAt >= 0.0
      if (now - bots[i].tactics.stationExposedAt) < WTO_AI_MACRO_EXPOSE_COOLDOWN_SEC
        wto_posts_claim(bots[i].tactics.exposedStationPos, claimed)
  for i in range(WTO_MAX_DEATHS)
    assume d = world.deaths[i]
    if d.army == army && d.at >= 0.0 && (now - d.at) <= WTO_AI_MACRO_DEATH_ZONE_TTL_SEC
      if wto_cmd_death_zone_kills(world, army, d.pos, now) >= WTO_AI_MACRO_DEATH_ZONE_MIN_KILLS
        wto_posts_claim(d.pos, claimed)

def private wto_posts_free(world : WtoWorldSnap const&; army : int; now : float; pt : float3;
                           claimed : WtoClaimedPosts const&) : bool
  let spaceSq = wto_sq(WTO_AI_CMD_STATION_SPACING_M)
  for i in range(claimed.count)
    if wto_xz_dist_sq(pt, claimed.pos[i]) < spaceSq
      return false
  return wto_cmd_death_zone_kills(world, army, pt, now) < WTO_AI_MACRO_DEATH_ZONE_MIN_KILLS

def private wto_post_sees(world : WtoWorldSnap const&; fromPos, targetPos : float3) : bool
  return wto_sight_hard_segment_blocked(world, INVALID_ENTITY_ID, INVALID_ENTITY_ID, fromPos + float3(0.0, 1.85, 0.0), targetPos + float3(0.0, 1.5, 0.0), 0.0, 0.45, 0.65) == WTO_BLOCK_NONE

def private wto_post_hull_hidden(world : WtoWorldSnap const&; fromPos, targetPos : float3) : bool
  return wto_sight_hard_segment_blocked(world, INVALID_ENTITY_ID, INVALID_ENTITY_ID, fromPos + float3(0.0, 1.05, 0.0), targetPos + float3(0.0, 1.85, 0.0), 0.0, 0.45, 0.65) != WTO_BLOCK_NONE

def private wto_enemy_origin(world : WtoWorldSnap const&; army, capIdx : int) : float3
  let enemy = army == 1 ? 2 : 1
  return world.teamSpawnValid[enemy] ? world.teamSpawnCenter[enemy] : (world.caps[capIdx].center + wto_lanes_enemy_dir(world, army, capIdx) * 550.0)

[never_inline]
def private wto_pick_cap_inside(world : WtoWorldSnap const&; army : int; now : float; capIdx : int;
                                isTracked : bool; var claimed : WtoClaimedPosts&; var ord : WtoTaskOrder&)
  assume cap = world.caps[capIdx]
  let enemyPt = wto_enemy_origin(world, army, capIdx)
  let toEnemy = wto_lanes_enemy_dir(world, army, capIdx)
  let inRad = clamp(cap.radius * 0.62, 6.0, max(7.0, cap.radius - 4.5))
  var best = cap.center
  var bestScore = 1.0e9
  for k in range(6)
    let ang = atan2(-toEnemy.z, -toEnemy.x) + float(k - 2) * 0.62
    var cand = float3(cap.center.x + cos(ang) * inRad, cap.center.y, cap.center.z + sin(ang) * inRad)
    if !wto_navq_nearest(1, isTracked ? 0 : 1, cand, 8.0, cand) && !wto_terrain_point_valid(army, cand)
      continue
    if wto_xz_dist_sq(cand, cap.center) > wto_sq(max(8.0, cap.radius - 3.0)) || !wto_posts_free(world, army, now, cand, claimed)
      continue
    let sc = (wto_post_hull_hidden(world, cand, enemyPt) ? -80.0 : 0.0) + dot(wto_xz_normalize(cand - cap.center, -toEnemy), toEnemy) * 20.0
    if sc < bestScore
      bestScore = sc
      best = cand
  wto_posts_claim(best, claimed)
  ord.goalPos = best
  ord.hasCover = false
  ord.preciseStance = false
  ord.hasAltGoal = false
  ord.retreatPtCount = 0
  ord.hasWatchDir = true
  ord.watchDir = wto_xz_normalize(enemyPt - best, toEnemy)

[never_inline]
def private wto_role_ranges(world : WtoWorldSnap const&; capIdx, cmdRole, corridorId, slotRank : int;
                            spec : WtoVehicleSpec const&; var minR, maxR, fwdOff, fwdBias, flankSign : float&;
                            var preferHd : bool&; var routeFilter : int&)
  assume cap = world.caps[capIdx]
  let rad = world.battleRadius > 50.0 ? world.battleRadius : 800.0
  let mapScale = clamp(rad / 1000.0, 0.8, 1.85)
  flankSign = corridorId != 0 ? (corridorId > 0 ? 1.0 : -1.0) : ((slotRank & 1) == 0 ? 1.0 : -1.0)
  routeFilter = corridorId != 0 ? (corridorId > 0 ? 0 : 1) : (slotRank % 3)
  preferHd = cmdRole == WTO_CMD_RESERVE || cmdRole == WTO_CMD_DEFEND || !spec.hasTurret || spec.hasAtgm
  let isFlankSniper = cmdRole == WTO_CMD_RESERVE || (cmdRole != WTO_CMD_FLANK && abs(corridorId) == 2 && spec.effectiveRangeM >= 750.0)
  if isFlankSniper
    minR = WTO_AI_CMD_LONG_POST_MIN_M * mapScale
    maxR = min(spec.effectiveRangeM * 0.95, max(WTO_AI_CMD_LONG_POST_MAX_M * mapScale, 1450.0))
    fwdOff = -110.0
    fwdBias = -0.10
  elif cmdRole == WTO_CMD_FLANK
    minR = WTO_AI_CMD_FLANK_POST_MIN_M * mapScale
    maxR = min(max(spec.effectiveRangeM * 0.9, 650.0), WTO_AI_CMD_FLANK_POST_MAX_M * mapScale * 1.2)
    fwdOff = 85.0
    fwdBias = 0.35
  else
    minR = cmdRole == WTO_CMD_DEFEND ? max(cap.radius + 75.0, WTO_AI_CMD_OVERWATCH_POST_MIN_M * mapScale * 0.8) : (WTO_AI_CMD_OVERWATCH_POST_MIN_M * mapScale)
    maxR = min(max(spec.effectiveRangeM * 0.9, 450.0), WTO_AI_CMD_OVERWATCH_POST_MAX_M * mapScale * 1.2)
    fwdOff = cmdRole == WTO_CMD_DEFEND ? ((cap.ownerArmy == 0 || !cap.contested) ? -25.0 : -55.0) : 45.0
    fwdBias = cmdRole == WTO_CMD_DEFEND ? (cap.contested ? -0.10 : 0.08) : 0.25
  maxR = max(maxR, 180.0)
  minR = min(minR, max(75.0, maxR - 60.0))

[never_inline]
def private wto_station_ref(world : WtoWorldSnap const&; army, capIdx, cmdRole, corridorId : int; now : float;
                            myPos : float3; lanes : WtoTeamLanes const&; flankSign : float;
                            var fwdOff, fwdBias : float&; var refPos : float3&)
  let capPt = world.caps[capIdx].center
  let mySpawn = world.teamSpawnValid[army] ? world.teamSpawnCenter[army] : world.battleCenter
  let toEnemy = wto_lanes_enemy_dir(world, army, capIdx)
  var postOff = 0.0
  var postBias = 0.0
  if wto_lanes_cap_posture(world, army, capIdx, now, lanes, postOff, postBias)
    let fullUse = postBias >= 0.85 || cmdRole == WTO_CMD_OVERWATCH || cmdRole == WTO_CMD_FLANK
    fwdOff = fullUse ? postOff : max(fwdOff, 55.0)
    fwdBias = fullUse ? postBias : max(fwdBias, 0.35)
  elif postBias > 0.0 && cmdRole == WTO_CMD_DEFEND
    fwdOff = postOff
    fwdBias = postBias
  let rel = float3(myPos.x - capPt.x, 0.0, myPos.z - capPt.z)
  let curFwd = dot(rel, toEnemy)
  if curFwd > 30.0 && abs(dot(rel, float3(-toEnemy.z, 0.0, toEnemy.x))) < 420.0
    fwdOff = max(fwdOff, max(min(curFwd, 480.0), WTO_AI_CMD_ADV_PUSH_OFFSET_M * 0.7))
    fwdBias = max(fwdBias, 0.75)
  if abs(corridorId) == 2 && cmdRole == WTO_CMD_RESERVE && postBias < 0.85
    fwdBias = min(fwdBias, 0.25)
    fwdOff = min(fwdOff, 25.0)
  let latAxis = wto_cmd_battle_lat_axis(world, army)
  var rawRef = (cmdRole == WTO_CMD_RESERVE && fwdOff < 0.0) ? lerp(mySpawn, capPt, 0.55) : (capPt + toEnemy * fwdOff)
  if corridorId != 0
    rawRef += latAxis * wto_cmd_corridor_lat_offset(world, corridorId)
  elif cmdRole == WTO_CMD_FLANK
    rawRef += latAxis * (flankSign * 220.0)
  refPos = wto_cmd_clamp_away_enemy_spawn(world, army, wto_clamp_battle_xz(rawRef, world.battleCenter, world.battleRadius, 45.0))

[never_inline]
def private wto_try_vantage_station(world : WtoWorldSnap const&; army, capIdx, cmdRole, routeFilter : int;
                                    now : float; refPos, enemyPt : float3; minR, maxR, fwdBias : float;
                                    preferHd : bool; var claimed : WtoClaimedPosts&; var ord : WtoTaskOrder&) : bool
  let mySpawn = world.teamSpawnValid[army] ? world.teamSpawnCenter[army] : world.battleCenter
  var vp = WtoVantagePostOut()
  if !wto_navq_vantage_post_corridor(army, capIdx, cmdRole, routeFilter, ord.corridorId, WTO_AI_CMD_SECTOR_MAX_BOTS,
      refPos, mySpawn, enemyPt, minR, maxR, fwdBias, WTO_AI_CMD_STATION_SPACING_M, preferHd, claimed.count, claimed.pos, vp)
    return false
  let checkDist = vp.routeDistM > 80.0 ? vp.routeDistM : clamp((minR + maxR) * 0.5, 160.0, 950.0)
  var lookPt = vp.stance + vp.watchDir * checkDist
  var snapped = lookPt
  if wto_navq_nearest(1, 0, lookPt, 45.0, snapped) || wto_terrain_point_valid(army, snapped)
    lookPt.y = snapped.y
  let sees = wto_post_sees(world, vp.stance, lookPt) || wto_post_sees(world, vp.stance, world.caps[capIdx].center)
  if (!sees || wto_cmd_death_zone_kills(world, army, vp.stance, now) >= WTO_AI_MACRO_DEATH_ZONE_MIN_KILLS) && vp.hasAlt
    vp.stance = vp.altStance
    vp.hide = vp.altHide
    vp.hasAlt = false
    vp.retreatLen = 0
  vp.stance = wto_cmd_clamp_away_enemy_spawn(world, army, vp.stance)
  wto_posts_claim(vp.stance, claimed)
  ord.goalPos = vp.stance
  ord.hasCover = vp.kind >= 1
  ord.coverPos = vp.hide
  ord.peekPos = vp.stance
  ord.preciseStance = vp.kind >= 1
  ord.hasWatchDir = true
  ord.watchDir = vp.watchDir
  ord.hasAltGoal = vp.hasAlt
  ord.altGoalPos = vp.altStance
  ord.altCoverPos = vp.altHide
  ord.retreatPtCount = clamp(vp.retreatLen, 0, 4)
  for i in range(ord.retreatPtCount)
    ord.retreatPts[i] = vp.retreatPts[i]
  ord.routeIdx = routeFilter
  return true

[never_inline]
def private wto_fallback_open_post(world : WtoWorldSnap const&; army : int; now : float;
                                   center, focusPt, capCenter : float3; capRad : float;
                                   isTracked : bool; claimed : WtoClaimedPosts const&;
                                   var bestScore : float&; var bestStance : float3&)
  let toFocus = wto_xz_normalize(focusPt - center, float3(1.0, 0.0, 0.0))
  let lat = float3(-toFocus.z, 0.0, toFocus.x)
  for k in range(7)
    let raw = wto_cmd_clamp_away_enemy_spawn(world, army, wto_clamp_battle_xz(center + lat * (float(k - 3) * 38.0), world.battleCenter, world.battleRadius, 45.0))
    var probe = WtoNavProbeOut()
    if !wto_navq_probe(1, isTracked ? 0 : 1, raw, 8.0, probe) || !probe.onMesh || (probe.flags & (WTO_NAVQ_FLAG_ROAD | WTO_NAVQ_FLAG_CHOKEPOINT)) != 0
      continue
    if !wto_posts_free(world, army, now, probe.nearest, claimed) || wto_xz_dist_sq(probe.nearest, capCenter) < wto_sq(capRad + 22.0)
      continue
    let sees = wto_post_sees(world, probe.nearest, focusPt) || wto_post_sees(world, probe.nearest, capCenter)
    let sc = sqrt(wto_xz_dist_sq(center, probe.nearest)) - (sees ? 180.0 : 0.0) - ((sees && wto_post_hull_hidden(world, probe.nearest, focusPt)) ? 70.0 : 0.0)
    if sc < bestScore
      bestScore = sc
      bestStance = probe.nearest

[never_inline]
def private wto_pick_fallback_station(world : WtoWorldSnap const&; army, capIdx, cmdRole, slotRank : int;
                                      now : float; myPos, refPos : float3;
                                      minR, maxR, fwdBias, flankSign : float; preferHd, isTracked : bool;
                                      var claimed : WtoClaimedPosts&; var ord : WtoTaskOrder&)
  let capCenter = world.caps[capIdx].center
  let toEnemy = wto_lanes_enemy_dir(world, army, capIdx)
  let lat = float3(-toEnemy.z, 0.0, toEnemy.x)
  let band = float((slotRank % 3) - 1)
  var focusPt = cmdRole == WTO_CMD_DEFEND ? (capCenter + toEnemy * max(0.0, fwdBias * 95.0)) : (refPos + toEnemy * 175.0)
  var center = refPos + toEnemy * (25.0 + fwdBias * 65.0) + lat * (band * 155.0 + flankSign * 45.0)
  if ord.corridorId != 0
    center = refPos + toEnemy * (cmdRole == WTO_CMD_FLANK ? 70.0 : (25.0 + fwdBias * 45.0)) + lat * (band * 75.0)
  elif cmdRole == WTO_CMD_RESERVE
    center = refPos + lat * (flankSign * 265.0 + band * 95.0)
  elif cmdRole == WTO_CMD_FLANK
    center = refPos + toEnemy * 70.0 + lat * (flankSign * (110.0 + float(slotRank / 2) * 55.0))
  center = wto_cmd_clamp_away_enemy_spawn(world, army, wto_clamp_battle_xz(center, world.battleCenter, world.battleRadius, 45.0))
  var posts = WtoNavPostList()
  wto_navq_posts(center, focusPt, cmdRole == WTO_CMD_RESERVE ? 300.0 : 255.0, minR, maxR, preferHd, posts)
  var bestStance = center
  var bestHide = center
  var bestHasCov = false
  var bestScore = 1.0e9
  for i in range(posts.count)
    let st = wto_cmd_clamp_away_enemy_spawn(world, army, posts.stance[i])
    if !wto_posts_free(world, army, now, st, claimed) || wto_xz_dist_sq(st, capCenter) < wto_sq(world.caps[capIdx].radius + 22.0)
      continue
    let seesFocus = wto_post_sees(world, st, focusPt)
    if seesFocus || wto_post_sees(world, st, capCenter)
      let sc = sqrt(wto_xz_dist_sq(myPos, st)) * 0.25 + sqrt(wto_xz_dist_sq(center, st)) * 0.65 - (seesFocus ? 220.0 : 90.0) - (posts.kind[i] == 2 ? 75.0 : 30.0)
      if sc < bestScore
        bestScore = sc
        bestStance = st
        bestHide = posts.hide[i]
        bestHasCov = true
  if bestScore > 1.0e8
    wto_fallback_open_post(world, army, now, center, focusPt, capCenter, world.caps[capIdx].radius, isTracked, claimed, bestScore, bestStance)
  wto_posts_claim(bestStance, claimed)
  ord.goalPos = bestStance
  ord.hasCover = bestHasCov
  ord.coverPos = bestHide
  ord.peekPos = bestStance
  ord.preciseStance = bestHasCov
  ord.hasAltGoal = false
  ord.retreatPtCount = 0
  ord.routeIdx = -1
  ord.hasWatchDir = true
  ord.watchDir = wto_xz_normalize(focusPt - bestStance, toEnemy)

[never_inline]
def public wto_cmd_pick_station(world : WtoWorldSnap const&; army : int; now : float; myPos : float3;
                                capIdx, cmdRole, slotRank : int; vantLoaded : bool;
                                lanes : WtoTeamLanes const&; spec : WtoVehicleSpec const&;
                                var claimed : WtoClaimedPosts&; var ord : WtoTaskOrder&)
  if cmdRole == WTO_CMD_ASSAULT
    wto_pick_cap_inside(world, army, now, capIdx, spec.isTracked, claimed, ord)
    return
  var minR, maxR, fwdOff, fwdBias, flankSign : float
  var preferHd = false
  var routeFilter = 0
  var refPos = world.caps[capIdx].center
  wto_role_ranges(world, capIdx, cmdRole, ord.corridorId, slotRank, spec, minR, maxR, fwdOff, fwdBias, flankSign, preferHd, routeFilter)
  wto_station_ref(world, army, capIdx, cmdRole, ord.corridorId, now, myPos, lanes, flankSign, fwdOff, fwdBias, refPos)
  if !vantLoaded || !wto_try_vantage_station(world, army, capIdx, cmdRole, routeFilter, now, refPos, wto_enemy_origin(world, army, capIdx), minR, maxR, fwdBias, preferHd, claimed, ord)
    wto_pick_fallback_station(world, army, capIdx, cmdRole, slotRank, now, myPos, refPos, minR, maxR, fwdBias, flankSign, preferHd, spec.isTracked, claimed, ord)
