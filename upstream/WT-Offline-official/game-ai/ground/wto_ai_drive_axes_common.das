// The ground AI's driver: throttle, steering, brake and hand brake that carry out the drive command
// (pivot turn, reverse, cruise or halt), slowed for traffic ahead or behind. The game hands the axes
// to the vehicle's physics (wto_ai_drive_common), the simulator to its own vehicle model.
options indenting = 2
options no_global_heap = true
module wto_ai_drive_axes_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_nav_types_common
require %appGame.wtoai.wto_ai_follow_common

// Forward speed and smoothed yaw rate of the hull, from its heading and velocity this frame.
[never_inline]
def public wto_drive_track_motion(now : float; fwd, velocity : float3; var st : WtoDriveState&)
  let curYaw = atan2(fwd.z, fwd.x)
  st.lastVFwd = dot(velocity, fwd)
  let age = now - st.prevYawAt
  st.omegaYawRad = (age > 1.0e-4 && age <= 0.25) ? lerp(clamp(wto_wrap_rad(curYaw - st.prevYaw) / age, -3.0, 3.0), st.omegaYawRad, 0.6) : 0.0
  st.prevYaw = curYaw
  st.prevYawAt = now

[never_inline]
def private wto_compute_pivot_axes(cmd : WtoDriveCmd const&; spec : WtoVehicleSpec const&;
                                   fwd, left : float3; vFwd, omega : float; faceFromThreat : bool;
                                   var outThr, outStr, outBrk : float&)
  let wish = wto_xz_normalize(cmd.desiredDir, fwd)
  let errRad = atan2(dot(wish, left), dot(wish, fwd))
  let turnSign = errRad >= 0.0 ? 1.0 : -1.0
  let pMode = wto_pivot_drive_mode(spec, cmd.frontClearM, cmd.rearClearM, cmd.speedMps <= 0.0)
  if spec.canPivot && pMode == WTO_DRIVE_PIVOT
    if abs(vFwd) > 0.45
      outThr = 0.0
      outBrk = 1.0
      outStr = 0.0
      return
    outThr = 0.0
    let response = errRad / (WTO_AI_NAV_PIVOT_ANGLE_DEG * WTO_DEG_TO_RAD)
    outStr = clamp(response - omega * 0.35, -1.0, 1.0) * WTO_AI_NAV_STEER_SIGN
    return
  if pMode == WTO_DRIVE_HALT
    outBrk = 1.0
    return
  let openFront = (cmd.frontClearM - spec.halfLen) >= 3.5
  let canRev = (cmd.rearClearM - spec.halfLen) >= 1.2 && spec.vMaxRev >= 1.0
  let mode = (canRev && (!openFront || faceFromThreat)) ? WTO_DRIVE_REVERSE : pMode
  if mode == WTO_DRIVE_CRUISE
    if vFwd < -0.20 || vFwd > 1.8
      outBrk = 1.0
    else
      outThr = abs(vFwd) > 1.5 ? 0.0 : 0.55
      outBrk = vFwd > 1.55 ? 0.45 : 0.0
    outStr = vFwd > 0.25 ? (turnSign * WTO_AI_NAV_STEER_SIGN) : 0.0
    return
  if vFwd > 0.20 || vFwd < -1.8
    outBrk = 1.0
  else
    outThr = abs(vFwd) > 1.5 ? 0.0 : -0.65
    outBrk = vFwd < -1.55 ? 0.45 : 0.0
  outStr = vFwd < -0.25 ? (-turnSign * WTO_AI_NAV_STEER_SIGN) : 0.0

[never_inline]
def private wto_compute_reverse_axes(cmd : WtoDriveCmd const&; spec : WtoVehicleSpec const&;
                                     fwd, left : float3; vFwd, omega : float;
                                     var outThr, outStr, outBrk, outHand : float&)
  let rearGap = cmd.rearClearM - spec.halfLen
  if rearGap < 0.55
    outThr = 0.0
    outBrk = 1.0
    outHand = 1.0
    return
  if vFwd > 0.30
    outThr = -1.0
    outBrk = 1.0
    return
  let rear = -fwd
  let wishRear = wto_xz_normalize(cmd.desiredDir, rear)
  // Coordinate-free signed rear angle: >0 means desired rear travel lies toward hull LEFT (+Z).
  let rearErr = atan2(dot(wishRear, left), dot(wishRear, rear))
  outStr = clamp(rearErr * 1.45 + omega * 0.28, -1.0, 1.0) * WTO_AI_NAV_STEER_SIGN
  let clearanceCap = sqrt(max(0.0, (rearGap - 0.45) * 2.2))
  let vTarget = min(cmd.speedMps, min(spec.vMaxRev, clearanceCap))
  let response = (vTarget + vFwd) / WTO_AI_NAV_MOVING_FIRE_SPEED_RAMP_MPS
  outThr = -clamp(response, 0.0, 1.0)
  outBrk = clamp(-response, 0.0, 1.0)

