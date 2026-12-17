// Hull facing and the direction of travel along a navigation corridor.
options indenting = 2
options no_global_heap = true
module wto_ai_facing_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_nav_types_common
require %appGame.wtoai.wto_ai_follow_common

def private wto_face_bound(spec : WtoVehicleSpec const&) : bool
  return spec.role != WTO_ROLE_SPAA

def private wto_face_rotate(dir : float3; rad : float) : float3
  return float3(dir.x * cos(rad) - dir.z * sin(rad), 0.0, dir.x * sin(rad) + dir.z * cos(rad))

// `toThreat` turned by hullAngleDeg toward whichever side is nearer the current hull heading.
def private wto_face_angled(spec : WtoVehicleSpec const&; toThreat, hullFwd : float3) : float3
  if !spec.isTracked || spec.role == WTO_ROLE_LIGHT
    return toThreat
  let rad = WTO_AI_BHV_HULL_ANGLE_DEG * WTO_DEG_TO_RAD
  let a = wto_face_rotate(toThreat, rad)
  let b = wto_face_rotate(toThreat, -rad)
  return dot(a, hullFwd) >= dot(b, hullFwd) ? a : b

// The direction to face: the focus (revision plan 4.1) above behavior.faceMinDanger, pulled toward
// the other threats on its side by their danger (the focus counts double), else the engaged
// target while remembered. `realThreat` distinguishes enemy threats from passive post watchDirs.
[never_inline]
def private wto_face_threat_dir(now : float; myPos, hullFwd : float3; slot : WtoBotSlot const&;
                                var outDir : float3&; var realThreat : bool&) : bool
  realThreat = false
  assume f = slot.focus
  if !!f.eid && (f.visible || f.danger >= WTO_AI_BHV_FACE_MIN_DANGER)
    let toFocus = wto_xz_normalize(f.pos - myPos, hullFwd)
    var sum = toFocus * (2.0 * max(0.1, f.danger))
    for i in range(slot.threat.count)
      assume e = slot.threat.entries[i]
      let toE = wto_xz_normalize(e.pos - myPos, toFocus)
      if e.eid != f.eid && dot(toE, toFocus) > 0.0
        sum += toE * e.danger
    outDir = wto_xz_normalize(sum, toFocus)
    realThreat = true
    return true
  assume p = slot.perceive
  if !!p.targetEid && !p.targetIsAir && (now - p.lastSeenAt) <= WTO_AI_TACTICS_MEMORY_TTL_SEC
    outDir = wto_xz_normalize(p.knownPos - myPos, hullFwd)
    realThreat = true
    return true
  if now < p.cueUntil && p.cueDist <= WTO_AI_BHV_UNSEEN_RANGE_M
    outDir = wto_xz_normalize(p.cuePos - myPos, hullFwd)
    realThreat = true
    return true
  if slot.order.valid && slot.order.hasWatchDir && wto_xz_dist_sq(myPos, slot.order.goalPos) <= 900.0
    outDir = wto_xz_normalize(slot.order.watchDir, hullFwd)
    return true
  return false

// The turret can request a turn for a visible target that is outside the mount traverse.
def public wto_face_has_request(slot : WtoBotSlot const&) : bool
  let target = slot.fire.hullAimTarget
  if !target || !slot.perceive.hasClearLos || target != slot.perceive.targetEid || slot.tactics.immobilized
    return false
  return wto_pivot_drive_mode(slot.spec, slot.nav.frontClearM, slot.nav.rearClearM, true) != WTO_DRIVE_HALT

[never_inline]
def public wto_face_update(now : float; myPos, hullFwd : float3; var slot : WtoBotSlot&)
  assume tac = slot.tactics
  tac.faceActive = false
  tac.faceFromThreat = false
  tac.faceForGun = false
  var threatDir = hullFwd
  var realThreat = false
  if !wto_face_bound(slot.spec) || !wto_face_threat_dir(now, myPos, hullFwd, slot, threatDir, realThreat)
    return
  tac.faceThreatDir = threatDir
  tac.faceDir = realThreat ? wto_face_angled(slot.spec, tac.faceThreatDir, hullFwd) : threatDir
  tac.faceActive = true
  tac.faceFromThreat = realThreat

