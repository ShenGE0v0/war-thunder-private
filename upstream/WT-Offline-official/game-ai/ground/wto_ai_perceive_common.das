// Exposure-integrated visual perception with strict foliage/smoke/hard occlusion, directional
// audio/hit/radio clues, and frozen last-seen memory across gunner, observer, and awareness layers.
options indenting = 2
options no_global_heap = true
module wto_ai_perceive_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_sight_common
require %appGame.wtoai.wto_ai_estimate_common
require %appGame.wtoai.wto_ai_world_common
require %appGame.wtoai.wto_ai_threat_common

// The current engagement and more dangerous contacts keep their tracks when the table is full.
[never_inline]
def private wto_exp_find_or_alloc(var p : WtoPerceiveState&; eid : EntityId; now, danger : float) : int
  var freeIdx = -1
  var weakest = -1
  var minScore = danger
  for i in range(WTO_MAX_EXPOSURE_TRACKS)
    if p.expEids[i] == eid
      return i
    if !p.expEids[i]
      if freeIdx < 0
        freeIdx = i
      continue
    if p.hasClearLos && p.expEids[i] == p.targetEid
      continue
    let fresh = now - p.expSeenAt[i] <= WTO_AI_TACTICS_TICK_SEC * 1.5
    let score = p.expDanger[i] * (fresh ? 1.0 : WTO_AI_THREAT_UNSEEN_MUL)
    if score < minScore
      minScore = score
      weakest = i
  let dst = freeIdx >= 0 ? freeIdx : weakest
  if dst >= 0
    p.expEids[dst] = eid
    p.expScore[dst] = 0.0
    p.expGoodLosSec[dst] = 0.0
    p.expHitAt[dst] = -100.0
  return dst

[never_inline]
def private wto_exp_decay_unseen(world : WtoWorldSnap const&; now, dt : float; var p : WtoPerceiveState&)
  let decay = WTO_AI_PERC_DECAY_PER_SEC * dt
  for i in range(WTO_MAX_EXPOSURE_TRACKS)
    if !p.expEids[i] || p.expSeenAt[i] >= now
      continue
    let idx = wto_world_find_unit(world, p.expEids[i])
    p.expGoodLosSec[i] = 0.0
    p.expScore[i] = max(0.0, p.expScore[i] - decay)
    if idx < 0 || !world.units[idx].isAlive || p.expScore[i] <= 0.001
      p.expEids[i] = INVALID_ENTITY_ID
      p.expScore[i] = 0.0

[never_inline]
def private wto_spot_fill_time(dist : float; cosAngle : float; isShooting : bool; visCount : int) : float
  let cosFront = cos(WTO_AI_PERC_GUN_FOV_HALF_DEG * WTO_DEG_TO_RAD)
  var t = WTO_AI_PERC_FAR_SPOT_SEC
  if dist < WTO_AI_PERC_NEAR_SPOT_M || (isShooting && dist < WTO_AI_PERC_FIRING_SPOT_M)
    t = WTO_AI_PERC_FAST_SPOT_SEC
  elif dist <= 550.0 && cosAngle >= cosFront
    t = WTO_AI_PERC_NORMAL_SPOT_SEC
  if visCount >= 3
    t *= 0.85
  return max(0.08, t)

[never_inline]
def private wto_hear_closest_enemy(world : WtoWorldSnap const&; now : float; myPos : float3;
                                   slot : WtoBotSlot const&; var p : WtoPerceiveState&) : bool
  var bestDist = 1.0e9
  var bestPos = myPos
  var bestEid = INVALID_ENTITY_ID
  for i in range(world.unitCount)
    assume u = world.units[i]
    if !u.isAlive || !u.isGround || u.army == slot.army
      continue
    let d = sqrt(wto_xz_dist_sq(myPos, u.pos))
    let engRange = WTO_AI_TACTICS_ENGINE_AUDIO_M * (0.35 + 0.65 * u.engineRpm)
    if (d <= engRange || (u.isShooting && d <= WTO_AI_TACTICS_SHOT_AUDIO_M)) && d < bestDist
      bestDist = d
      bestPos = u.pos
      bestEid = u.eid
  if bestDist >= 1.0e8
    return false
  let ang = float(int((uint(slot.eid) * 1103515245u + uint(bestEid) * 12345u) & 255u)) * 0.02454369
  let err = clamp(bestDist * 0.12, 2.5, 10.0)
  let approx = bestPos + float3(cos(ang) * err, 0.0, sin(ang) * err)
  let dir = approx - myPos
  p.alertYawRad = atan2(dir.z, dir.x)
  p.alertUntil = now + 3.2
  p.cuePos = approx
  p.cueDist = bestDist
  p.cueUntil = now + 3.2
  return true

