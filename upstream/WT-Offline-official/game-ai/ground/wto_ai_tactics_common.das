// Hull channel (Q2, duel-first), once per tactics tick: damage/repair and ridge withdrawal take
// over at once; otherwise the behavior chosen by score (wto_ai_behavior_common.das) runs as a
// small action that sets the goal, speed, WTO_STATE_* and duel.choice.
options indenting = 2
options no_global_heap = true
module wto_ai_tactics_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_nav_types_common
require %appGame.wtoai.wto_ai_terrain_common
require %appGame.wtoai.wto_ai_cover_common
require %appGame.wtoai.wto_ai_duel_common
require %appGame.wtoai.wto_ai_tactics_actions_common
require %appGame.wtoai.wto_ai_behavior_common
require %appGame.wtoai.wto_ai_facing_common
require %appGame.wtoai.wto_ai_crowd_common

[never_inline]
def private wto_sm_sync_engagement_counters(dt : float; var slot : WtoBotSlot&)
  assume tac = slot.tactics
  assume p = slot.perceive
  let shots = slot.fire.shotCount - tac.engageObservedShots
  tac.engageObservedShots = slot.fire.shotCount
  if shots > 0
    tac.engageNoShotHalts = 0
  if p.hasClearLos && !!p.targetEid && !p.targetIsAir
    if tac.engageTargetEid != p.targetEid
      tac.engageTargetEid = p.targetEid
      tac.engageShotsNoEffect = 0
      tac.engageNoShotHalts = 0
      tac.engageTotalHaltSec = 0.0
    elif shots > 0 && slot.fire.lastShotAt > tac.lastEffectAt
      tac.engageShotsNoEffect += shots
  if tac.state == WTO_STATE_SHORT_HALT
    tac.engageTotalHaltSec += dt

[never_inline]
def private wto_sm_update_clear_lof(world : WtoWorldSnap const&; now : float;
                                    myPos, hullFwd : float3; var slot : WtoBotSlot&)
  assume tac = slot.tactics
  assume p = slot.perceive
  let deny = slot.fire.lastDenyReason
  if now < tac.clearLofUntil
    let clearReady = deny != WTO_DENY_MUZZLE_HARD && deny != WTO_DENY_ARC_HARD && slot.trigger.hitProbAligned >= slot.trigger.threshold
    if wto_xz_dist_sq(myPos, tac.clearLofGoal) <= 2.25 || clearReady || slot.fire.reloading || !p.hasClearLos || !p.targetEid
      tac.clearLofUntil = -100.0
      if clearReady
        tac.shortHaltCooldownUntil = -100.0
    return
  let hasTgt = p.hasClearLos && !!p.targetEid && !p.targetIsAir
  let hardBlk = deny == WTO_DENY_MUZZLE_HARD || deny == WTO_DENY_ARC_HARD
  if hasTgt && slot.fire.gunReady && !slot.fire.reloading && hardBlk && abs(slot.drive.lastVFwd) < 0.3
    if tac.blockedAimSince < 0.0
      tac.blockedAimSince = now
    elif (now - tac.blockedAimSince) >= WTO_AI_SM_CLEAR_LOF_HOLD_SEC
      let tPos = !!slot.focus.eid ? slot.focus.pos : p.knownPos
      let tDir = wto_xz_normalize(tPos - myPos, hullFwd)
      var cand = myPos
      tac.blockedAimSince = -100.0
      tac.engageNoShotHalts++
      if wto_duel_find_clear_lof(world, myPos, tDir, slot, cand)
        tac.clearLofGoal = cand
        tac.clearLofUntil = now + 3.2
        tac.shortHaltCooldownUntil = now + 2.2
  else
    tac.blockedAimSince = -100.0

def private wto_sm_can_reverse_withdraw(now : float; slot : WtoBotSlot const&; minRevMps : float) : bool
  let rearGap = slot.nav.rearClearM - slot.spec.halfLen
  let retryOk = (now - slot.tactics.ridgeFailedAt) >= WTO_AI_BHV_COVER_RETRY_SEC
  return retryOk && rearGap >= 1.4 && slot.nav.rearTrafficSpeedCap >= 0.6 && slot.spec.vMaxRev >= minRevMps

