// Pure-pursuit path following on a bot's corridor: where the bot is along it, the lookahead point
// it steers at, how fast it may go so it slows down before sharp corners and its destination
// instead of braking at the wall, and whether it drives forwards or backwards along it.
options indenting = 2
options no_global_heap = true
module wto_ai_follow_common shared

require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_nav_types_common
require %appGame.wtoai.wto_ai_polyline_common

// Drive mode for turning in place or getting out: pivot when both ends have room, cruise when
// the front is open, reverse when rear bumper has room, cruise on tight front gap, halt otherwise.
def public wto_pivot_drive_mode(spec : WtoVehicleSpec const&; frontClearM, rearClearM : float; preferNeutral : bool) : int
  let frontGap = frontClearM - spec.halfLen
  let rearGap = rearClearM - spec.halfLen
  let openFront = frontGap >= 3.5
  let neutralTurn = spec.canPivot && frontGap >= 1.2 && rearGap >= 1.0
  if neutralTurn && (preferNeutral || !openFront)
    return WTO_DRIVE_PIVOT
  if openFront
    return WTO_DRIVE_CRUISE
  if rearGap >= 1.2 && spec.vMaxRev >= 1.0
    return WTO_DRIVE_REVERSE
  return frontGap >= 1.4 ? WTO_DRIVE_CRUISE : WTO_DRIVE_HALT

def public wto_follow_is_precise(slot : WtoBotSlot const&) : bool
  return slot.nav.preciseArrival || slot.order.preciseStance || slot.tactics.state == WTO_STATE_PEEK_OUT

def public wto_follow_arrive_radius(spec : WtoVehicleSpec const&; precise : bool) : float
  return precise ? WTO_AI_BHV_STANCE_ARRIVE_M : max(WTO_AI_PF_ARRIVE_RADIUS_M, spec.isTracked ? 3.5 : 5.2)

[never_inline]
def public wto_drive_cmd_set(var cmd : WtoDriveCmd&; mode : int; targetPos, desiredDir : float3;
                             speedMps, frontClr, rearClr : float)
  cmd.valid = true
  cmd.mode = mode
  cmd.targetPos = targetPos
  cmd.desiredDir = desiredDir
  cmd.speedMps = speedMps
  cmd.frontClearM = frontClr
  cmd.rearClearM = rearClr

[never_inline]
def public wto_nav_halt(myPos, hullFwd : float3; var slot : WtoBotSlot&)
  slot.nav.stuckCheckAt = -100.0
  slot.nav.orbitCheckAt = -100.0
  slot.nav.stuckOrigin = myPos
  wto_drive_cmd_set(slot.driveCmd, WTO_DRIVE_HALT, myPos, hullFwd, 0.0, slot.nav.frontClearM, slot.nav.rearClearM)
  slot.nav.bumperBlockedSince = -100.0

// Standing for a shot or in cover: neutral-pivot in place, or tight clutch-turn toward threat / gun arc.
[never_inline]
def public wto_nav_stand(myPos, hullFwd : float3; var slot : WtoBotSlot&)
  assume tac = slot.tactics
  slot.nav.orbitCheckAt = -100.0
  if tac.state == WTO_STATE_SHORT_HALT && !tac.faceForGun
    wto_nav_halt(myPos, hullFwd, slot)
    return
  let limit = tac.faceForGun ? WTO_AI_FC_BASE_ALIGN_DEG : WTO_AI_BHV_FACE_TOL_DEG
  let errorDeg = acos(clamp(dot(tac.faceDir, hullFwd), -1.0, 1.0)) * WTO_RAD_TO_DEG
  let pMode = wto_pivot_drive_mode(slot.spec, slot.nav.frontClearM, slot.nav.rearClearM, true)
  let needArc = tac.faceForGun && !slot.fire.mountCanAim
  let turning = slot.driveCmd.valid && slot.driveCmd.mode == WTO_DRIVE_PIVOT
  let clutchLim = turning ? limit : max(limit, 28.0)
  let canClutch = ((slot.nav.rearClearM - slot.spec.halfLen) >= 1.2 && slot.spec.vMaxRev >= 1.0) || (slot.nav.frontClearM - slot.spec.halfLen) >= 1.4
  if tac.faceActive && errorDeg > limit && (pMode == WTO_DRIVE_PIVOT || (((tac.faceFromThreat && errorDeg > clutchLim) || needArc) && canClutch))
    slot.nav.stuckCheckAt = -100.0
    wto_drive_cmd_set(slot.driveCmd, WTO_DRIVE_PIVOT, myPos, tac.faceDir, 0.0, slot.nav.frontClearM, slot.nav.rearClearM)
    return
  wto_nav_halt(myPos, hullFwd, slot)

// Drive mode for travelling along `dir` (decision layer design, 7.3). Forward: cruise, or pivot
// for a sharp turn. Reverse route following: the rear leads along `dir` and the front stays
// toward the threat; for a sharp turn the hull first pivots until its rear points along `dir`.
def public wto_follow_drive_mode(dir, hullFwd : float3; reverse : bool; var outDir : float3&) : int
  let lead = reverse ? -hullFwd : hullFwd
  let turnDeg = acos(clamp(dot(dir, lead), -1.0, 1.0)) * WTO_RAD_TO_DEG
  outDir = dir
  if turnDeg >= WTO_AI_NAV_PIVOT_ANGLE_DEG
    if reverse
      outDir = -dir
    return WTO_DRIVE_PIVOT
  return reverse ? WTO_DRIVE_REVERSE : WTO_DRIVE_CRUISE

