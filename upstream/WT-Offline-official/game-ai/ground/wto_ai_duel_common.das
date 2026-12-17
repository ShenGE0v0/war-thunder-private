// Single-vehicle duel assessment, personality, proactive cover parking, clear-LOF micro-step
// search, and unseen-contact decisions (Q2, design section 5).
options indenting = 2
options no_global_heap = true
module wto_ai_duel_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_nav_types_common
require %appGame.wtoai.wto_ai_terrain_common
require %appGame.wtoai.wto_ai_sight_common
require %appGame.wtoai.wto_ai_navquery_common
require %appGame.wtoai.wto_ai_cover_common

// Deterministic per-vehicle personality in [-temperSpread, +temperSpread].
def public wto_bot_temper(eid : EntityId) : float
  var h = uint(eid) * 0x9e3779b9u + 0x7f4a7c15u
  h = (h ^ (h >> 16u)) * 0x85ebca6bu
  h = (h ^ (h >> 13u)) * 0xc2b2ae35u
  h = h ^ (h >> 16u)
  let unit = float(int(h & 0xffffu)) / 32767.5 - 1.0
  return clamp(unit, -1.0, 1.0) * WTO_AI_BHV_TEMPER_SPREAD

// Nearby alive ground allies around `myPos` minus known threats around `threatPos`.
[never_inline]
def public wto_duel_local_balance(world : WtoWorldSnap const&; myPos, threatPos : float3; slot : WtoBotSlot const&) : int
  let rSq = wto_sq(WTO_AI_BHV_DUEL_SUPPORT_M)
  var allies = 0
  for i in range(world.unitCount)
    assume u = world.units[i]
    if u.isAlive && u.isGround && u.army == slot.army && u.eid != slot.eid && wto_xz_dist_sq(myPos, u.pos) <= rSq
      allies++
  var enemies = 0
  for k in range(slot.threat.count)
    if wto_xz_dist_sq(threatPos, slot.threat.entries[k].pos) <= rSq
      enemies++
  return allies - max(1, enemies)

// Closest unseen enemy within behavior.unseenRangeM from the threat table or fresh audio/hit cues.
[never_inline]
def public wto_duel_unseen_contact(now : float; myPos : float3; slot : WtoBotSlot const&; var outPos : float3&; var outDist : float&) : bool
  var bestD = WTO_AI_BHV_UNSEEN_RANGE_M + 0.01
  var found = false
  for i in range(slot.threat.count)
    assume e = slot.threat.entries[i]
    if !e.seesMe && e.dist < bestD
      bestD = e.dist
      outPos = e.pos
      found = true
  assume p = slot.perceive
  if now < p.cueUntil && p.cueDist < bestD
    bestD = p.cueDist
    outPos = p.cuePos
    found = true
  outDist = bestD
  return found

// Whether the focused enemy has its gun/hull pointed at the bot right now.
def public wto_duel_focus_aiming(slot : WtoBotSlot const&) : bool
  if !slot.focus.eid
    return false
  for i in range(slot.threat.count)
    if slot.threat.entries[i].eid == slot.focus.eid
      return slot.threat.entries[i].aiming
  return false

[never_inline]
def private wto_duel_check_unseen(world : WtoWorldSnap const&; now : float; myPos : float3; hasTarget, urgent, gunSoon : bool; temper : float;
                                  var slot : WtoBotSlot&; var hasUnseen, wantSeek : bool&; var unseenPos : float3&; var unseenDist : float&)
  assume d = slot.tactics.duel
  assume p = slot.perceive
  hasUnseen = false
  wantSeek = false
  unseenPos = myPos
  unseenDist = 9999.0
  if !hasTarget && !slot.focus.visible && wto_duel_unseen_contact(now, myPos, slot, unseenPos, unseenDist)
    hasUnseen = true
    let balance = wto_duel_local_balance(world, myPos, unseenPos, slot)
    if d.ambushSince < 0.0
      d.ambushSince = now
      d.seekSide = (uint(slot.eid) & 1u) == 0u ? 1.0 : -1.0
    let maxWait = WTO_AI_BHV_UNSEEN_AMBUSH_SEC * clamp(1.0 - temper, 0.55, 1.45)
    let waitedOut = (now - d.ambushSince) >= maxWait
    let enemyFired = (now - p.targetShotAt) <= max(WTO_AI_FC_ENEMY_RELOAD_SEC, 4.0) || (now < p.cueUntil && (p.cueUntil - now) >= (WTO_HIT_CUE_SEC - 2.0))
    let drive = temper + 0.18 * float(balance) + (urgent ? 0.2 : 0.0)
    let retryOk = (now - d.seekFailedAt) >= WTO_AI_BHV_COVER_RETRY_SEC
    wantSeek = retryOk && gunSoon && slot.spec.role != WTO_ROLE_SPAA && (enemyFired || waitedOut || drive >= 0.05)
  else
    d.ambushSince = -100.0

