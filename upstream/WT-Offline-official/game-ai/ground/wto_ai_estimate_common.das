// Own-sight target velocity estimator, bounded 2-5 s last-seen exit watch, and
// once-per-opportunity bounded aiming bias (never reads true target velocity).
options indenting = 2
options no_global_heap = true
module wto_ai_estimate_common shared

require ecs
require math
require Ballistics
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common

[never_inline]
def private wto_est_hash(seed : uint) : uint
  var x = seed ^ 0x9e3779b9u
  x = (x ^ (x >> 16u)) * 0x85ebca6bu
  x = (x ^ (x >> 13u)) * 0xc2b2ae35u
  return x ^ (x >> 16u)

[never_inline]
def private wto_est_rand01(seed : uint) : float
  return float(wto_est_hash(seed) & 0xffffu) / 65535.0

[never_inline]
def public wto_est_reset_samples(var p : WtoPerceiveState&)
  p.sampleCount = 0
  p.sampleHead = 0
  p.estVel = float3(0.0, 0.0, 0.0)
  p.velQuality = 0.0
  p.oppSeeded = false

[never_inline]
def public wto_est_push_visual_sample(now : float; tgtEid : EntityId; tgtPos : float3;
                                      var p : WtoPerceiveState&)
  if p.sampleTargetEid != tgtEid
    p.sampleTargetEid = tgtEid
    wto_est_reset_samples(p)
  if p.sampleCount > 0
    let lastIdx = (p.sampleHead + WTO_MAX_VEL_SAMPLES - 1) % WTO_MAX_VEL_SAMPLES
    if (now - p.sampleAt[lastIdx]) < 0.05
      return
  let dst = p.sampleHead
  p.samplePos[dst] = tgtPos
  p.sampleAt[dst] = now
  p.sampleHead = (dst + 1) % WTO_MAX_VEL_SAMPLES
  p.sampleCount = min(p.sampleCount + 1, WTO_MAX_VEL_SAMPLES)

  // Find oldest still-fresh sample (<= 1.8 s old) to compute smoothed observed velocity.
  var oldIdx = dst
  var oldestAt = now
  for k in range(p.sampleCount)
    let idx = (dst + WTO_MAX_VEL_SAMPLES - k) % WTO_MAX_VEL_SAMPLES
    let t = p.sampleAt[idx]
    if (now - t) <= 1.8 && t < oldestAt
      oldestAt = t
      oldIdx = idx
  let span = now - oldestAt
  if span < WTO_AI_EST_MIN_SPAN_SEC
    p.estVel = float3(0.0, 0.0, 0.0)
    p.velQuality = 0.0
    return
  var vRaw = (tgtPos - p.samplePos[oldIdx]) / span
  let rawSpd = length(vRaw)
  if rawSpd > 34.0
    vRaw = vRaw * (34.0 / rawSpd)
  let vDiff = length(vRaw - p.estVel)
  if p.velQuality > 0.25 && vDiff > WTO_AI_EST_JUMP_RESET_MPS
    p.oppSeeded = false
    p.estVel = lerp(p.estVel, vRaw, 0.58)
    p.velQuality *= 0.35
    return
  p.estVel = p.velQuality <= 0.01 ? vRaw : lerp(p.estVel, vRaw, 0.38)
  let spanQ = clamp((span - WTO_AI_EST_MIN_SPAN_SEC) / max(0.1, WTO_AI_EST_STABLE_SPAN_SEC - WTO_AI_EST_MIN_SPAN_SEC), 0.0, 1.0)
  let steadyQ = clamp(1.0 - vDiff * 0.07, 0.35, 1.0)
  p.velQuality = spanQ * steadyQ

[never_inline]
def public wto_est_on_los_lost(now : float; selfEid : EntityId; var p : WtoPerceiveState&)
  wto_est_reset_samples(p)
  if !p.wasEngaging
    return
  p.wasEngaging = false
  if !p.targetEid || p.targetIsAir
    return
  p.watchPos = length_sq(p.visibleAimPt) > 1.0 ? p.visibleAimPt : (p.knownPos + float3(0.0, 1.4, 0.0))
  let seed = uint(selfEid) ^ (uint(p.targetEid) * 2654435761u) ^ uint(max(0.0, now * 100.0))
  let frac = wto_est_rand01(seed)
  let dur = lerp(WTO_AI_EST_WATCH_MIN_SEC, WTO_AI_EST_WATCH_MAX_SEC, frac)
  p.watchUntil = now + dur
  if WTO_AI_DIAG_TELEMETRY
    print("WTO_AI|WATCH|eid={uint(selfEid)}|tgt={uint(p.targetEid)}|dur={dur}\n")

// The same estimated target motion is used to lead and to validate the real barrel shot.
def public wto_est_target_vel(p : WtoPerceiveState const&) : float3
  let scale = p.sampleCount >= 2 ? clamp(0.35 + 0.65 * p.velQuality, 0.0, 1.0) : 0.0
  return p.estVel * scale

