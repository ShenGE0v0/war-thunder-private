// Ground battle limits come from the live mission for the vehicle's team.
options indenting = 2
options no_global_heap = true
module wto_ai_boundary_common shared

require math
require Mission
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common

[never_inline]
def public wto_boundary_allows(army : int; pos : float3; clearanceM : float = 0.0) : bool
  let point = pos
  return (das_is_in_battle_area(point, true, army, -clearanceM, false, false) &&
    !das_is_in_battle_area(point, true, army, clearanceM, true, false))

[never_inline]
def public wto_boundary_segment_allowed(army : int; start, goal : float3) : bool
  if !wto_boundary_allows(army, start) || !wto_boundary_allows(army, goal)
    return false
  let dist = sqrt(wto_xz_dist_sq(start, goal))
  if dist <= 0.0
    return true
  let stepM = WTO_AI_NAV_BOUNDARY_STEP_M
  let padding = stepM * 0.5
  // A leg that starts or ends near the line may still head inward. The driver checks its motion.
  let margin = wto_boundary_allows(army, start, padding) && wto_boundary_allows(army, goal, padding) ? padding : 0.0
  let steps = max(1, int(ceil(dist / stepM)))
  for i in range(steps)
    let point = lerp(start, goal, (float(i) + 0.5) / float(steps))
    if !wto_boundary_allows(army, point, margin)
      return false
  return true

[never_inline]
def public wto_boundary_corridor_allowed(army : int; start : float3; points : float3[96]; count : int) : bool
  var previous = start
  for i in range(count)
    if !wto_boundary_segment_allowed(army, previous, points[i])
      return false
    previous = points[i]
  return count > 0
