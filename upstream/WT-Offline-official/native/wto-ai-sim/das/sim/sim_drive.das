// The simulated vehicle model: takes the AI driver's throttle, steering, brake and hand brake
// (wto_drive_axes) and moves the hull. Tracked vehicles turn on the spot at low speed (slower
// without a neutral gear), wheeled ones only while rolling; steering
// while reversing swings the rear toward the steered side, as the AI's reverse logic expects.
// A move that would put the hull into a hard object or another vehicle (live or wreck) is
// refused and the vehicle stops.
options indenting = 2
module sim_drive shared public

require math
require wto_sim
require %appGame.wtoai.wto_ai_math_common
require %wtosim.sim_tuning
require %wtosim.sim_vehicle

def private approach(x, target, step : float) : float
  return x < target ? min(target, x + step) : max(target, x - step)

def private next_speed(v : SimVehicle; thr, brk, hand : float; dt : float) : float
  let acc = v.accel * dt
  var s = v.speed
  if thr > 0.01
    let target = v.vFwd * thr
    s = s < 0.0 ? approach(s, 0.0, SIM_BRAKE_DECEL * dt) : (s < target ? approach(s, target, acc) : approach(s, target, SIM_COAST_DECEL * dt))
  elif thr < -0.01
    let target = v.vRev * thr
    s = s > 0.0 ? approach(s, 0.0, SIM_BRAKE_DECEL * dt) : (s > target ? approach(s, target, acc) : approach(s, target, SIM_COAST_DECEL * dt))
  else
    s = approach(s, 0.0, SIM_COAST_DECEL * dt)
  let b = clamp(max(brk, hand), 0.0, 1.0)
  if b > 0.0
    s = approach(s, 0.0, SIM_BRAKE_DECEL * b * dt)
  return s

// Yaw rate: neutral steering on the spot, a speed-limited turn when moving (mirrored in reverse).
def private next_yaw_rate(v : SimVehicle; str, hand, speed : float) : float
  if hand > 0.5
    return 0.0
  let absV = abs(speed)
  let pivot = v.pivotRate
  var moving = min(v.turnRate, SIM_LAT_ACCEL / max(absV, 0.5))
  if !v.tracked
    moving = min(moving, absV / SIM_WHEEL_MIN_RADIUS_M)
  let k = clamp(absV, 0.0, 1.0)
  let dirSign = speed >= 0.0 ? 1.0 : -1.0
  return clamp(str, -1.0, 1.0) * ((1.0 - k) * pivot + k * dirSign * moving)

def private corners(pos : float3; yaw, halfLen, halfWid : float; var out : float2[4])
  let f = float2(cos(yaw), sin(yaw))
  let l = float2(-f.y, f.x)
  out[0] = pos.xz + f * halfLen + l * halfWid
  out[1] = pos.xz + f * halfLen - l * halfWid
  out[2] = pos.xz - f * halfLen - l * halfWid
  out[3] = pos.xz - f * halfLen + l * halfWid

def private project(pts : float2[4]; axis : float2; var lo, hi : float&)
  lo = 1.0e9
  hi = -1.0e9
  for i in range(4)
    let d = dot(pts[i], axis)
    lo = min(lo, d)
    hi = max(hi, d)

// Separating axis test of two hull rectangles in the ground plane.
def sim_boxes_overlap(a, b : float2[4]) : bool
  let axes = fixed_array<float2>(normalize(a[1] - a[0]), normalize(a[3] - a[0]), normalize(b[1] - b[0]), normalize(b[3] - b[0]))
  for axis in axes
    var aLo, aHi, bLo, bHi : float
    project(a, axis, aLo, aHi)
    project(b, axis, bLo, bHi)
    if aHi < bLo || bHi < aLo
      return false
  return true

// A hard object between the hull centre and one of its corners or end middles; `normal` gets the
// struck surface's normal.
def private hard_inside(pos : float3; yaw, halfLen, halfWid : float; eye : float3; var normal : float3&) : bool
  var pts : float2[4]
  corners(pos, yaw, halfLen, halfWid, pts)
  let f = float2(cos(yaw), sin(yaw))
  var kind = 0
  for i in range(6)
    let p = i < 4 ? pts[i] : pos.xz + f * (i == 4 ? halfLen : -halfLen)
    let to = float3(p.x, eye.y, p.y)
    let len = length(to - eye)
    if len > 0.05 && wto_sim_geo_ray(eye, (to - eye) / len, len, WTO_SIM_RAY_HARD, kind, normal) >= 0.0
      return true
  return false