[never_inline]
def private wto_duel_eval_cover_adv(world : WtoWorldSnap const&; now : float; myPos, threatPos : float3;
                                    hasTarget, hullHidden, haltWanted : bool; var slot : WtoBotSlot&; var wantCoverAdv : bool&)
  assume fc = slot.fire
  assume d = slot.tactics.duel
  wantCoverAdv = false
  if slot.spec.role == WTO_ROLE_SPAA
    return
  let minSq = wto_sq(WTO_AI_BHV_STANCE_ARRIVE_M)
  let reloadSlide = fc.reloading && !slot.spec.isAutocannon
  if reloadSlide && d.advCoverValid && now < d.advCoverUntil && wto_xz_dist_sq(myPos, d.advCoverGoal) > minSq
    if wto_xz_dist_sq(d.advCoverGoal, d.peekPos) > 1.0
      wantCoverAdv = true
      return
  if !hasTarget || hullHidden || (!reloadSlide && haltWanted)
    return
  let sameMode = !reloadSlide || wto_xz_dist_sq(d.advCoverGoal, d.peekPos) > 1.0
  if sameMode && d.advCoverValid && now < d.advCoverUntil && wto_xz_dist_sq(myPos, d.advCoverGoal) > minSq && dot(wto_xz_normalize(d.advCoverGoal - myPos, float3(1.0, 0.0, 0.0)), wto_xz_normalize(threatPos - myPos, float3(1.0, 0.0, 0.0))) >= -0.25
    wantCoverAdv = true
    return
  var cov = myPos
  var peek = myPos
  var hp = false
  if wto_cover_pick_proactive_duel(world, myPos, threatPos, reloadSlide, slot, cov, peek, hp)
    d.advCoverGoal = cov
    d.advCoverValid = true
    d.advCoverUntil = now + 5.5
    d.hasPeek = hp
    d.peekPos = peek
    d.peekTargetPos = threatPos
    d.peekTargetValid = true
    d.peekEnemyEid = !!slot.focus.eid ? slot.focus.eid : slot.perceive.targetEid
    wantCoverAdv = true
  else
    d.advCoverValid = false

// Evaluates whether to push, park in proactive cover, hide out of sight, or seek/ambush unseen enemy.
[never_inline]
def public wto_duel_eval(world : WtoWorldSnap const&; now : float; myPos : float3; hasTarget, urgent : bool; aimingCount : int;
                         var slot : WtoBotSlot&; var canPush, outgunnedHide, wantCoverAdv, hasUnseen, wantSeek : bool&; var unseenPos : float3&; var unseenDist : float&)
  assume tr = slot.trigger
  assume fc = slot.fire
  let temper = wto_bot_temper(slot.eid)
  let threatPos = !!slot.focus.eid ? slot.focus.pos : slot.perceive.knownPos
  let focusAiming = wto_duel_focus_aiming(slot)
  let enemyReloading = hasTarget && (now - slot.perceive.targetShotAt) <= WTO_AI_FC_ENEMY_RELOAD_SEC
  let localAdv = (hasTarget || slot.focus.visible) ? wto_duel_local_balance(world, myPos, threatPos, slot) : 0
  let tgtEid = !!slot.focus.eid ? slot.focus.eid : slot.perceive.targetEid
  let hullHidden = (hasTarget || slot.focus.visible) && wto_cover_is_hull_concealed(world, slot.eid, tgtEid, myPos, threatPos)
  let gunLoaded = fc.gunReady && !fc.reloading
  let reqFresh = (now - tr.wantSpeedAt) <= WTO_AI_TACTICS_TICK_SEC * 3.0
  let haltWanted = reqFresh && tr.targetEid == slot.perceive.targetEid && gunLoaded && !slot.spec.isAutocannon && tr.wantSpeedMps <= WTO_AI_FC_STOP_SPEED_MAX_MPS
  let canMoveShoot = slot.spec.isAutocannon || (gunLoaded && !haltWanted)
  canPush = false
  if hasTarget && (canMoveShoot || (fc.reloading && !slot.spec.isAutocannon)) && aimingCount <= 1 && slot.spec.role != WTO_ROLE_SPAA
    let advPush = localAdv >= 1 && (!focusAiming || canMoveShoot || temper > 0.05)
    let distracted = !focusAiming && (canMoveShoot || temper > -0.05)
    canPush = enemyReloading || advPush || (canMoveShoot && (urgent || temper > 0.1)) || (canMoveShoot && distracted)
  outgunnedHide = false
  if (hasTarget || slot.focus.visible) && !slot.spec.isAutocannon && !hullHidden
    let unreadyAim = focusAiming && fc.lastAimErrDeg > (30.0 - temper * 25.0) && tr.hitProb < tr.threshold * 0.65
    outgunnedHide = aimingCount >= 2 || unreadyAim
  wto_duel_eval_cover_adv(world, now, myPos, threatPos, hasTarget, hullHidden, haltWanted, slot, wantCoverAdv)
  wto_duel_check_unseen(world, now, myPos, hasTarget, urgent, gunLoaded || slot.spec.isAutocannon, temper, slot, hasUnseen, wantSeek, unseenPos, unseenDist)

