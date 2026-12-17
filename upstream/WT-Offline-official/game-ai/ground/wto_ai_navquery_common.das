// Script side of the native navigation queries ("wtoNav" mission action, local_mp_nav.c):
// queued path searches, mesh probes/raycasts, dynamic costs, and `.wtovant` vantage queries.
options indenting = 2
options no_global_heap = true
module wto_ai_navquery_common shared

require ecs
require math
require DagorDataBlock
require DagorSystem
require Mission
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_nav_types_common

let public WTO_PATH_FULL = 0
let public WTO_PATH_PARTIAL = 1
let public WTO_PATH_NO_START = 2
let public WTO_PATH_NO_GOAL = 3
let public WTO_PATH_FAILED = 4
let public WTO_PATH_PENDING = 5
let public WTO_PATH_STALE = 6
let public WTO_NAVQ_LANE_SLOT0 = 64
let public WTO_NAVQ_SELFTEST_SLOT0 = 144
let public WTO_NAVQ_FLAG_CHOKEPOINT = 8
let public WTO_NAVQ_FLAG_ROAD = 32

[safe_when_uninitialized]
struct public WtoNavProbeOut
  onMesh : bool = false
  nearest : float3 = float3(0.0, 0.0, 0.0)
  offsetM : float = 0.0
  wallDistM : float = 99.0
  area : int = 0
  flags : int = 0

[safe_when_uninitialized]
struct public WtoNavCoverOut
  found : bool = false
  kind : int = 0
  hasPeek : bool = false
  pos : float3 = float3(0.0, 0.0, 0.0)
  peek : float3 = float3(0.0, 0.0, 0.0)

[safe_when_uninitialized]
struct public WtoNavPostList
  count : int = 0
  kind : int[12]
  stance : float3[12]
  hide : float3[12]

[never_inline]
def private wto_navq_status(a : string) : int
  if a == "full" || a == "partial"
    return a == "full" ? WTO_PATH_FULL : WTO_PATH_PARTIAL
  if a == "no_start" || a == "no_goal"
    return a == "no_start" ? WTO_PATH_NO_START : WTO_PATH_NO_GOAL
  return a == "pending" ? WTO_PATH_PENDING : (a == "stale" ? WTO_PATH_STALE : WTO_PATH_FAILED)

[never_inline]
def private wto_navq_add_point(var blk : DataBlock&; prefix : string; p : float3)
  add(blk, "{prefix}x", "{p.x}")
  add(blk, "{prefix}y", "{p.y}")
  add(blk, "{prefix}z", "{p.z}")

[never_inline]
def private wto_navq_get_point(blk : DataBlock const&; kx, ky, kz : string) : float3
  return float3(float(datablock_getInt(blk, kx, 0)) * 0.01, float(datablock_getInt(blk, ky, 0)) * 0.01, float(datablock_getInt(blk, kz, 0)) * 0.01)
[never_inline]
def public wto_navq_path_request(slot, tier, costFilter, army : int; start, goal : float3) : int
  var ticket = 0
  using() <| $(var blk : DataBlock)
    add(blk, "op", "path_request")
    add(blk, "slot", "{slot}")
    add(blk, "tier", "{tier}")
    add(blk, "filter", "{costFilter}")
    add(blk, "army", "{army}")
    add(blk, "group", slot < WTO_NAVQ_LANE_SLOT0 ? "{army}" : "0")
    add(blk, "snap", "{WTO_AI_NAVMESH_SNAP_M}")
    add(blk, "goalSnap", "{WTO_AI_NAVMESH_GOAL_SNAP_M}")
    wto_navq_add_point(blk, "s", start)
    wto_navq_add_point(blk, "g", goal)
    call_mission_action("wtoNav", blk)
    ticket = datablock_getInt(blk, "ticket", 0)
  return ticket