[never_inline]
def private wto_sm_handle_ridge(world : WtoWorldSnap const&; now : float;
                                myPos, threatDir : float3; distXZ : float;
                                var slot : WtoBotSlot&) : bool
  assume tac = slot.tactics
  if now < tac.withdrawUntil
    let rearBlocked = (slot.nav.rearClearM - slot.spec.halfLen) < 1.0 || slot.nav.rearTrafficSpeedCap < 0.5
    if rearBlocked || wto_xz_dist_sq(myPos, tac.withdrawAnchor) <= 4.0
      if rearBlocked
        tac.ridgeFailedAt = now
      tac.withdrawUntil = -100.0
      return false
    tac.duel.choice = WTO_DUEL_HIDE
    wto_sm_set_state(now, WTO_STATE_RIDGE_WITHDRAW, tac.withdrawAnchor, max(2.2, slot.spec.vMaxRev), "ridge_hold", distXZ, slot)
    return true
  let backDir = wto_xz_normalize(-threatDir, float3(-1.0, 0.0, 0.0))
  if !wto_terrain_is_exposed_ridge(myPos, threatDir, backDir)
    tac.onExposedRidge = false
    return false
  if !tac.onExposedRidge
    tac.onExposedRidge = true
    tac.ridgeEnterAt = now
    tac.ridgeShotsStart = slot.fire.shotCount
  let dwellOver = (now - tac.ridgeEnterAt) >= WTO_AI_TERRAIN_RIDGE_MAX_DWELL_SEC
  let shotsOver = (slot.fire.shotCount - tac.ridgeShotsStart) >= WTO_AI_TERRAIN_RIDGE_MAX_SHOTS
  if (dwellOver || shotsOver || (slot.fire.pitchBlocked && !slot.fire.hullAimForPitch)) && wto_sm_can_reverse_withdraw(now, slot, 1.2)
    let anc = wto_clamp_battle_xz(myPos + backDir * min(WTO_AI_NAV_TAC_REV_DIST_M, 22.0), world.battleCenter, world.battleRadius, 35.0)
    tac.withdrawAnchor = anc
    tac.withdrawUntil = now + WTO_AI_NAV_TAC_REV_MAX_SEC
    tac.onExposedRidge = false
    slot.nav.ridgeWithdrawEvents++
    tac.duel.choice = WTO_DUEL_HIDE
    wto_sm_set_state(now, WTO_STATE_RIDGE_WITHDRAW, anc, max(2.2, slot.spec.vMaxRev), "ridge_withdraw", distXZ, slot)
    return true
  return false

[never_inline]
def private wto_sm_march_speed(slot : WtoBotSlot const&; distGoal : float) : float
  let arriveM = slot.nav.preciseArrival ? WTO_AI_BHV_STANCE_ARRIVE_M : 8.0
  if distGoal <= arriveM
    return 0.0
  if slot.nav.preciseArrival && distGoal < 8.0
    return min(slot.spec.vMaxFwd * 0.38, 3.4)
  let capScale = slot.order.cautious ? 0.78 : 0.98
  return distGoal < 24.0 ? min(slot.spec.vMaxFwd * 0.55, 6.0) : (slot.spec.vMaxFwd * capScale)

[never_inline]
def private wto_tac_halt(now : float; myPos, hullFwd : float3; c : WtoBhvCtx const&; var slot : WtoBotSlot&) : bool
  assume tac = slot.tactics
  tac.duel.choice = WTO_DUEL_STAND
  if c.saclosGuiding
    wto_face_accept_gun(hullFwd, slot)
    wto_sm_set_state(now, WTO_STATE_SHORT_HALT, myPos, 0.0, "saclos_guide_hold", c.distTarget, slot)
    return true
  if tac.state != WTO_STATE_SHORT_HALT
    wto_face_accept_gun(hullFwd, slot)
    wto_sm_set_state(now, WTO_STATE_SHORT_HALT, myPos, 0.0, "halt_for_shot", c.distTarget, slot)
    return true
  let shots = slot.fire.shotCount - tac.haltStartShots
  if shots > 0 || slot.fire.reloading || !c.hasTarget || !c.stopRangeOk
    return false
  let holdDur = now - tac.haltEnterAt
  let deny = slot.fire.lastDenyReason
  let muzzleBlocked = deny >= WTO_DENY_MUZZLE_HARD && deny <= WTO_DENY_MULTI_GUN
  let blockedAbort = abs(slot.drive.lastVFwd) < 0.25 && muzzleBlocked && holdDur >= 1.8
  let maxAbort = holdDur >= max(WTO_AI_SM_SHORT_HALT_MAX_SEC * 3.0, 9.0)
  if blockedAbort || maxAbort
    tac.engageNoShotHalts++
    if !c.turnWanted
      tac.shortHaltCooldownUntil = now + 1.8
    return false
  wto_face_accept_gun(hullFwd, slot)
  wto_sm_set_state(now, WTO_STATE_SHORT_HALT, myPos, 0.0, "halt_hold", c.distTarget, slot)
  return true