// A standing action can keep the hull facing its gun's target; fixed mounts out of arc always turn.
[never_inline]
def public wto_face_accept_gun(hullFwd : float3; var slot : WtoBotSlot&)
  assume tac = slot.tactics
  if !wto_face_has_request(slot)
    return
  let wanted = wto_xz_normalize(slot.fire.hullAimDir, hullFwd)
  let allowedAngle = min(90.0, WTO_AI_BHV_HULL_ANGLE_DEG + WTO_AI_BHV_FACE_TOL_DEG)
  if slot.fire.mountCanAim && tac.faceFromThreat && dot(wanted, tac.faceThreatDir) < cos(allowedAngle * WTO_DEG_TO_RAD)
    return
  tac.faceDir = wanted
  tac.faceActive = true
  tac.faceForGun = true

// True when advancing far from goal past a distant threat with no recent damage: unlock street crossing.
def private wto_face_transit_unlock(now : float; myPos : float3; slot : WtoBotSlot const&) : bool
  assume tac = slot.tactics
  if tac.behavior != WTO_BHV_ADVANCE || tac.state != WTO_STATE_MARCH || !slot.order.valid
    return false
  if wto_xz_dist_sq(myPos, slot.order.goalPos) <= wto_sq(WTO_AI_BHV_TRANSIT_MIN_GOAL_M)
    return false
  let noRecentHit = now >= 0.0 ? ((now - slot.perceive.lastDamagedAt) > 6.0) : (slot.perceive.lastDamagedAt < -50.0)
  if !noRecentHit
    return false
  let minSafeSq = wto_sq(max(300.0, slot.spec.snapRangeM * 1.15))
  assume f = slot.focus
  if !!f.eid && (f.visible || f.danger >= WTO_AI_BHV_FACE_MIN_DANGER)
    return wto_xz_dist_sq(myPos, f.pos) > minSafeSq
  assume p = slot.perceive
  if !!p.targetEid && !p.targetIsAir && (now < 0.0 || (now - p.lastSeenAt) <= WTO_AI_TACTICS_MEMORY_TTL_SEC)
    return wto_xz_dist_sq(myPos, p.knownPos) > minSafeSq
  if now >= 0.0 && now < p.cueUntil && p.cueDist <= WTO_AI_BHV_UNSEEN_RANGE_M
    return wto_sq(p.cueDist) > minSafeSq
  return true

// True when moving along `dir` preserves frontal or sidescrape armor toward the tracked threat;
// sets `reverse` when backing along `dir` is required and rear bumper + traffic have room.
[never_inline]
def public wto_face_allow_move(myPos, hullFwd, dir : float3; slot : WtoBotSlot const&; var reverse : bool&) : bool
  assume tac = slot.tactics
  if !tac.faceFromThreat || tac.state == WTO_STATE_DISABLED
    return true
  if wto_face_transit_unlock(slot.lastSeenAt, myPos, slot)
    reverse = false
    return true
  let frontCos = cos(WTO_AI_BHV_FRONTAL_CONE_DEG * WTO_DEG_TO_RAD)
  let scrapeCos = cos(WTO_AI_BHV_SIDESCRAPE_MAX_DEG * WTO_DEG_TO_RAD)
  let tDot = dot(dir, tac.faceThreatDir)
  let canRev = (slot.nav.rearClearM - slot.spec.halfLen) >= 1.0 && slot.nav.rearTrafficSpeedCap >= 0.55 && slot.spec.vMaxRev >= 1.0
  let shortStep = ((tac.state == WTO_STATE_PEEK_OUT || tac.state == WTO_STATE_RETREAT_COVER || slot.nav.preciseArrival) &&
    wto_xz_dist_sq(myPos, tac.moveGoal) <= 324.0)
  if shortStep
    if tDot >= -0.25 && (dot(hullFwd, tac.faceThreatDir) >= scrapeCos * 0.7 || tDot >= scrapeCos)
      reverse = false
      return true
    if tDot < -0.25 && canRev
      reverse = true
      return true
    return false
  if abs(tDot) < frontCos
    return false
  if tDot <= -frontCos
    if !canRev
      return false
    reverse = true
  else
    reverse = false
  return true