def public wto_shot_drag(dragCx, massKg, caliberM : float) : float
  let area = 0.25 * WTO_PI * caliberM * caliberM
  return 0.5 * 1.225 * dragCx * area / max(0.1, massKg)

def public wto_is_guided_missile_shot(spec : WtoVehicleSpec const&; dragCx : float) : bool
  return spec.isGuidedAtgm && !spec.isAutocannon && (dragCx <= 0.01 || spec.isPureLauncher)

def public wto_spec_range_err(spec : WtoVehicleSpec const&) : float
  if spec.hasLaserRf
    return WTO_AI_FC_RANGE_ERR_LASER_RF
  if spec.hasOpticalRf
    return WTO_AI_FC_RANGE_ERR_OPTICAL_RF
  return WTO_AI_FC_RANGE_ERR_NO_RF

def public wto_est_avg_speed(speedMps, drag, dist : float) : float
  let dragDist = min(drag * dist, 60.0)
  if dragDist <= 1.0e-4
    return max(120.0, speedMps)
  return max(120.0, speedMps * (dragDist / (exp(dragDist) - 1.0)))

def public wto_shell_eff_speed(spec : WtoVehicleSpec const&; speedMps, dragCx, massKg, caliberM, dist : float) : float
  let guided = spec.isGuidedAtgm && !spec.isAutocannon && dragCx <= 0.01
  let drag = guided ? 0.0 : wto_shot_drag(dragCx, massKg, caliberM)
  return wto_est_avg_speed(speedMps, drag, dist)

[never_inline]
def public wto_finalize_best_shell(var spec : WtoVehicleSpec&)
  spec.bestShellSpeedMps = spec.muzzleSpeedMps
  spec.bestShellDragCx = spec.shellDragCx
  var bestIdx = -1
  var bestApfsds = false
  var bestPen = -1.0
  var bestSpd = -1.0
  for i in range(spec.shellCount)
    assume s = spec.shells[i]
    spec.hasApfsds = spec.hasApfsds || s.isApfsds
    if !s.isAntiArmor
      continue
    let betterTier = s.isApfsds && !bestApfsds
    let sameTier = s.isApfsds == bestApfsds
    if bestIdx < 0 || betterTier || (sameTier && (s.penMm > bestPen + 0.5 || (abs(s.penMm - bestPen) <= 0.5 && s.speedMps > bestSpd)))
      bestIdx = i
      bestApfsds = s.isApfsds
      bestPen = s.penMm
      bestSpd = s.speedMps
  if bestIdx >= 0
    spec.bestShellSpeedMps = spec.shells[bestIdx].speedMps
    spec.bestShellDragCx = spec.shells[bestIdx].dragCx
    if spec.bestShellSpeedMps > spec.muzzleSpeedMps
      spec.muzzleSpeedMps = spec.bestShellSpeedMps
      spec.shellDragCx = spec.bestShellDragCx

[never_inline]
def public wto_calc_spec_ranges(var spec : WtoVehicleSpec&)
  let epsD = wto_spec_range_err(spec)
  let baseRad = max(1.0e-4, sqrt(wto_sq(spec.gunSpreadDeg) + wto_sq(WTO_AI_FC_AIM_ERROR_DEG)) * WTO_DEG_TO_RAD)
  let rSpread = 1.05 / baseRad
  let vRef = max(200.0, spec.bestShellSpeedMps * 0.90)
  let rDrop = (spec.isGuidedAtgm && !spec.isAutocannon) ? spec.maxWeaponRangeM : (vRef * sqrt(1.05 / max(1.0e-4, 9.81 * epsD)))
  let rComb = 1.0 / sqrt(1.0 / wto_sq(rSpread) + 1.0 / wto_sq(rDrop))
  let hiEff = max(220.0, min(spec.maxWeaponRangeM, 1800.0))
  spec.effectiveRangeM = clamp(min(spec.maxWeaponRangeM, rComb), 220.0, hiEff)
  let vMove = clamp(spec.vMaxFwd * 0.5, 3.5, 9.0)
  let moveRad = vMove * WTO_AI_FC_MOVE_ERR_DEG_PER_MPS * (spec.hasVertStab ? WTO_AI_FC_STAB_ERR_FACTOR : 1.0) * WTO_DEG_TO_RAD
  let rMove = 1.05 / sqrt(baseRad * baseRad + moveRad * moveRad)
  spec.snapRangeM = clamp(min(spec.effectiveRangeM, rMove), 95.0, 850.0)

[never_inline]
def private wto_est_compute_unbiased_lead(muzzlePos, myVel, aimBase : float3; speedMps, drag : float;
                                          p : WtoPerceiveState const&; var outLeadPt : float3&) : float
  let rawDist = length(aimBase - muzzlePos)
  let vEff = wto_est_avg_speed(speedMps, drag, rawDist)
  let usedVel = wto_est_target_vel(p)
  var leadPt = aimBase
  for _iter in range(2)
    let tof = clamp(length(leadPt - muzzlePos) / vEff, 0.0, 3.5)
    leadPt = aimBase + (usedVel - myVel) * tof
  outLeadPt = leadPt
  return rawDist