// Duel on the move: slide into proactive cover, push frontally, or back straight off / angle while reloading.
[never_inline]
def private wto_tac_engage(world : WtoWorldSnap const&; now : float; myPos, hullFwd : float3;
                           c : WtoBhvCtx const&; var slot : WtoBotSlot&) : bool
  assume tac = slot.tactics
  if c.inTransit && !c.selfDefense && slot.fire.reloading
    wto_sm_set_state(now, WTO_STATE_RUN_AND_GUN, c.baseGoal, wto_sm_march_speed(slot, c.distGoal), "transit_reload_adv", c.distTarget, slot)
    return true
  if slot.fire.reloading && !slot.spec.isAutocannon && !c.canPush && !c.wantCoverAdv
    tac.duel.choice = WTO_DUEL_HIDE
    wto_face_accept_gun(hullFwd, slot)
    let canRev = wto_sm_can_reverse_withdraw(now, slot, 1.5) && dot(hullFwd, c.threatDir) >= 0.5
    if !canRev && tac.state == WTO_STATE_RIDGE_WITHDRAW
      tac.ridgeFailedAt = now
    let goal = canRev ? wto_clamp_battle_xz(myPos - c.threatDir * 14.0, world.battleCenter, world.battleRadius, 35.0) : myPos
    wto_sm_set_state(now, canRev ? WTO_STATE_RIDGE_WITHDRAW : WTO_STATE_HULL_ANGLE, goal, canRev ? slot.spec.vMaxRev : 0.0, canRev ? "reload_open" : "reload_angle", c.distTarget, slot)
    return true
  var goal = c.baseGoal
  var march = wto_sm_march_speed(slot, c.distGoal)
  if c.wantCoverAdv
    slot.nav.preciseArrival = true
    tac.duel.choice = WTO_DUEL_COVER_ADV
    let dAdv = sqrt(wto_xz_dist_sq(myPos, tac.duel.advCoverGoal))
    if slot.fire.reloading && dAdv <= WTO_AI_BHV_STANCE_ARRIVE_M
      wto_bhv_take_over(now, WTO_BHV_COVER, slot)
      wto_sm_set_state(now, WTO_STATE_COVER_RELOAD, myPos, 0.0, "adv_cover_reached", c.distTarget, slot)
      return true
    goal = tac.duel.advCoverGoal
    march = dAdv < 6.0 ? min(slot.spec.vMaxFwd * 0.5, 4.2) : (slot.spec.vMaxFwd * 0.9)
  elif c.canPush
    tac.duel.choice = WTO_DUEL_PUSH
    if c.atGoal || !c.frontalGoal
      goal = wto_clamp_battle_xz(myPos + c.threatDir * min(45.0, max(15.0, c.distTarget - 35.0)), world.battleCenter, world.battleRadius, 35.0)
      march = slot.spec.vMaxFwd * 0.85
  elif !c.frontalGoal
    wto_face_accept_gun(hullFwd, slot)
    wto_sm_set_state(now, WTO_STATE_HULL_ANGLE, myPos, 0.0, "engage_angle", c.distTarget, slot)
    return true
  var speed = march
  assume tr = slot.trigger
  let fresh = (now - tr.wantSpeedAt) <= WTO_AI_TACTICS_TICK_SEC * 3.0
  if !slot.fire.reloading && !slot.spec.isAutocannon && fresh && tr.targetEid == slot.perceive.targetEid && tr.wantSpeedMps < march
    speed = tr.wantSpeedMps <= WTO_AI_FC_STOP_SPEED_MAX_MPS ? 0.0 : tr.wantSpeedMps
  let st = speed <= 0.05 ? WTO_STATE_HULL_ANGLE : WTO_STATE_RUN_AND_GUN
  wto_sm_set_state(now, st, speed <= 0.05 ? myPos : goal, speed, "engage", c.distTarget, slot)
  return true

