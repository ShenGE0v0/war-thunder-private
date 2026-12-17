// Dynamic death-zone and watched-zone hazard reporting: tracks per-team kill clusters and
// long-range enemy hits, pushes team-scoped dynamic cost circles into wtoNav, and replans
// friendly corridors passing through newly formed heavy hazards.
options indenting = 2
options no_global_heap = true
module wto_ai_hazard_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_nav_types_common
require %appGame.wtoai.wto_ai_polyline_common
require %appGame.wtoai.wto_ai_navquery_common
require %appGame.wtoai.wto_ai_navmesh_common
require %appGame.wtoai.wto_ai_world_common

// Capture zones are contested objectives and must never be blocked off as death/watched zones.
[never_inline]
def public wto_hazard_in_cap_exempt(world : WtoWorldSnap const&; pos : float3) : bool
  for c in range(world.capCount)
    let lim = world.caps[c].radius + WTO_AI_MACRO_DZ_CAP_EXEMPT_M
    if wto_xz_dist_sq(pos, world.caps[c].center) <= wto_sq(lim)
      return true
  return false

// Own spawn exits must never be sealed shut by heavy hazard penalties.
[never_inline]
def public wto_hazard_near_own_spawn(world : WtoWorldSnap const&; army : int; pos : float3) : bool
  if army < 1 || army > 2 || !world.teamSpawnValid[army]
    return false
  return wto_xz_dist_sq(pos, world.teamSpawnCenter[army]) <= wto_sq(WTO_AI_MACRO_DZ_SPAWN_EXEMPT_M)

// Counts recent own-team deaths within the death-zone radius in the last `ttlSec` seconds.
[never_inline]
def public wto_hazard_recent_deaths(world : WtoWorldSnap const&; army : int; pos : float3; now, ttlSec : float) : int
  if army != 1 && army != 2
    return 0
  let radSq = wto_sq(WTO_AI_MACRO_DEATH_ZONE_RAD_M)
  var kills = 0
  for i in range(WTO_MAX_DEATHS)
    assume d = world.deaths[i]
    if d.army == army && d.at > -50.0 && (now - d.at) <= ttlSec && wto_xz_dist_sq(pos, d.pos) <= radSq
      kills++
  return kills

[never_inline]
def private wto_hazard_death_cluster(world : WtoWorldSnap const&; army : int; pos : float3; now, ttlSec : float;
                                     var centroid : float3&) : int
  let radSq = wto_sq(WTO_AI_MACRO_DEATH_ZONE_RAD_M)
  var kills = 0
  var sum = float3(0.0, 0.0, 0.0)
  for i in range(WTO_MAX_DEATHS)
    assume d = world.deaths[i]
    if d.army == army && d.at > -50.0 && (now - d.at) <= ttlSec && wto_xz_dist_sq(pos, d.pos) <= radSq
      kills++
      sum += d.pos
  centroid = kills > 0 ? (sum / float(kills)) : pos
  return kills

// Requests immediate path replanning for same-team bots whose remaining corridor passes near `pos`.
[never_inline]
def public wto_hazard_replan_team_corridors(army : int; pos : float3; radiusM : float; var bots : WtoBotSlot[64]&)
  let reachSq = wto_sq(radiusM)
  for i in range(WTO_MAX_BOTS)
    assume rt = bots[i].route
    if !bots[i].used || bots[i].army != army || rt.corridorLen < 2
      continue
    let startSeg = max(0, rt.segIdx)
    for k in range(startSeg, rt.corridorLen - 1)
      var t = 0.0
      if wto_poly_seg_closest(rt.corridor[k], rt.corridor[k + 1], pos, t) <= reachSq
        rt.replanRequested = true
        break

// Records a team-scoped death-zone penalty in wtoNav; escalates to a heavy detour and replans
// friendly corridors once clustered deaths reach WTO_AI_MACRO_DEATH_ZONE_MIN_KILLS.
[never_inline]
def public wto_hazard_report_death(world : WtoWorldSnap const&; navState, army : int; pos : float3; now : float;
                                   var bots : WtoBotSlot[64]&)
  if navState != WTO_NAVMESH_LOADED || (army != 1 && army != 2) || !wto_is_finite3(pos)
    return
  if wto_hazard_in_cap_exempt(world, pos)
    return
  let group = army - 1
  var centroid = pos
  let kills = wto_hazard_death_cluster(world, army, pos, now, WTO_AI_MACRO_DZ_HEAVY_TTL_SEC, centroid)
  let nearSpawn = wto_hazard_near_own_spawn(world, army, pos)
  let heavy = !nearSpawn && kills >= WTO_AI_MACRO_DEATH_ZONE_MIN_KILLS
  var center = pos
  var rad = max(30.0, WTO_AI_MACRO_DEATH_ZONE_RAD_M * 0.75)
  var mul = WTO_AI_MACRO_DZ_NAV_COST_MUL
  var ttl = WTO_AI_MACRO_DZ_NAV_TTL_SEC
  if nearSpawn
    rad = min(WTO_AI_MACRO_DEATH_ZONE_RAD_M * 0.65, 42.0)
  elif heavy
    center = wto_hazard_in_cap_exempt(world, centroid) ? pos : centroid
    rad = WTO_AI_MACRO_DEATH_ZONE_RAD_M
    mul = WTO_AI_MACRO_DZ_HEAVY_COST_MUL
    ttl = WTO_AI_MACRO_DZ_HEAVY_TTL_SEC
  wto_navq_add_team_dynamic(center, rad, mul, now + ttl, group)
  if heavy
    wto_hazard_replan_team_corridors(army, center, rad, bots)
  if WTO_AI_DIAG_TELEMETRY
    print("WTO_AI|DEATH_ZONE|army={army}|kills={kills}|heavy={heavy ? 1 : 0}|pos={center}|r={rad}|mul={mul}\n")

// Tags a light team-scoped watched zone when an own-team ground vehicle takes damaging enemy fire
// from beyond point-blank range outside capture and spawn exemptions.
[never_inline]
def public wto_hazard_report_hit(world : WtoWorldSnap const&; navState, army : int; pos : float3;
                                 offEid : EntityId; hpDropped : bool; now : float)
  if !hpDropped || navState != WTO_NAVMESH_LOADED || (army != 1 && army != 2) || !wto_is_finite3(pos)
    return
  if wto_hazard_in_cap_exempt(world, pos) || wto_hazard_near_own_spawn(world, army, pos)
    return
  let offIdx = wto_world_find_unit(world, offEid)
  if offIdx >= 0
    assume att = world.units[offIdx]
    if att.army == army || att.isAir || wto_xz_dist_sq(pos, att.pos) < wto_sq(100.0)
      return
  wto_navq_add_team_dynamic(pos, WTO_AI_MACRO_WATCH_RAD_M, WTO_AI_MACRO_WATCH_COST_MUL,
                            now + WTO_AI_MACRO_WATCH_TTL_SEC, army - 1)