[never_inline]
def private wto_duel_find_alert_threat(world : WtoWorldSnap const&; now : float; myPos, hullFwd, baseGoal, threatPos, unseenPos : float3;
                                       underThreat, hasUnseen, openHold : bool; slot : WtoBotSlot const&; var outThreat : float3&) : bool
  let alertRSq = wto_sq(min(WTO_AI_BHV_ALERT_COVER_DIST_M, slot.spec.effectiveRangeM * 0.65))
  if underThreat && wto_xz_dist_sq(myPos, threatPos) <= alertRSq
    outThreat = threatPos
    return true
  let routeDir = wto_xz_normalize(baseGoal - myPos, hullFwd)
  var bestRSq = alertRSq + 1.0
  for r in range(WTO_MAX_RADIO)
    assume sp = world.radioSpots[r]
    if sp.untilAt > now && sp.army == slot.army
      let dSq = wto_xz_dist_sq(myPos, sp.pos)
      if dSq >= 100.0 && dSq < bestRSq && dot(wto_xz_normalize(sp.pos - myPos, routeDir), routeDir) >= 0.35
        bestRSq = dSq
        outThreat = sp.pos
  if bestRSq <= alertRSq
    return true
  if openHold && !slot.order.hasCover
    let watchPt = hasUnseen ? unseenPos : (now < slot.perceive.watchUntil ? slot.perceive.watchPos : (slot.order.valid && slot.order.hasWatchDir ? (myPos + slot.order.watchDir * 220.0) : world.battleCenter))
    if !wto_cover_is_hull_concealed(world, slot.eid, slot.perceive.targetEid, myPos, watchPt)
      outThreat = watchPt
      return true
  return false