[never_inline]
def private wto_update_audio_and_radio_alerts(world : WtoWorldSnap const&; now : float;
                                              myPos : float3; var slot : WtoBotSlot&)
  assume p = slot.perceive
  if (now - p.lastDamagedAt) <= 4.0 && !!p.lastOffenderEid
    p.alertYawRad = p.lastHitYawRad
    p.alertUntil = now + WTO_HIT_CUE_SEC
    let offIdx = wto_world_find_unit(world, p.lastOffenderEid)
    if offIdx >= 0 && world.units[offIdx].isAlive
      let d = sqrt(wto_xz_dist_sq(myPos, world.units[offIdx].pos))
      if d <= WTO_AI_BHV_UNSEEN_RANGE_M
        p.cuePos = world.units[offIdx].pos
        p.cueDist = d
        p.cueUntil = now + WTO_HIT_CUE_SEC
    return
  if wto_hear_closest_enemy(world, now, myPos, slot, p)
    return
  let radioSq = wto_sq(WTO_AI_TACTICS_RADIO_SHARE_M)
  for r in range(WTO_MAX_RADIO)
    assume sp = world.radioSpots[r]
    if sp.untilAt > now && sp.army == slot.army && wto_xz_dist_sq(myPos, sp.pos) <= radioSq
      let dir = sp.pos - myPos
      p.alertYawRad = atan2(dir.z, dir.x)
      p.alertUntil = now + 2.8
      let rd = sqrt(wto_xz_dist_sq(myPos, sp.pos))
      if rd <= WTO_AI_BHV_UNSEEN_RANGE_M
        p.cuePos = sp.pos
        p.cueDist = rd
        p.cueUntil = now + 2.8
      return

// Horizontal bearing for ground targets uses barrel yaw; airborne targets use full 3D angle.
def private wto_perc_bearing(delta, barrel : float3; isAir : bool) : float
  let ground = float2(delta.x, delta.z)
  let sight = float2(barrel.x, barrel.z)
  if !isAir && length_sq(ground) > 1.0e-6 && length_sq(sight) > 1.0e-6
    return clamp(dot(normalize(ground), normalize(sight)), -1.0, 1.0)
  return clamp(dot(normalize(delta), barrel), -1.0, 1.0)

def private wto_perc_cone_slack(cosVal, sinHalf : float) : float
  return cos(max(0.0, acos(clamp(cosVal, -1.0, 1.0)) - asin(sinHalf)))

def private wto_perc_layer_mul(dist, cosBarrel, cosObs : float) : float
  if cosBarrel >= cos(WTO_AI_PERC_GUN_FOV_HALF_DEG * WTO_DEG_TO_RAD)
    return 1.0
  if cosObs >= cos(WTO_AI_PERC_OBS_FOV_HALF_DEG * WTO_DEG_TO_RAD)
    return WTO_AI_PERC_OBS_SPOT_MUL
  if dist <= WTO_AI_PERC_ALL_AROUND_M
    return WTO_AI_PERC_NEAR_SPOT_MUL
  if dist <= WTO_AI_PERC_NEAR_AWARE_M && cosBarrel >= cos(0.5 * WTO_AI_PERC_NEAR_ARC_DEG * WTO_DEG_TO_RAD)
    return WTO_AI_PERC_NEAR_SPOT_MUL
  if dist <= WTO_AI_PERC_MID_AWARE_M && cosBarrel >= 0.0
    return WTO_AI_PERC_MID_SPOT_MUL
  return 0.0

// The enemy that has just hit the bot, within near awareness: seen as through the gun sight.
def private wto_perc_revealed(now, dist : float; eid : EntityId; p : WtoPerceiveState const&) : bool
  return eid == p.revealEid && now < p.revealUntil && dist <= WTO_AI_PERC_NEAR_AWARE_M

