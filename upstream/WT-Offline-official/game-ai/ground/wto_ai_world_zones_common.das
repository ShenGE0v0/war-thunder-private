// The game's capture zones and respawn points for the world snapshot; wto_ai_world_layout_common
// turns them into zones, battle mode, battle bounds and team spawn centres.
options indenting = 2
options no_global_heap = true
module wto_ai_world_zones_common shared

require ecs
require math
require strings
require DagorMath
require Mission
require Unit
require Dacoll
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_world_layout_common

[never_inline]
def private wto_snap_cap_y(x, refY, z : float) : float
  let top = float3(x, refY + 25.0, z)
  var drop = 65.0
  if tracedown_normalized(top, drop, ETF_LMESH | ETF_HEIGHTMAP | ETF_STRUCTURES)
    return top.y - drop
  let hiTop = float3(x, max(refY + 120.0, 800.0), z)
  var hiDrop = hiTop.y + 200.0
  if tracedown_normalized(hiTop, hiDrop, ETF_LMESH | ETF_HEIGHTMAP)
    return hiTop.y - hiDrop
  return refY

[never_inline]
def private wto_collect_zone_entities(var pIds : int[8]&; var pPos : float3[8]&;
                                      var pRad : float[8]&; var pOwn : int[8]&;
                                      var nameHint : int&) : int
  var pCount = 0
  query() <| $ [es] (capture_zone__zoneId : int; transform : float3x4;
                     capture_zone__name : string = ""; sphere_zone__radius : float = 0.0;
                     capzone__approximateRadius : float = 0.0; capzone__owningTeam : int = -1)
    if pCount >= WTO_MAX_CAPS || capture_zone__zoneId < 0
      return
    if nameHint == WTO_MODE_UNKNOWN && !empty(capture_zone__name)
      if find(capture_zone__name, "bttl") >= 0
        nameHint = WTO_MODE_BTTL
      elif find(capture_zone__name, "conq") >= 0
        nameHint = WTO_MODE_CONQ
      elif find(capture_zone__name, "dom") >= 0
        nameHint = WTO_MODE_DOM
    var rad = max(sphere_zone__radius, capzone__approximateRadius)
    if rad <= 2.0 && !empty(capture_zone__name)
      let areaId = get_area_id(capture_zone__name)
      if areaId >= 0
        let lim = get_area_limits_xz(areaId)
        rad = 0.25 * (abs(lim.z - lim.x) + abs(lim.w - lim.y))
    if rad <= 2.0
      rad = 0.5 * min(length(transform[0]), length(transform[2]))
    pIds[pCount] = capture_zone__zoneId
    pPos[pCount] = transform[3]
    pRad[pCount] = clamp(rad > 2.0 ? rad : 25.0, 10.0, 180.0)
    pOwn[pCount] = (capzone__owningTeam == 1 || capzone__owningTeam == 2) ? capzone__owningTeam : 0
    pCount++
  return pCount

[never_inline]
def private wto_world_refresh_tickets(var snap : WtoWorldSnap&)
  if !snap.valid
    snap.ticketsValid = false
    for a in range(3)
      snap.teamTickets[a] = 0.0
      snap.teamMaxTickets[a] = 0.0
  var t1 : float = float(get_mp_team_tickets(1))
  var t2 : float = float(get_mp_team_tickets(2))
  var cap1 : float = 0.0
  var cap2 : float = 0.0
  var found : bool = t1 > 0.0 || t2 > 0.0 || snap.ticketsValid
  if !found
    query() <| $ [es] (mission_score__ticketsTeamA : int; mission_score__ticketsTeamB : int)
      if mission_score__ticketsTeamA > 0 || mission_score__ticketsTeamB > 0
        t1 = float(mission_score__ticketsTeamA)
        t2 = float(mission_score__ticketsTeamB)
        found = true
  query() <| $ [es] (team__id : int; team__score : float; team__scoreCap : float = 0.0)
    if (team__id == 1 || team__id == 2) && (team__score > 0.0 || team__scoreCap > 0.0)
      if team__id == 1
        t1 = team__score
        cap1 = team__scoreCap
      else
        t2 = team__score
        cap2 = team__scoreCap
      found = true
  if !found
    snap.ticketsValid = false
    return
  snap.teamTickets[1] = max(0.0, t1)
  snap.teamTickets[2] = max(0.0, t2)
  snap.teamMaxTickets[1] = max(snap.teamMaxTickets[1], max(cap1, snap.teamTickets[1]))
  snap.teamMaxTickets[2] = max(snap.teamMaxTickets[2], max(cap2, snap.teamTickets[2]))
  snap.ticketsValid = snap.teamMaxTickets[1] > 0.0 && snap.teamMaxTickets[2] > 0.0