// Moves the bot's place on its corridor forward and records its XZ distance from the corridor.
[never_inline]
def public wto_follow_track(myPos : float3; var rt : WtoRouteState&)
  var seg = 0
  var t = 0.0
  rt.offTrackM = wto_poly_track(rt.corridor, rt.corridorLen, rt.segIdx, myPos, seg, t)
  rt.segIdx = seg
  rt.segT = t

// Lookahead distance: grows with speed, wheeled vehicles look further (wider turns).
[never_inline]
def public wto_follow_lookahead(spec : WtoVehicleSpec const&; speedMps : float) : float
  let lookMin = spec.isTracked ? WTO_AI_PF_TRACKED_LOOK_MIN_M : WTO_AI_PF_WHEELED_LOOK_MIN_M
  let lookMax = spec.isTracked ? WTO_AI_PF_TRACKED_LOOK_MAX_M : WTO_AI_PF_WHEELED_LOOK_MAX_M
  return clamp(abs(speedMps) * WTO_AI_PF_LOOKAHEAD_SEC, lookMin, max(lookMin, lookMax))

[never_inline]
def public wto_follow_target(rt : WtoRouteState const&; lookM : float) : float3
  return wto_poly_walk(rt.corridor, rt.corridorLen, rt.segIdx, rt.segT, lookM)

// A bend, or the end of the route, is within the distance the hull is willing to reverse.
[never_inline]
def public wto_follow_near_turn(rt : WtoRouteState const&; myPos : float3; limitM : float) : bool
  let corner = clamp(rt.segIdx + 1, 1, rt.corridorLen - 1)
  var dist = sqrt(wto_xz_dist_sq(myPos, rt.corridor[corner]))
  let bendDot = cos(WTO_AI_PF_CORNER_ANGLE_DEG * WTO_DEG_TO_RAD)
  for i in range(corner, rt.corridorLen - 1)
    if dist > limitM
      return false
    let into = wto_xz_normalize(rt.corridor[i] - rt.corridor[i - 1], float3(1.0, 0.0, 0.0))
    let out = wto_xz_normalize(rt.corridor[i + 1] - rt.corridor[i], into)
    if dot(into, out) <= bendDot
      return true
    dist += sqrt(wto_xz_dist_sq(rt.corridor[i], rt.corridor[i + 1]))
  return !rt.truncated && dist <= limitM

// Highest speed at `distToB` metres before corner b (a -> b -> c) that still allows turning it.
[never_inline]
def private wto_follow_corner_cap(a, b, c : float3; distToB, lookM, halfLen : float) : float
  let inDir = wto_xz_normalize(b - a, float3(1.0, 0.0, 0.0))
  let outDir = wto_xz_normalize(c - b, inDir)
  let turnRad = acos(clamp(dot(inDir, outDir), -1.0, 1.0))
  if turnRad * WTO_RAD_TO_DEG < WTO_AI_PF_CORNER_ANGLE_DEG
    return 99.0
  let legs = min(sqrt(wto_xz_dist_sq(a, b)), sqrt(wto_xz_dist_sq(b, c)))
  let cut = max(1.0, min(lookM * 0.5, legs * 0.5))
  let radius = max(2.5, cut / max(0.05, tan(turnRad * 0.5)))
  let vCorner = sqrt(WTO_AI_PF_CORNER_LAT_ACCEL * radius)
  return sqrt(vCorner * vCorner + 2.0 * WTO_AI_PF_BRAKE_DECEL * max(0.0, distToB - halfLen))

// Speed allowed by the next two corners and, when the corridor ends at the destination, by it.
[never_inline]
def public wto_follow_speed_cap(rt : WtoRouteState const&; spec : WtoVehicleSpec const&; lookM : float;
                                precise : bool = false) : float
  if rt.corridorLen < 2
    return 99.0
  let s = clamp(rt.segIdx, 0, rt.corridorLen - 2)
  let here = lerp(rt.corridor[s], rt.corridor[s + 1], rt.segT)
  var dist = sqrt(wto_xz_dist_sq(here, rt.corridor[s + 1]))
  var cap = 99.0
  for j in range(2)
    let b = s + 1 + j
    if b >= rt.corridorLen - 1
      break
    cap = min(cap, wto_follow_corner_cap(rt.corridor[b - 1], rt.corridor[b], rt.corridor[b + 1], dist, lookM, spec.halfLen))
    dist += sqrt(wto_xz_dist_sq(rt.corridor[b], rt.corridor[b + 1]))
  if rt.truncated || s < rt.corridorLen - 4
    return cap
  var remaining = sqrt(wto_xz_dist_sq(here, rt.corridor[s + 1]))
  for k in range(s + 1, rt.corridorLen - 1)
    remaining += sqrt(wto_xz_dist_sq(rt.corridor[k], rt.corridor[k + 1]))
  let arriveRad = wto_follow_arrive_radius(spec, precise)
  let arrive = sqrt(2.0 * WTO_AI_PF_BRAKE_DECEL * max(0.0, remaining - arriveRad))
  if precise
    let ramp = remaining <= 12.0 ? (0.8 + 4.4 * clamp((remaining - arriveRad) / max(1.0, 12.0 - arriveRad), 0.0, 1.0)) : arrive
    return min(cap, max(0.8, min(arrive, ramp)))
  return min(cap, max(WTO_AI_PF_ARRIVE_MIN_MPS, arrive))

// True when the corridor ends at the destination and the bot is within the arrival radius of it.
[never_inline]
def public wto_follow_arrived(rt : WtoRouteState const&; myPos : float3; radiusM : float = WTO_AI_PF_ARRIVE_RADIUS_M) : bool
  if rt.corridorLen <= 0 || rt.truncated
    return false
  let rSq = wto_sq(radiusM)
  return wto_xz_dist_sq(myPos, rt.corridor[rt.corridorLen - 1]) <= rSq || wto_xz_dist_sq(myPos, rt.goal) <= rSq