[never_inline]
def public wto_navq_path_result(slot, ticket : int; var pts : float3[96]&; var count : int&; var lenM : float&; var truncated : bool&) : int
  var status = WTO_PATH_FAILED
  using() <| $(var blk : DataBlock)
    add(blk, "op", "path_result")
    add(blk, "slot", "{slot}")
    add(blk, "ticket", "{ticket}")
    call_mission_action("wtoNav", blk)
    status = wto_navq_status(datablock_getStr(blk, "status", ""))
    if status != WTO_PATH_FULL && status != WTO_PATH_PARTIAL
      return
    count = clamp(datablock_getInt(blk, "count", 0), 0, 96)
    lenM = float(datablock_getInt(blk, "lenCm", 0)) * 0.01
    truncated = datablock_getInt(blk, "truncated", 0) != 0
    for i in range(count)
      pts[i] = wto_navq_get_point(blk, "p{i}x", "p{i}y", "p{i}z")
  return status

[never_inline]
def public wto_navq_probe(tier, costFilter : int; pos : float3; wallRadiusM : float; var probe : WtoNavProbeOut&) : bool
  var answered = false
  using() <| $(var blk : DataBlock)
    add(blk, "op", "probe")
    add(blk, "tier", "{tier}")
    add(blk, "filter", "{costFilter}")
    add(blk, "snap", "{WTO_AI_NAVMESH_SNAP_M}")
    add(blk, "wallR", "{wallRadiusM}")
    wto_navq_add_point(blk, "p", pos)
    call_mission_action("wtoNav", blk)
    let onMesh = datablock_getInt(blk, "onMesh", -1)
    answered = onMesh >= 0
    probe.onMesh = onMesh == 1
    if !probe.onMesh
      return
    probe.offsetM = float(datablock_getInt(blk, "offCm", 0)) * 0.01
    probe.wallDistM = float(datablock_getInt(blk, "wallCm", 0)) * 0.01
    probe.area = datablock_getInt(blk, "area", 0)
    probe.flags = datablock_getInt(blk, "flags", 0)
    probe.nearest = wto_navq_get_point(blk, "nx", "ny", "nz")
  return answered

[never_inline]
def public wto_navq_raycast(tier, costFilter : int; start, goal : float3; var hitFrac : float&) : int
  var clear = -1
  hitFrac = 0.0
  using() <| $(var blk : DataBlock)
    add(blk, "op", "raycast")
    add(blk, "tier", "{tier}")
    add(blk, "filter", "{costFilter}")
    add(blk, "snap", "{WTO_AI_NAVMESH_SNAP_M}")
    wto_navq_add_point(blk, "s", start)
    wto_navq_add_point(blk, "g", goal)
    call_mission_action("wtoNav", blk)
    clear = datablock_getInt(blk, "clear", -1)
    hitFrac = float(datablock_getInt(blk, "hitPm", 0)) * 0.001
  return clear
[never_inline]
def public wto_navq_nearest(tier, costFilter : int; pos : float3; radiusM : float; var outPt : float3&; army : int = 0) : bool
  var found = false
  using() <| $(var blk : DataBlock)
    add(blk, "op", "nearest")
    add(blk, "army", "{army}")
    add(blk, "tier", "{tier}")
    add(blk, "filter", "{costFilter}")
    add(blk, "radius", "{radiusM}")
    wto_navq_add_point(blk, "p", pos)
    call_mission_action("wtoNav", blk)
    found = datablock_getInt(blk, "found", 0) == 1
    if found
      outPt = wto_navq_get_point(blk, "x", "y", "z")
  return found
[never_inline]
def public wto_navq_add_team_dynamic(pos : float3; radiusM, costMul, untilAt : float; group : int)
  using() <| $(var blk : DataBlock)
    add(blk, "op", "dynamic")
    wto_navq_add_point(blk, "p", pos)
    add(blk, "radius", "{radiusM}")
    add(blk, "mul", "{costMul}")
    add(blk, "until", "{untilAt}")
    add(blk, "group", "{group}")
    call_mission_action("wtoNav", blk)