[never_inline]
def private wto_compute_cruise_axes(cmd : WtoDriveCmd const&; spec : WtoVehicleSpec const&;
                                    fwd, left : float3; speedMps, omega : float; firingOnMove : bool;
                                    var outThr, outStr, outBrk : float&)
  let wish = wto_xz_normalize(cmd.desiredDir, fwd)
  let yawErr = atan2(dot(wish, left), dot(wish, fwd))
  outStr = clamp(yawErr * 1.38 - omega * 0.28, -1.0, 1.0) * WTO_AI_NAV_STEER_SIGN
  let absErr = abs(yawErr)
  var vLimit = min(cmd.speedMps, spec.vMaxFwd)
  if absErr > 0.22
    let radiusEst = max(4.0, 14.0 / max(0.25, absErr))
    vLimit = min(vLimit, sqrt(WTO_AI_PF_CORNER_LAT_ACCEL * radiusEst))
  let vErr = vLimit - speedMps
  if firingOnMove
    let response = vErr / WTO_AI_NAV_MOVING_FIRE_SPEED_RAMP_MPS
    outThr = clamp(response, 0.0, 1.0)
    outBrk = clamp(-response, 0.0, 1.0)
    return
  if vErr < 0.0
    outThr = 0.0
    outBrk = clamp(-vErr / WTO_AI_NAV_MOVING_FIRE_SPEED_RAMP_MPS, 0.0, 1.0)
  elif vErr >= 0.6
    outThr = 1.0
  else
    outThr = clamp(0.45 + vErr * 0.45, 0.15, 1.0)

// Keep the physical brake active even while a pivot or unstick has requested throttle.
def private wto_drive_traffic_brake(vFwd : float; nav : WtoNavState const&; var thr, brk : float&)
  if (thr > 0.0 && nav.frontTrafficSpeedCap <= 0.05) || (thr < 0.0 && nav.rearTrafficSpeedCap <= 0.05)
    thr = 0.0
    brk = 1.0
  let excess = max(vFwd - nav.frontTrafficSpeedCap, -vFwd - nav.rearTrafficSpeedCap)
  if excess > 0.0
    if thr * vFwd > 0.0
      thr = 0.0
    brk = max(brk, clamp(excess / WTO_AI_NAV_MOVING_FIRE_SPEED_RAMP_MPS, 0.0, 1.0))

[never_inline]
def public wto_drive_axes(fwd, velocity : float3; var slot : WtoBotSlot&; var thr, str, brk, hand : float&)
  assume st = slot.drive
  assume cmd = slot.driveCmd
  let vFwd = st.lastVFwd
  let left = float3(-fwd.z, 0.0, fwd.x)
  thr = 0.0
  str = 0.0
  brk = 0.0
  hand = 0.0
  if cmd.mode == WTO_DRIVE_PIVOT
    wto_compute_pivot_axes(cmd, slot.spec, fwd, left, vFwd, st.omegaYawRad, slot.tactics.faceFromThreat, thr, str, brk)
  elif cmd.mode == WTO_DRIVE_HALT || cmd.speedMps <= 0.05
    thr = abs(vFwd) > 0.35 ? (vFwd > 0.0 ? -1.0 : 1.0) : 0.0
    brk = 1.0
    hand = abs(vFwd) > 0.35 ? 0.0 : 1.0
  elif cmd.mode == WTO_DRIVE_REVERSE
    wto_compute_reverse_axes(cmd, slot.spec, fwd, left, vFwd, st.omegaYawRad, thr, str, brk, hand)
  else
    let firingOnMove = slot.tactics.state == WTO_STATE_RUN_AND_GUN
    let speed = firingOnMove ? length(velocity) : vFwd
    wto_compute_cruise_axes(cmd, slot.spec, fwd, left, speed, st.omegaYawRad, firingOnMove, thr, str, brk)
  wto_drive_traffic_brake(vFwd, slot.nav, thr, brk)
  st.prevThr = thr
  st.prevStr = str