[never_inline]
def private wto_collect_pve_defense_zone(snap : WtoWorldSnap const&; var ids : int[8]&;
                                         var centers : float3[8]&; var radii : float[8]&;
                                         var owners : int[8]&; var progress : float[8]&) : int
  var cx = 0.0
  var cz = 0.0
  var rad = 60.0
  var found = false
  let areaId = get_area_id("safe_zone")
  if areaId >= 0
    let lim = get_area_limits_xz(areaId)
    cx = 0.5 * (lim.x + lim.z)
    cz = 0.5 * (lim.y + lim.w)
    rad = clamp(0.25 * (abs(lim.z - lim.x) + abs(lim.w - lim.y)), 25.0, 180.0)
    found = true
  elif snap.teamSpawnValid[1]
    cx = snap.teamSpawnCenter[1].x
    cz = snap.teamSpawnCenter[1].z
    found = true
  if !found
    return 0
  let refY = snap.teamSpawnValid[1] ? snap.teamSpawnCenter[1].y : 120.0
  ids[0] = 0
  centers[0] = float3(cx, wto_snap_cap_y(cx, refY, cz), cz)
  radii[0] = rad
  owners[0] = 1
  progress[0] = -100.0
  return 1

[never_inline]
def public wto_world_refresh_caps(var snap : WtoWorldSnap&)
  wto_world_refresh_tickets(snap)
  var pIds : int[8]
  var pPos : float3[8]
  var pRad : float[8]
  var pOwn : int[8]
  var nameHint = WTO_MODE_UNKNOWN
  let pCount = wto_collect_zone_entities(pIds, pPos, pRad, pOwn, nameHint)
  var ids : int[8]
  var centers : float3[8]
  var radii : float[8]
  var owners : int[8]
  var progress : float[8]
  var count = 0
  for_each_capture_zone() <| $(zone : CaptureZone)
    if count >= WTO_MAX_CAPS || !zone.isEnabled
      return
    var f = -1
    for p in range(pCount)
      if pIds[p] == zone.id
        f = p
        break
    if f < 0
      return
    ids[count] = zone.id
    centers[count] = float3(pPos[f].x, wto_snap_cap_y(pPos[f].x, pPos[f].y, pPos[f].z), pPos[f].z)
    radii[count] = pRad[f]
    owners[count] = pOwn[f]
    progress[count] = float(zone.captureProgressVal)
    count++
  if snap.pveMode && count == 0
    count = wto_collect_pve_defense_zone(snap, ids, centers, radii, owners, progress)
  wto_layout_set_caps(snap, count, ids, centers, radii, owners, progress, nameHint)

// Ground respawn points of each team near the battle, summed per army.
[never_inline]
def private wto_collect_team_spawns(snap : WtoWorldSnap const&; var sumPos : float3[3]&; var spCnt : int[3]&)
  for a in range(3)
    sumPos[a] = float3(0.0, 0.0, 0.0)
    spCnt[a] = 0
  let maxDistSq = wto_layout_spawn_reach_sq(snap)
  get_respawn_points() <| $(active, resptype, team, pos)
    if !active || (team != 1 && team != 2)
      return
    if resptype == "human" || resptype == "aircraft" || resptype == "helicopter"
      return
    if snap.battleRadius > 1.0 && wto_xz_dist_sq(pos, snap.battleCenter) > maxDistSq
      return
    sumPos[team] += pos
    spCnt[team]++

[never_inline]
def public wto_world_refresh_bounds_and_spawns(var snap : WtoWorldSnap&)
  wto_layout_battle_bounds(snap)
  if wto_layout_needs_spawns(snap)
    var sumPos : float3[3]
    var spCnt : int[3]
    wto_collect_team_spawns(snap, sumPos, spCnt)
    wto_layout_team_spawns(snap, sumPos, spCnt)
    wto_layout_battle_bounds(snap)
