// XZ geometry on path corner lists (float3[96] plus a count): length, sampling, tracking a
// position along the path and walking forward or back from it.
options indenting = 2
options no_global_heap = true
module wto_ai_polyline_common shared

require math
require %appGame.wtoai.wto_ai_math_common

// Closest point of segment a-b to p in the XZ plane: `t` in 0..1, returns the squared distance.
[never_inline]
def public wto_poly_seg_closest(a, b, p : float3; var t : float&) : float
  let abx = b.x - a.x
  let abz = b.z - a.z
  let lenSq = abx * abx + abz * abz
  t = lenSq > 1.0e-6 ? clamp(((p.x - a.x) * abx + (p.z - a.z) * abz) / lenSq, 0.0, 1.0) : 0.0
  let cx = a.x + abx * t
  let cz = a.z + abz * t
  return wto_sq(p.x - cx) + wto_sq(p.z - cz)

[never_inline]
def public wto_poly_length(pts : float3[96]; count : int) : float
  var total = 0.0
  for i in range(1, count)
    total += sqrt(wto_xz_dist_sq(pts[i - 1], pts[i]))
  return total

// Point `frac` (0..1) of the way along the path.
[never_inline]
def public wto_poly_sample(pts : float3[96]; count : int; frac : float) : float3
  if count <= 0
    return float3(0.0, 0.0, 0.0)
  let target = wto_poly_length(pts, count) * clamp(frac, 0.0, 1.0)
  var acc = 0.0
  for i in range(1, count)
    let seg = sqrt(wto_xz_dist_sq(pts[i - 1], pts[i]))
    if acc + seg >= target && seg > 0.01
      return lerp(pts[i - 1], pts[i], (target - acc) / seg)
    acc += seg
  return pts[count - 1]

// Segment closest to `pos` among the few after `fromSeg` (never behind it); returns the XZ distance.
[never_inline]
def public wto_poly_track(pts : float3[96]; count : int; fromSeg : int; pos : float3;
                          var seg : int&; var t : float&) : float
  seg = clamp(fromSeg, 0, max(0, count - 2))
  t = 0.0
  if count < 2
    return count == 1 ? sqrt(wto_xz_dist_sq(pos, pts[0])) : 0.0
  var bestSq = 1.0e12
  let last = min(count - 2, seg + 6)
  for k in range(seg, last + 1)
    var tk = 0.0
    let dSq = wto_poly_seg_closest(pts[k], pts[k + 1], pos, tk)
    if dSq <= bestSq
      bestSq = dSq
      seg = k
      t = tk
  return sqrt(bestSq)

// Point `dist` metres further along the path than (seg, t); the last corner when past the end.
[never_inline]
def public wto_poly_walk(pts : float3[96]; count : int; seg : int; t, dist : float) : float3
  if count <= 0
    return float3(0.0, 0.0, 0.0)
  if count == 1
    return pts[0]
  let s0 = clamp(seg, 0, count - 2)
  var cur = lerp(pts[s0], pts[s0 + 1], t)
  var left = dist
  for k in range(s0 + 1, count)
    let segLen = sqrt(wto_xz_dist_sq(cur, pts[k]))
    if segLen >= left && segLen > 1.0e-3
      return lerp(cur, pts[k], left / segLen)
    left -= segLen
    cur = pts[k]
  return pts[count - 1]

// Point `dist` metres back along the path from (seg, t); the first corner when past the start.
[never_inline]
def public wto_poly_walk_back(pts : float3[96]; count : int; seg : int; t, dist : float) : float3
  if count <= 0
    return float3(0.0, 0.0, 0.0)
  if count == 1
    return pts[0]
  let s0 = clamp(seg, 0, count - 2)
  var cur = lerp(pts[s0], pts[s0 + 1], t)
  var left = dist
  var k = s0
  while k >= 0
    let segLen = sqrt(wto_xz_dist_sq(cur, pts[k]))
    if segLen >= left && segLen > 1.0e-3
      return lerp(cur, pts[k], left / segLen)
    left -= segLen
    cur = pts[k]
    k--
  return pts[0]