// A move into a hard object, the way the game's physics resolves a scrape instead of stopping the
// hull dead: the same move slid along the struck surface (with or without the turn), the travel
// without the turn, or the turn with the hull nudged off the surface. The first free pose is
// written to pos and yaw; false when none is.
def private scrape(v : SimVehicle; move : float3; normal : float3; eye : float3; var pos : float3&; var yaw : float&) : bool
  var n = float3(normal.x, 0.0, normal.z)
  n = length(n) > 0.01 ? normalize(n) : float3(0.0)
  let into = min(0.0, dot(move, n))
  let slide = move - n * into + n * SIM_SCRAPE_PUSH_M
  var tryPos : float3[4]
  var tryYaw : float[4]
  tryPos[0] = v.pos + slide
  tryYaw[0] = yaw
  tryPos[1] = v.pos + slide
  tryYaw[1] = v.yaw
  tryPos[2] = v.pos + move
  tryYaw[2] = v.yaw
  tryPos[3] = v.pos + n * SIM_SCRAPE_PUSH_M
  tryYaw[3] = yaw
  var hit = float3(0.0)
  for i in range(4)
    if !hard_inside(tryPos[i], tryYaw[i], v.spec.halfLen, v.spec.halfWid, eye, hit)
      pos = tryPos[i]
      yaw = tryYaw[i]
      return true
  return false

// Another vehicle's hull that a pose overlaps and the current pose does not (or overlaps more):
// its index, else -1.
def private hits_vehicle(vs : array<SimVehicle>; vi : int; pos : float3; yaw : float) : int
  assume me = vs[vi]
  var mine : float2[4]
  var cur : float2[4]
  corners(pos, yaw, me.spec.halfLen, me.spec.halfWid, mine)
  corners(me.pos, me.yaw, me.spec.halfLen, me.spec.halfWid, cur)
  for j in range(length(vs))
    if j == vi || wto_xz_dist_sq(vs[j].pos, pos) > wto_sq(me.spec.halfLen + vs[j].spec.halfLen + 1.0)
      continue
    var other : float2[4]
    corners(vs[j].pos, vs[j].yaw, vs[j].spec.halfLen, vs[j].spec.halfWid, other)
    if !sim_boxes_overlap(mine, other)
      continue
    // Already touching: only moves that open the gap are allowed.
    if !sim_boxes_overlap(cur, other) || wto_xz_dist_sq(pos, vs[j].pos) < wto_xz_dist_sq(me.pos, vs[j].pos)
      return j
  return -1

// One step of vehicle `vi` under the driver's axes; returns -1 when it moved (scraping along a
// hard object counts), -2 when a hard object stopped it, else the index of the vehicle it ran into.
def sim_drive_step(var vs : array<SimVehicle>; vi : int; thr, str, brk, hand, dt : float) : int
  var speed = next_speed(vs[vi], thr, brk, hand, dt)
  let rate = next_yaw_rate(vs[vi], str, hand, speed)
  var yaw = wto_wrap_rad(vs[vi].yaw + rate * dt)
  let fwd = float3(cos(yaw), 0.0, sin(yaw))
  var pos = vs[vi].pos + fwd * (speed * dt)
  let eye = vs[vi].pos + float3(0.0, 1.0, 0.0)
  let hl = vs[vi].spec.halfLen
  let hw = vs[vi].spec.halfWid
  var normal = float3(0.0)
  let blockedHere = hard_inside(vs[vi].pos, vs[vi].yaw, hl, hw, eye, normal)
  var hard = !blockedHere && hard_inside(pos, yaw, hl, hw, eye, normal)
  if hard && scrape(vs[vi], fwd * (speed * dt), normal, eye, pos, yaw)
    hard = false
    speed *= SIM_SCRAPE_SPEED_KEEP
  let other = hard ? -1 : hits_vehicle(vs, vi, pos, yaw)
  if hard || other >= 0
    vs[vi].speed = 0.0
    vs[vi].yawRate = 0.0
    return hard ? -2 : other
  pos.y = vs[vi].pos.y
  vs[vi].pos = pos
  vs[vi].yaw = yaw
  vs[vi].speed = speed
  vs[vi].yawRate = rate
  sim_vehicle_settle(vs[vi])
  return -1