[never_inline]
def public wto_navq_add_dynamic(pos : float3; radiusM, costMul, untilAt : float)
  wto_navq_add_team_dynamic(pos, radiusM, costMul, untilAt, -1)
[never_inline]
def public wto_navq_cover(pos, threatPos : float3; minR, maxR : float; forwardOk, fullOnly : bool; var outCov : WtoNavCoverOut&) : bool
  outCov = WtoNavCoverOut()
  using() <| $(var blk : DataBlock)
    add(blk, "op", "cover")
    wto_navq_add_point(blk, "p", pos)
    wto_navq_add_point(blk, "t", threatPos)
    add(blk, "minR", "{minR}")
    add(blk, "maxR", "{maxR}")
    add(blk, "fwd", forwardOk ? "1" : "0")
    add(blk, "full", fullOnly ? "1" : "0")
    call_mission_action("wtoNav", blk)
    outCov.found = datablock_getInt(blk, "found", 0) == 1
    if !outCov.found
      return
    outCov.kind = datablock_getInt(blk, "kind", 1)
    outCov.hasPeek = datablock_getInt(blk, "hasPeek", 0) == 1
    outCov.pos = wto_navq_get_point(blk, "cx", "cy", "cz")
    if outCov.hasPeek
      outCov.peek = wto_navq_get_point(blk, "kx", "ky", "kz")
  return outCov.found
[never_inline]
def public wto_navq_posts(center, focus : float3; searchR, minFocusR, maxFocusR : float; preferHullDown : bool; var outPosts : WtoNavPostList&) : int
  outPosts.count = 0
  using() <| $(var blk : DataBlock)
    add(blk, "op", "posts")
    wto_navq_add_point(blk, "s", center)
    wto_navq_add_point(blk, "f", focus)
    add(blk, "rad", "{searchR}")
    add(blk, "minR", "{minFocusR}")
    add(blk, "maxR", "{maxFocusR}")
    add(blk, "hd", preferHullDown ? "1" : "0")
    call_mission_action("wtoNav", blk)
    outPosts.count = clamp(datablock_getInt(blk, "count", 0), 0, 12)
    for i in range(outPosts.count)
      outPosts.stance[i] = wto_navq_get_point(blk, "s{i}x", "s{i}y", "s{i}z")
      outPosts.hide[i] = wto_navq_get_point(blk, "h{i}x", "h{i}y", "h{i}z")
      outPosts.kind[i] = datablock_getInt(blk, "k{i}", 1)
  return outPosts.count
[never_inline]
def private wto_navq_read_vant_post(blk : DataBlock const&; var out : WtoVantagePostOut&) : bool
  out.found = datablock_getInt(blk, "found", 0) == 1
  if !out.found
    return false
  out.kind = datablock_getInt(blk, "kind", 0)
  out.stance = wto_navq_get_point(blk, "sx", "sy", "sz")
  out.hide = wto_navq_get_point(blk, "hx", "hy", "hz")
  let rawW = wto_navq_get_point(blk, "wx", "wy", "wz")
  let wLen = sqrt(rawW.x * rawW.x + rawW.z * rawW.z)
  out.watchDir = wLen > 0.01 ? float3(rawW.x / wLen, 0.0, rawW.z / wLen) : float3(1.0, 0.0, 0.0)
  out.hasAlt = datablock_getInt(blk, "hasAlt", 0) == 1
  if out.hasAlt
    out.altStance = wto_navq_get_point(blk, "ax", "ay", "az")
    out.altHide = wto_navq_get_point(blk, "ahx", "ahy", "ahz")
  out.retreatLen = clamp(datablock_getInt(blk, "rlen", 0), 0, 4)
  for i in range(out.retreatLen)
    out.retreatPts[i] = wto_navq_get_point(blk, "r{i}x", "r{i}y", "r{i}z")
  out.crossfire = float(datablock_getInt(blk, "xfirePm", 0)) * 0.001
  out.routeDistM = float(datablock_getInt(blk, "rdistCm", 0)) * 0.01
  return true
