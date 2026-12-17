// Path source for battles without a baked navigation pack (navEngine fallback): the level's stock
// road navmesh, thinned to direction changes. Used only when the battle decided on the fallback.
options indenting = 2
options no_global_heap = true
module wto_ai_stockpath_common shared

require ecs
require math
require pathfinder
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_boundary_common

[never_inline]
def private wto_stock_project(navIdx : int; var pt : float3&) : bool
  if project_to_nearest_navmesh_point_no_obstacles_ex(navIdx, pt, float3(WTO_AI_NAVMESH_SNAP_M, 64.0, WTO_AI_NAVMESH_SNAP_M))
    return true
  return project_to_nearest_navmesh_point_no_obstacles_ex(navIdx, pt, float3(WTO_AI_NAVMESH_GOAL_SNAP_M, 130.0, WTO_AI_NAVMESH_GOAL_SNAP_M))

// Stock road path from start to goal as at most 96 corners; false when the stock mesh has none.
[never_inline]
def public wto_stock_path(army : int; start, goal : float3; var pts : float3[96]&; var count : int&) : bool
  count = 0
  let navIdx = pathfinder_is_loaded_ex(1) ? 1 : (pathfinder_is_loaded_ex(0) ? 0 : -1)
  if navIdx < 0
    return false
  var sPt = start
  var gPt = goal
  if !wto_stock_project(navIdx, sPt) || !wto_stock_project(navIdx, gPt)
    return false
  let maxKeep = 95
  find_path_ex(navIdx, sPt, gPt, float3(32.0, 48.0, 32.0), 9.0, 2.5, null) <| $(path : array<float3>#)
    let total = length(path)
    if total <= 0
      return
    pts[0] = path[0]
    count = 1
    let minStepSq = total > maxKeep ? wto_sq(max(12.0, float(total) * 9.0 / float(maxKeep))) : 0.0
    for i in range(1, total)
      if count >= maxKeep
        break
      let prev = pts[count - 1]
      var isCorner = false
      if i + 1 < total
        let d0 = wto_xz_normalize(path[i] - prev, float3(1.0, 0.0, 0.0))
        let d1 = wto_xz_normalize(path[i + 1] - path[i], d0)
        isCorner = dot(d0, d1) < 0.86
      if i == total - 1 || isCorner || wto_xz_dist_sq(prev, path[i]) >= minStepSq
        pts[count] = path[i]
        count++
    if count < maxKeep && wto_xz_dist_sq(pts[count - 1], path[total - 1]) > 9.0
      pts[count] = path[total - 1]
      count++
  return count >= 2 && wto_boundary_corridor_allowed(army, start, pts, count)