// Integrates one enemy's exposure this tick; returns track index or -1 when unseen.
[never_inline]
def private wto_exp_observe(world : WtoWorldSnap const&; now, dt : float; myEye, barrelDir, obsDir : float3;
                            u : WtoUnitSnap const&; var slot : WtoBotSlot&) : int
  assume p = slot.perceive
  let delta = u.pos - myEye
  let dist = length(delta)
  if dist > (u.isAir ? 2600.0 : WTO_AI_TACTICS_VISION_RANGE_M) || dist < 1.0
    return -1
  let obbRad = max(u.halfLen, u.halfWid)
  let sinHalf = u.isAir ? 0.0 : clamp(obbRad / max(dist, obbRad + 0.5), 0.0, 0.65)
  let rawAng = wto_perc_bearing(delta, barrelDir, u.isAir)
  let cosAng = u.isAir ? rawAng : wto_perc_cone_slack(rawAng, sinHalf)
  let cosObs = u.isAir ? -1.0 : wto_perc_cone_slack(wto_perc_bearing(delta, obsDir, false), sinHalf)
  let revealed = wto_perc_revealed(now, dist, u.eid, p)
  let airFront = u.isAir && cosAng >= 0.0
  let layerMul = airFront || revealed ? 1.0 : wto_perc_layer_mul(dist, cosAng, cosObs)
  if layerMul <= 0.0
    return -1
  var aimPt = u.pos + float3(0.0, 1.3, 0.0)
  var visPts : float3[6]
  for s in range(WTO_MAX_VIS_SAMPLES)
    visPts[s] = aimPt
  var visCnt = 0
  let maxSamples = dist > WTO_AI_FC_MAX_RANGE_M ? 4 : 8
  let vis = wto_sight_check_target_samples(world, slot.eid, myEye, u, maxSamples, aimPt, visPts, visCnt)
  if vis <= 0
    return -1
  let danger = wto_threat_observed_danger(now, myEye, u, p)
  let tIdx = wto_exp_find_or_alloc(p, u.eid, now, danger)
  if tIdx < 0
    return -1
  let fillSec = wto_spot_fill_time(dist, max(cosAng, cosObs), u.isShooting, vis) * layerMul
  p.expScore[tIdx] = revealed ? 1.0 : clamp(p.expScore[tIdx] + dt / fillSec, 0.0, 1.0)
  p.expVis[tIdx] = vis
  p.expAimPt[tIdx] = aimPt
  for s in range(WTO_MAX_VIS_SAMPLES)
    p.expVisPts[tIdx * WTO_MAX_VIS_SAMPLES + s] = s < visCnt ? visPts[s] : aimPt
  p.expGoodLosSec[tIdx] = vis >= 1 ? (p.expGoodLosSec[tIdx] + dt) : 0.0
  p.expDanger[tIdx] = danger
  p.expSeenAt[tIdx] = now
  p.expPos[tIdx] = u.pos
  return tIdx

// Integrates every enemy's exposure this tick; SPAA also notes the most dangerous clearly seen aircraft.
[never_inline]
def private wto_perc_observe_all(world : WtoWorldSnap const&; now, dt : float; myEye, barrelDir, obsDir : float3; var slot : WtoBotSlot&)
  assume p = slot.perceive
  let isSpaa = slot.spec.role == WTO_ROLE_SPAA
  var bestAir = -1.0
  p.airEid = INVALID_ENTITY_ID
  for i in range(world.unitCount)
    assume u = world.units[i]
    if !u.isAlive || u.army == slot.army || (u.isAir && !isSpaa)
      continue
    let tIdx = wto_exp_observe(world, now, dt, myEye, barrelDir, obsDir, u, slot)
    if tIdx >= 0 && u.isAir && p.expScore[tIdx] >= 0.999 && p.expDanger[tIdx] > bestAir
      bestAir = p.expDanger[tIdx]
      p.airEid = u.eid

// A quick prediction from the bot's own motion estimate, using the existing visual occluders.
[never_inline]
def private wto_perc_fleeting(world : WtoWorldSnap const&; myEye : float3; slot : WtoBotSlot const&) : bool
  assume p = slot.perceive
  let los = wto_xz_normalize(p.knownPos - myEye, float3(1.0, 0.0, 0.0))
  let laterally = abs(dot(p.estVel, float3(-los.z, 0.0, los.x)))
  if laterally < WTO_AI_FC_FLEETING_LAT_MPS
    return false
  let future = p.visibleAimPt + p.estVel * WTO_AI_FC_FLEETING_LOOKAHEAD_SEC
  return wto_sight_visual_clear(world, slot.eid, p.targetEid, myEye, future) != WTO_BLOCK_NONE