[never_inline]
def public wto_navq_vantage_loaded() : bool
  var loaded = false
  using() <| $(var blk : DataBlock)
    add(blk, "op", "vant_loaded")
    call_mission_action("wtoNav", blk)
    loaded = datablock_getInt(blk, "loaded", 0) == 1
  return loaded
[never_inline]
def public wto_navq_vantage_route(army, zoneIdx, rank : int; var out : WtoVantageRouteOut&) : bool
  out = WtoVantageRouteOut()
  using() <| $(var blk : DataBlock)
    add(blk, "op", "vant_route")
    add(blk, "army", "{army}")
    add(blk, "zone", "{zoneIdx}")
    add(blk, "rank", "{rank}")
    call_mission_action("wtoNav", blk)
    out.found = datablock_getInt(blk, "found", 0) == 1
    if !out.found
      return
    out.pointCount = clamp(datablock_getInt(blk, "count", 0), 0, 24)
    out.lengthM = float(datablock_getInt(blk, "lenCm", 0)) * 0.01
    for i in range(out.pointCount)
      out.points[i] = wto_navq_get_point(blk, "p{i}x", "p{i}y", "p{i}z")
  return out.found
[never_inline]
def public wto_navq_vantage_post_corridor(army, zoneIdx, role, routeFilter, corridorId, sectorMaxBots : int; refPos, mySpawn, enemySpawn : float3; minRangeM, maxRangeM, forwardBias, minSpacingM : float; preferHullDown : bool; claimedCount : int; claimed : float3[64]; var out : WtoVantagePostOut&) : bool
  out = WtoVantagePostOut()
  using() <| $(var blk : DataBlock)
    add(blk, "op", "vant_post")
    add(blk, "army", "{army}")
    add(blk, "zone", "{zoneIdx}")
    add(blk, "role", "{role}")
    add(blk, "route", "{routeFilter}")
    add(blk, "corridor", "{corridorId}")
    add(blk, "secCap", "{sectorMaxBots}")
    wto_navq_add_point(blk, "r", refPos)
    wto_navq_add_point(blk, "m", mySpawn)
    wto_navq_add_point(blk, "e", enemySpawn)
    add(blk, "minR", "{minRangeM}")
    add(blk, "maxR", "{maxRangeM}")
    add(blk, "fwdBias", "{forwardBias}")
    add(blk, "space", "{minSpacingM}")
    add(blk, "hd", preferHullDown ? "1" : "0")
    let cnt = clamp(claimedCount, 0, 64)
    add(blk, "claimed", "{cnt}")
    for i in range(cnt)
      wto_navq_add_point(blk, "c{i}", claimed[i])
    call_mission_action("wtoNav", blk)
    wto_navq_read_vant_post(blk, out)
  return out.found
[never_inline]
def public wto_navq_vantage_post(army, zoneIdx, role, routeFilter : int; refPos, enemySpawn : float3; minRangeM, maxRangeM, forwardBias, minSpacingM : float; preferHullDown : bool; claimedCount : int; claimed : float3[64]; var out : WtoVantagePostOut&) : bool
  return wto_navq_vantage_post_corridor(army, zoneIdx, role, routeFilter, 0, 3, refPos, float3(0.0, 0.0, 0.0), enemySpawn, minRangeM, maxRangeM, forwardBias, minSpacingM, preferHullDown, claimedCount, claimed, out)
[never_inline]
def public wto_navq_vantage_seek(nearPos, targetPos : float3; maxMoveM : float; preferCover : bool; var out : WtoVantagePostOut&) : bool
  out = WtoVantagePostOut()
  using() <| $(var blk : DataBlock)
    add(blk, "op", "vant_seek")
    wto_navq_add_point(blk, "n", nearPos)
    wto_navq_add_point(blk, "t", targetPos)
    add(blk, "maxM", "{maxMoveM}")
    add(blk, "cov", preferCover ? "1" : "0")
    call_mission_action("wtoNav", blk)
    wto_navq_read_vant_post(blk, out)
  return out.found