def public wto_face_allow_pivot(myPos, cmdDir : float3; slot : WtoBotSlot const&) : bool
  assume tac = slot.tactics
  if !tac.faceFromThreat || wto_face_transit_unlock(slot.lastSeenAt, myPos, slot)
    return true
  let shortStep = ((tac.state == WTO_STATE_PEEK_OUT || tac.state == WTO_STATE_RETREAT_COVER || slot.nav.preciseArrival) &&
    wto_xz_dist_sq(myPos, tac.moveGoal) <= 324.0)
  let minCos = shortStep ? -0.25 : cos(WTO_AI_BHV_FRONTAL_CONE_DEG * WTO_DEG_TO_RAD)
  return dot(cmdDir, tac.faceThreatDir) >= minCos

def public wto_face_side_exposed(slot : WtoBotSlot const&) : bool
  assume tac = slot.tactics
  if !tac.faceFromThreat
    return false
  let travel = wto_xz_normalize(slot.nav.steerDir, tac.faceThreatDir)
  let tDot = dot(travel, tac.faceThreatDir)
  if tac.state == WTO_STATE_PEEK_OUT || tac.state == WTO_STATE_RETREAT_COVER || slot.nav.preciseArrival
    let scrapeCos = cos(WTO_AI_BHV_SIDESCRAPE_MAX_DEG * WTO_DEG_TO_RAD)
    return tDot < -0.25 ? !tac.reverseTravel : (tDot < scrapeCos * 0.45)
  let frontCos = cos(WTO_AI_BHV_FRONTAL_CONE_DEG * WTO_DEG_TO_RAD)
  return abs(tDot) < min(frontCos, cos(WTO_AI_BHV_SIDESCRAPE_MAX_DEG * WTO_DEG_TO_RAD))

// Choose steering direction after tracking the active corridor and before updating traffic.
// Retreating to cover backs in when rear bumper has clearance so the hull stays toward threat.
[never_inline]
def public wto_face_reverse_update(now : float; myPos, hullFwd : float3; var slot : WtoBotSlot&)
  assume tac = slot.tactics
  assume rt = slot.route
  let rearGapM = slot.nav.rearClearM - slot.spec.halfLen
  let able = slot.spec.vMaxRev >= 1.0 && rearGapM >= 1.0 && slot.nav.rearTrafficSpeedCap >= 0.55 && !tac.immobilized
  if tac.state == WTO_STATE_RETREAT_COVER && tac.retreatReverse
    tac.reverseTravel = able
    tac.reverseSince = now
    return
  if tac.state == WTO_STATE_PEEK_OUT
    tac.reverseTravel = false
    return
  let unlock = wto_face_transit_unlock(now, myPos, slot)
  let moving = tac.behavior == WTO_BHV_ADVANCE || tac.behavior == WTO_BHV_ENGAGE || tac.behavior == WTO_BHV_COVER || tac.behavior == WTO_BHV_WITHDRAW
  var want = !unlock && moving && able && tac.faceFromThreat && rt.corridorLen >= 2
  if want
    let shortStep = (tac.state == WTO_STATE_RETREAT_COVER || slot.nav.preciseArrival) && wto_xz_dist_sq(myPos, tac.moveGoal) <= 324.0
    let longOk = shortStep || (slot.spec.vMaxRev >= WTO_AI_BHV_REVERSE_MIN_MPS && wto_follow_near_turn(rt, myPos, WTO_AI_BHV_REVERSE_MAX_TURN_M))
    let seg = clamp(rt.segIdx, 0, rt.corridorLen - 2)
    let travel = wto_xz_normalize(rt.corridor[seg + 1] - rt.corridor[seg], hullFwd)
    let limCos = shortStep ? -0.25 : -cos(WTO_AI_BHV_FRONTAL_CONE_DEG * WTO_DEG_TO_RAD)
    want = longOk && dot(travel, tac.faceThreatDir) <= limCos
  if want == tac.reverseTravel
    return
  if able && !unlock && (now - tac.reverseSince) < WTO_AI_BHV_REVERSE_HOLD_SEC
    return
  tac.reverseTravel = want
  tac.reverseSince = now
  if WTO_AI_DIAG_TELEMETRY
    print("WTO_AI|REVERSE_TRAVEL|t={now}|eid={uint(slot.eid)}|on={want}\n")