// Proactive cover parking on combat approach (threat/radio ahead) and open HOLD/AMBUSH posts.
[never_inline]
def public wto_duel_update_proactive_cover(world : WtoWorldSnap const&; now : float; myPos, hullFwd, baseGoal, threatPos, unseenPos : float3;
                                           hasTarget, underThreat, hasUnseen, openHold : bool; var slot : WtoBotSlot&) : bool
  assume tac = slot.tactics
  if hasTarget
    if !tac.proactiveCoverValid || wto_xz_dist_sq(myPos, tac.proactiveCoverGoal) > 36.0
      tac.proactiveCoverValid = false
    return false
  if slot.order.role == WTO_CMD_ASSAULT || slot.spec.role == WTO_ROLE_SPAA || (wto_xz_dist_sq(myPos, baseGoal) > wto_sq(WTO_AI_BHV_TRANSIT_MIN_GOAL_M * 1.25) && (!openHold || !hasUnseen))
    tac.proactiveCoverValid = false
    return false
  var alertPos = threatPos
  if !wto_duel_find_alert_threat(world, now, myPos, hullFwd, baseGoal, threatPos, unseenPos, underThreat, hasUnseen, openHold, slot, alertPos)
    tac.proactiveCoverValid = false
    return false
  if tac.proactiveCoverValid && now < tac.proactiveCoverUntil && wto_xz_dist_sq(myPos, tac.proactiveCoverGoal) <= wto_sq(WTO_AI_BHV_PROACTIVE_COVER_M + 12.0)
    return true
  if !tac.proactiveCoverValid && now < tac.proactiveCoverUntil
    return false
  var vp = WtoVantagePostOut()
  if wto_navq_vantage_seek(myPos, alertPos, WTO_AI_BHV_PROACTIVE_COVER_M, true, vp) && vp.kind >= 2
    let lookDir = wto_xz_normalize(alertPos - vp.stance, hullFwd)
    let nearAim = vp.stance + lookDir * min(20.0, max(6.0, sqrt(wto_xz_dist_sq(vp.stance, alertPos)))) + float3(0.0, 1.55, 0.0)
    let stanceEye = vp.stance + float3(0.0, max(1.85, slot.spec.eyeHeightM), 0.0)
    if wto_sight_hard_segment_blocked(world, slot.eid, slot.perceive.targetEid, stanceEye, nearAim, 0.0, 0.45, 0.65) == WTO_BLOCK_NONE
      tac.proactiveCoverValid = true
      tac.proactiveCoverGoal = vp.stance
      tac.proactiveHidePos = vp.hide
      tac.proactiveCoverUntil = now + 8.0
      return true
  tac.proactiveCoverValid = false
  tac.proactiveCoverUntil = now + 2.0
  return false

// Short walkable micro-step that unblocks a MUZZLE_HARD / ARC_HARD gun barrel toward visibleAimPt.
[never_inline]
def public wto_duel_find_clear_lof(world : WtoWorldSnap const&; myPos, threatDir : float3; slot : WtoBotSlot const&; var outGoal : float3&) : bool
  let step = WTO_AI_SM_CLEAR_LOF_STEP_M
  let lat = float3(-threatDir.z, 0.0, threatDir.x)
  let frontTight = (slot.nav.frontClearM - slot.spec.halfLen) < 3.5
  let rearOk = (slot.nav.rearClearM - slot.spec.halfLen) >= 1.4 && slot.spec.vMaxRev >= 1.0
  let filter = slot.spec.isTracked ? 0 : 1
  var cands : float3[6]
  if frontTight
    cands[0] = -threatDir * (step * 0.8)
    cands[1] = wto_xz_normalize(lat - threatDir * 0.3, lat) * step
    cands[2] = wto_xz_normalize(-lat - threatDir * 0.3, -lat) * step
    cands[3] = wto_xz_normalize(threatDir + lat * 0.6, lat) * step
    cands[4] = wto_xz_normalize(threatDir - lat * 0.6, -lat) * step
    cands[5] = threatDir * (step * 0.65)
  else
    cands[0] = threatDir * (step * 0.65)
    cands[1] = threatDir * step
    cands[2] = wto_xz_normalize(threatDir + lat * 0.55, threatDir) * step
    cands[3] = wto_xz_normalize(threatDir - lat * 0.55, threatDir) * step
    cands[4] = -threatDir * (step * 0.8)
    cands[5] = lat * (step * 0.85)
  for k in range(6)
    if dot(cands[k], threatDir) < -0.25 && !rearOk
      continue
    if dot(cands[k], threatDir) > 0.7 && (slot.nav.frontClearM - slot.spec.halfLen) < 1.5
      continue
    let raw = wto_clamp_battle_xz(myPos + cands[k], world.battleCenter, world.battleRadius, 35.0)
    var cand = raw
    if !wto_navq_nearest(1, filter, raw, 4.5, cand) && !wto_terrain_point_valid(slot.army, cand)
      continue
    if wto_xz_dist_sq(myPos, cand) < 2.56
      continue
    var hitF = 0.0
    if slot.nav.onMesh && wto_navq_raycast(1, filter, myPos, cand, hitF) == 0
      continue
    let muz = cand + float3(0.0, max(1.5, slot.spec.muzzleHeightM), 0.0)
    if wto_sight_hard_segment_blocked(world, slot.eid, slot.perceive.targetEid, muz, slot.perceive.visibleAimPt, WTO_AI_FC_BALLISTIC_SWEEP_R_M, 0.45, 0.65) == WTO_BLOCK_NONE
      outGoal = cand
      return true
  return false