[never_inline]
def private wto_tac_hold(now : float; myPos, hullFwd : float3; c : WtoBhvCtx const&; var slot : WtoBotSlot&) : bool
  if c.proactiveCover && !c.atProactiveCover && c.holdReason != WTO_HOLD_RALLY
    slot.nav.preciseArrival = true
    let dCov = sqrt(wto_xz_dist_sq(myPos, slot.tactics.proactiveCoverGoal))
    wto_sm_set_state(now, WTO_STATE_MARCH, slot.tactics.proactiveCoverGoal, wto_sm_march_speed(slot, dCov), "proactive_cover_hold", c.distTarget, slot)
    return true
  wto_face_accept_gun(hullFwd, slot)
  if c.holdReason == WTO_HOLD_AMBUSH
    slot.tactics.duel.choice = WTO_DUEL_AMBUSH
  elif c.hasTarget
    slot.tactics.duel.choice = WTO_DUEL_STAND
  let why = c.holdReason == WTO_HOLD_AMBUSH ? "unseen_ambush" : (c.holdReason == WTO_HOLD_WATCH ? "watch_last_exit" : (c.holdReason == WTO_HOLD_RALLY ? "rally_wait" : "hold_post"))
  wto_sm_set_state(now, WTO_STATE_HULL_ANGLE, myPos, 0.0, why, c.distTarget, slot)
  return c.holdReason != WTO_HOLD_NONE

[never_inline]
def private wto_tac_cover(world : WtoWorldSnap const&; now : float; myPos, hullFwd : float3; c : WtoBhvCtx const&;
                          var slot : WtoBotSlot&) : bool
  assume tac = slot.tactics
  if tac.state == WTO_STATE_RETREAT_COVER || tac.state == WTO_STATE_COVER_RELOAD || tac.state == WTO_STATE_PEEK_OUT
    return wto_sm_continue_cover_retreat(world, now, myPos, c.threatPos, c.distTarget, slot)
  if wto_sm_start_cover_retreat(world, now, myPos, hullFwd, c.threatPos, c.distTarget, slot)
    return true
  tac.coverFailedAt = now
  return false

[never_inline]
def private wto_tac_advance(now : float; myPos : float3; c : WtoBhvCtx const&; var slot : WtoBotSlot&) : bool
  if c.proactiveCover
    slot.nav.preciseArrival = true
    let dCov = sqrt(wto_xz_dist_sq(myPos, slot.tactics.proactiveCoverGoal))
    wto_sm_set_state(now, WTO_STATE_MARCH, c.atProactiveCover ? myPos : slot.tactics.proactiveCoverGoal, wto_sm_march_speed(slot, dCov), "proactive_cover_adv", c.distTarget, slot)
    return true
  let speed = wto_sm_march_speed(slot, c.distGoal)
  wto_sm_set_state(now, WTO_STATE_MARCH, c.atGoal ? myPos : c.baseGoal, speed, "advance", c.distTarget, slot)
  return true

[never_inline]
def private wto_tac_disperse(world : WtoWorldSnap const&; now : float; myPos : float3;
                             c : WtoBhvCtx const&; var slot : WtoBotSlot&) : bool
  if !slot.crowd.isCrowded
    return false
  let dispSpeed = min(slot.spec.vMaxFwd * 0.65, 7.0)
  if slot.tactics.state == WTO_STATE_DISPERSE && (now - slot.tactics.stateEnteredAt) < WTO_AI_CROWD_DISPERSE_HOLD_SEC && wto_xz_dist_sq(myPos, slot.tactics.moveGoal) > 12.25
    slot.tactics.desiredSpeedMps = dispSpeed
    return true
  let dispGoal = wto_crowd_pick_disperse_pos(world, slot.army, slot.eid, myPos, c.threatDir, slot.crowd)
  if wto_xz_dist_sq(myPos, dispGoal) <= 9.0
    return false
  wto_sm_set_state(now, WTO_STATE_DISPERSE, dispGoal, dispSpeed, "crowd_disperse", c.distTarget, slot)
  return true