// First part of a perception tick: exposure of every enemy from live barrel and observer view.
[never_inline]
def public wto_perceive_update(world : WtoWorldSnap const&; now, dt : float; myPos : float3; var slot : WtoBotSlot&)
  let myEye = myPos + float3(0.0, slot.spec.eyeHeightM, 0.0)
  if slot.fire.hasBarrelSight
    wto_perc_observe_all(world, now, dt, myEye, slot.fire.barrelSight, slot.observe.dir, slot)
  wto_exp_decay_unseen(world, now, dt, slot.perceive)

// The exposure track engaged this tick: focus once clearly seen, or SPAA aircraft unless close ground enemy is visible.
def private wto_perc_engage_track(now : float; myPos : float3; slot : WtoBotSlot const&) : int
  assume p = slot.perceive
  assume f = slot.focus
  let closeGround = f.visible && wto_xz_dist_sq(myPos, f.pos) <= wto_sq(WTO_AI_FC_CLOSE_RANGE_M)
  let eid = !!p.airEid && !closeGround ? p.airEid : f.eid
  if !eid
    return -1
  for k in range(WTO_MAX_EXPOSURE_TRACKS)
    if p.expEids[k] == eid
      return p.expScore[k] >= 0.999 && p.expSeenAt[k] >= now ? k : -1
  return -1

[never_inline]
def private wto_perc_take_target(var world : WtoWorldSnap&; now : float; myEye : float3; k : int; tgt : WtoUnitSnap const&;
                                 var slot : WtoBotSlot&)
  assume p = slot.perceive
  if tgt.isShooting || p.targetEid != tgt.eid
    p.targetShotAt = tgt.isShooting ? now : -100.0
  p.targetEid = tgt.eid
  p.targetIsAir = tgt.isAir
  p.hasClearLos = true
  p.visiblePointCount = p.expVis[k]
  let sCnt = tgt.isAir ? 1 : clamp(p.expVis[k], 0, WTO_MAX_VIS_SAMPLES)
  p.visSampleCount = sCnt
  for s in range(WTO_MAX_VIS_SAMPLES)
    p.visSamples[s] = s < sCnt ? p.expVisPts[k * WTO_MAX_VIS_SAMPLES + s] : p.expAimPt[k]
  p.goodLosSec = p.expGoodLosSec[k]
  p.visibleAimPt = p.expAimPt[k]
  p.knownPos = tgt.pos
  p.lastSeenAt = now
  p.wasEngaging = !tgt.isAir
  p.watchUntil = -100.0
  wto_est_push_visual_sample(now, tgt.eid, tgt.pos, p)
  p.targetFleeting = !tgt.isAir && wto_perc_fleeting(world, myEye, slot)
  if !tgt.isAir && (now - p.lastRadioSentAt) >= 2.5
    p.lastRadioSentAt = now
    wto_world_broadcast_radio(world, slot.army, tgt.eid, tgt.pos, now)

// Last part of a perception tick: bind engaged target, or freeze watch point and decay memory.
[never_inline]
def public wto_perceive_bind(var world : WtoWorldSnap&; now : float; myPos : float3; var slot : WtoBotSlot&)
  assume p = slot.perceive
  let myEye = myPos + float3(0.0, slot.spec.eyeHeightM, 0.0)
  let k = wto_perc_engage_track(now, myPos, slot)
  let uIdx = k >= 0 ? wto_world_find_unit(world, p.expEids[k]) : -1
  if uIdx >= 0
    wto_perc_take_target(world, now, myEye, k, world.units[uIdx], slot)
    return
  // Lost visual confirmation: immediately revoke LOS, freeze exit point for 2-5 s watch, zero velocity.
  p.hasClearLos = false
  p.targetFleeting = false
  p.visiblePointCount = 0
  p.visSampleCount = 0
  p.goodLosSec = 0.0
  wto_est_on_los_lost(now, slot.eid, p)
  let tgtIdx = wto_world_find_unit(world, p.targetEid)
  if !!p.targetEid && (tgtIdx < 0 || !world.units[tgtIdx].isAlive || (now - p.lastSeenAt) > WTO_AI_TACTICS_MEMORY_TTL_SEC)
    p.targetEid = INVALID_ENTITY_ID
    p.watchUntil = -100.0
  wto_update_audio_and_radio_alerts(world, now, myPos, slot)