[never_inline]
def private wto_est_compute_biased_lead(muzzlePos, myVel, aimBase : float3; speedMps, drag : float;
                                        guided : bool; var slot : WtoBotSlot&; var outLeadPt : float3&) : float
  assume p = slot.perceive
  let rawDelta = aimBase - muzzlePos
  let rawDist = length(rawDelta)
  let vEff = wto_est_avg_speed(speedMps, drag, rawDist)
  let usedVel = wto_est_target_vel(p)
  var leadPt = aimBase
  var tof = 0.0
  for _iter in range(2)
    tof = clamp(length(leadPt - muzzlePos) / vEff, 0.0, 3.5)
    leadPt = aimBase + (usedVel - myVel) * tof

  // Keep the same bias until the target, shot opportunity or velocity estimate changes.
  let key = uint(p.targetEid) ^ (uint(slot.trigger.biasEpoch) * 2654435761u)
  if !p.oppSeeded || p.oppKey != key
    p.oppKey = key
    p.oppSeeded = true
    let sBase = key ^ (uint(slot.eid) * 2246822519u)
    p.oppBiasU = (wto_est_rand01(sBase) + wto_est_rand01(sBase ^ 0x517cc1b7u)) - 1.0
    p.oppBiasV = (wto_est_rand01(sBase ^ 0x9e3779b9u) + wto_est_rand01(sBase ^ 0x85ebca6bu)) - 1.0

  // Error envelope shrinks naturally as observation quality converges; vertical error matches ranging drop.
  let tgtSpd = length(p.estVel)
  let leadSpread = tgtSpd * tof * WTO_AI_EST_LEAD_ERR_FRAC * (1.0 - 0.72 * p.velQuality)
  let distSpread = (1.0 - WTO_AI_FC_AIM_SKILL) * WTO_AI_EST_BASE_SIGMA_M * clamp(rawDist / 350.0, 0.25, 2.6) * (1.2 - 0.55 * p.velQuality)
  let latOff = clamp((leadSpread + distSpread) * p.oppBiasU, -WTO_AI_EST_MAX_BIAS_M, WTO_AI_EST_MAX_BIAS_M)
  let epsD = wto_spec_range_err(slot.spec)
  let dropUnc = guided ? 0.0 : (9.81 * tof * tof * epsD)
  let vertSpread = min(4.5, sqrt(0.12 * 0.12 + wto_sq(dropUnc)))
  let vertOff = clamp(vertSpread * p.oppBiasV, -4.5, 4.5)
  let toAimXZ = wto_xz_normalize(rawDelta, float3(1.0, 0.0, 0.0))
  let latAxis = float3(-toAimXZ.z, 0.0, toAimXZ.x)
  outLeadPt = leadPt + latAxis * latOff + float3(0.0, vertOff, 0.0)
  return rawDist

[never_inline]
def public wto_solve_ballistic_aim_ex(muzzlePos, myVel, aimBase : float3;
                                      speedMps, dragCx, massKg, caliberM : float;
                                      useBias : bool; var slot : WtoBotSlot&;
                                      var outAimPt, outWishDir : float3&) : float
  let guided = wto_is_guided_missile_shot(slot.spec, dragCx)
  let carrierVel = guided ? float3(0.0, 0.0, 0.0) : myVel
  let drag = guided ? 0.0 : wto_shot_drag(dragCx, massKg, caliberM)
  var leadPt = aimBase
  let rawDist = useBias ? wto_est_compute_biased_lead(muzzlePos, carrierVel, aimBase, speedMps, drag, guided, slot, leadPt) : wto_est_compute_unbiased_lead(muzzlePos, carrierVel, aimBase, speedMps, drag, slot.perceive, leadPt)
  let vEff = wto_est_avg_speed(speedMps, drag, rawDist)
  outAimPt = leadPt
  if guided
    let delta = leadPt - muzzlePos
    outWishDir = length_sq(delta) > 1.0e-4 ? normalize(delta) : float3(1.0, 0.0, 0.0)
    return rawDist
  var arcDir = float3(0.0, 0.0, 0.0)
  if calculate_arc_low_start_dir(muzzlePos, leadPt, vEff, arcDir) && length_sq(arcDir) > 0.25
    outWishDir = normalize(arcDir)
  else
    let d = max(1.0, length(leadPt - muzzlePos))
    let tof = d / vEff
    let dropComp = float3(0.0, 0.5 * 9.81 * tof * tof, 0.0)
    outWishDir = normalize(leadPt + dropComp - muzzlePos)
  return rawDist

[never_inline]
def public wto_solve_ballistic_aim(muzzlePos, myVel, aimBase : float3; speedMps, dragCx, massKg, caliberM : float;
                                   var slot : WtoBotSlot&; var outAimPt, outWishDir : float3&) : float
  return wto_solve_ballistic_aim_ex(muzzlePos, myVel, aimBase, speedMps, dragCx, massKg, caliberM, true, slot, outAimPt, outWishDir)