[never_inline]
def private wto_tac_run(world : WtoWorldSnap const&; now : float; myPos, hullFwd : float3; c : WtoBhvCtx const&;
                        var slot : WtoBotSlot&) : bool
  let bhv = slot.tactics.behavior
  if bhv == WTO_BHV_DISPERSE
    return wto_tac_disperse(world, now, myPos, c, slot)
  if bhv == WTO_BHV_ENGAGE
    return (c.hasTarget || (slot.fire.reloading && c.wantCoverAdv)) && wto_tac_engage(world, now, myPos, hullFwd, c, slot)
  if bhv == WTO_BHV_HALT
    return wto_tac_halt(now, myPos, hullFwd, c, slot)
  if bhv == WTO_BHV_COVER
    return wto_tac_cover(world, now, myPos, hullFwd, c, slot)
  if bhv == WTO_BHV_REPOSITION
    return wto_sm_handle_reposition(world, now, myPos, c.threatDir, c.baseGoal, c.unseenPos, c.hasUnseen && c.wantSeek, c.distTarget, slot)
  if bhv == WTO_BHV_HOLD
    return wto_tac_hold(now, myPos, hullFwd, c, slot)
  if bhv == WTO_BHV_ADVANCE
    return wto_tac_advance(now, myPos, c, slot)
  return false

[never_inline]
def public wto_tactics_update(world : WtoWorldSnap const&; now, dt : float;
                              myPos, rawHullFwd : float3; isBurn : bool;
                              repairRemainingSec : float;
                              var slot : WtoBotSlot&)
  let hullFwd = wto_xz_normalize(rawHullFwd, float3(1.0, 0.0, 0.0))
  if !WTO_AI_LAYER_TACTICS
    wto_sm_set_state(now, WTO_STATE_MARCH, slot.order.valid ? slot.order.goalPos : myPos, slot.spec.vMaxFwd * 0.9, "layer_off", 9999.0, slot)
    return
  let prevChoice = slot.tactics.duel.choice
  slot.tactics.duel.choice = slot.tactics.repositionActive && prevChoice == WTO_DUEL_SEEK ? WTO_DUEL_SEEK : WTO_DUEL_NONE
  wto_sm_sync_engagement_counters(dt, slot)
  wto_sm_update_clear_lof(world, now, myPos, hullFwd, slot)
  wto_face_update(now, myPos, hullFwd, slot)
  var c = WtoBhvCtx()
  wto_bhv_context(world, now, myPos, hullFwd, wto_sm_reposition_stale(now, slot), slot, c)
  wto_cover_update_memory(world, now, myPos, slot)
  slot.tactics.spaaYieldAir = false
  if wto_sm_handle_disabled_and_repair(world, now, myPos, c.threatPos, c.threatDir, isBurn, repairRemainingSec, c.distTarget, slot)
    wto_bhv_take_over(now, WTO_BHV_REPAIR, slot)
  elif wto_sm_handle_spaa(world, now, myPos, c.threatDir, c.distTarget, slot)
    // A SPAA always owns its hull here: evade -> withdraw, unjam step -> disperse, march -> advance,
    // otherwise (post, aircraft) it holds.
    let st = slot.tactics.state
    wto_bhv_take_over(now, st == WTO_STATE_DISABLED ? WTO_BHV_WITHDRAW : (st == WTO_STATE_DISPERSE ? WTO_BHV_DISPERSE : (slot.tactics.desiredSpeedMps > 0.05 ? WTO_BHV_ADVANCE : WTO_BHV_HOLD)), slot)
  elif wto_sm_handle_ridge(world, now, myPos, c.threatDir, c.distTarget, slot)
    wto_bhv_take_over(now, WTO_BHV_WITHDRAW, slot)
  else
    wto_bhv_choose(now, c, false, slot)
    if !wto_tac_run(world, now, myPos, hullFwd, c, slot)
      wto_bhv_choose(now, c, true, slot)
      if !wto_tac_run(world, now, myPos, hullFwd, c, slot)
        if c.underThreat && !(c.inTransit && !c.selfDefense)
          wto_bhv_take_over(now, WTO_BHV_HOLD, slot)
          wto_face_accept_gun(hullFwd, slot)
          wto_sm_set_state(now, WTO_STATE_HULL_ANGLE, myPos, 0.0, "threat_hold", c.distTarget, slot)
        else
          wto_bhv_take_over(now, WTO_BHV_ADVANCE, slot)
          wto_tac_advance(now, myPos, c, slot)
