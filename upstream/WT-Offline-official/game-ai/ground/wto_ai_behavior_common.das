// Hull channel behavior choice (Q2, duel-first): self-preservation and kills take precedence over
// reaching a zone. Priority: duel -> unseen contact -> mission task.
options indenting = 2
options no_global_heap = true
module wto_ai_behavior_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_threat_common
require %appGame.wtoai.wto_ai_facing_common
require %appGame.wtoai.wto_ai_trigger_common
require %appGame.wtoai.wto_ai_duel_common
require %appGame.wtoai.wto_ai_duel_crowd_common
[safe_when_uninitialized]
struct public WtoBhvCtx
  hasTarget : bool = false
  distTarget : float = 9999.0
  remembered : bool = false
  threatPos : float3 = float3(0.0, 0.0, 0.0)
  threatDir : float3 = float3(1.0, 0.0, 0.0)
  topDanger : float = 0.0
  aimingCount : int = 0
  nearThreat : bool = false
  underThreat : bool = false
  frontalGoal : bool = true
  targetValue : float = 0.0
  baseGoal : float3 = float3(0.0, 0.0, 0.0)
  distGoal : float = 0.0
  atGoal : bool = false
  urgent : bool = false
  offensive : bool = false
  haltWanted : bool = false
  turnWanted : bool = false
  stopRangeOk : bool = false
  stale : bool = false
  crowded : bool = false
  holdReason : int = 0
  temper : float = 0.0
  canPush : bool = false
  outgunnedHide : bool = false
  wantCoverAdv : bool = false
  readyToPeek : bool = false
  peekingOut : bool = false
  saclosGuiding : bool = false
  clearLofActive : bool = false
  proactiveCover : bool = false
  atProactiveCover : bool = false
  hasUnseen : bool = false
  wantSeek : bool = false
  unseenPos : float3 = float3(0.0, 0.0, 0.0)
  unseenDist : float = 9999.0
  inTransit : bool = false
  selfDefense : bool = false
  transitBypass : bool = false

let public WTO_HOLD_NONE = 0
let public WTO_HOLD_POST = 1
let public WTO_HOLD_WATCH = 2
let public WTO_HOLD_RALLY = 3
let public WTO_HOLD_AMBUSH = 4

def private wto_bhv_stop_range_ok(distXZ : float; slot : WtoBotSlot const&) : bool
  let maxStop = slot.order.valid ? slot.order.maxStopRangeM : WTO_AI_FC_MAX_RANGE_M
  return distXZ <= min(maxStop, min(WTO_AI_FC_MAX_RANGE_M, slot.spec.effectiveRangeM * 1.05))

def private wto_bhv_hold_reason(now : float; c : WtoBhvCtx const&; slot : WtoBotSlot const&) : int
  if !c.hasTarget && c.hasUnseen && !c.wantSeek
    return WTO_HOLD_AMBUSH
  if (!c.hasTarget && c.atProactiveCover) || (c.underThreat && !c.hasTarget && (slot.fire.reloading || !c.frontalGoal) && !c.proactiveCover && (!c.inTransit || c.selfDefense)) || c.atGoal
    return WTO_HOLD_POST
  if !c.hasTarget && now < slot.perceive.watchUntil && slot.order.urgency != WTO_URGENCY_HIGH && c.distGoal <= 35.0
    return WTO_HOLD_WATCH
  if slot.order.valid && !c.hasTarget && now < slot.order.departHoldUntil && slot.nav.frontClearM < 13.0
    return WTO_HOLD_RALLY
  return WTO_HOLD_NONE

[never_inline]
def private wto_bhv_sync_goal_and_station(world : WtoWorldSnap const&; now : float; myPos : float3; checkExpose : bool; var slot : WtoBotSlot&; var c : WtoBhvCtx&)
  assume tac = slot.tactics
  if checkExpose && slot.order.valid && wto_xz_dist_sq(myPos, slot.order.goalPos) <= 625.0
    let hitHere = slot.perceive.lastDamagedAt > 0.0 && (now - slot.perceive.lastDamagedAt) <= 2.5 && slot.perceive.lastDamagedAt > tac.stationExposedAt + 1.0
    if hitHere || (c.outgunnedHide && (now - tac.stationExposedAt) >= 8.0)
      tac.stationExposedAt = now
      tac.exposedStationPos = slot.order.goalPos
      if slot.order.hasAltGoal
        slot.order.goalPos = slot.order.altGoalPos
        slot.order.coverPos = slot.order.altCoverPos
        slot.order.peekPos = slot.order.altGoalPos
        slot.order.retreatPtCount = 0
        slot.order.hasCover = true
        slot.order.hasAltGoal = false
  c.baseGoal = slot.order.valid ? slot.order.goalPos : world.battleCenter
  c.distGoal = sqrt(wto_xz_dist_sq(myPos, c.baseGoal))
  slot.nav.preciseArrival = slot.order.preciseStance || slot.order.hasCover || tac.proactiveCoverValid || now < tac.clearLofUntil || tac.state == WTO_STATE_PEEK_OUT
  let corridorEnd = slot.route.corridorLen > 0 && !slot.route.truncated && wto_xz_dist_sq(myPos, slot.route.corridor[slot.route.corridorLen - 1]) <= 20.25
  c.atGoal = (slot.order.preciseStance || slot.order.hasCover) ? (c.distGoal <= WTO_AI_BHV_STANCE_ARRIVE_M || (corridorEnd && c.distGoal <= 4.0 && abs(slot.drive.lastVFwd) < 0.2)) : (c.distGoal <= 8.0 || (corridorEnd && c.distGoal <= WTO_AI_NAVMESH_GOAL_SNAP_M + 4.0))

[never_inline]
def private wto_bhv_finalize_ctx(world : WtoWorldSnap const&; now : float; myPos, hullFwd : float3; stale : bool; var slot : WtoBotSlot&; var c : WtoBhvCtx&)
  assume tac = slot.tactics
  wto_bhv_sync_goal_and_station(world, now, myPos, true, slot, c)
  if !c.hasTarget && !slot.focus.eid && c.hasUnseen
    c.threatPos = c.unseenPos
  c.threatDir = wto_xz_normalize(c.threatPos - myPos, hullFwd)
  c.underThreat = tac.faceFromThreat || c.hasTarget || slot.focus.visible || c.remembered || c.aimingCount > 0
  c.frontalGoal = c.atGoal || dot(wto_xz_normalize(c.baseGoal - myPos, c.threatDir), c.threatDir) >= 0.76
  c.readyToPeek = tac.state == WTO_STATE_COVER_RELOAD && !slot.fire.reloading && tac.duel.hasPeek
  c.peekingOut = c.readyToPeek || (tac.state == WTO_STATE_PEEK_OUT && !c.hasTarget && !slot.fire.reloading && now < tac.duel.peekUntil)
  c.saclosGuiding = now < slot.fire.missileInFlightUntil && c.hasTarget
  c.clearLofActive = now < tac.clearLofUntil
  c.inTransit = !c.atGoal && c.distGoal > WTO_AI_BHV_TRANSIT_MIN_GOAL_M
  let closeDefM = clamp(slot.spec.snapRangeM * 0.95, 160.0, 340.0)
  let aimedDefM = clamp(slot.spec.snapRangeM * WTO_AI_BHV_SELF_DEF_AIMED_MUL, 240.0, 520.0)
  c.selfDefense = c.nearThreat || c.distTarget <= closeDefM || (c.aimingCount >= 1 && c.distTarget <= aimedDefM) || c.aimingCount >= 2 || (now - slot.perceive.lastDamagedAt) <= 6.0
  c.transitBypass = wto_duel_transit_bypass(world, now, myPos, c.threatDir, c.inTransit, c.selfDefense, c.hasTarget, c.distTarget, c.temper, slot)
  if c.transitBypass
    tac.clearLofUntil = -100.0
    c.clearLofActive = false
    tac.proactiveCoverValid = false
    c.proactiveCover = false
  else
    let preHold = wto_bhv_hold_reason(now, c, slot)
    let openHold = preHold != WTO_HOLD_NONE && preHold != WTO_HOLD_RALLY && !slot.order.hasCover
    c.proactiveCover = wto_duel_update_proactive_cover(world, now, myPos, hullFwd, c.baseGoal, c.threatPos, c.unseenPos, c.hasTarget, c.underThreat, c.hasUnseen, openHold, slot)
  c.atProactiveCover = c.proactiveCover && wto_xz_dist_sq(myPos, tac.proactiveCoverGoal) <= wto_sq(WTO_AI_BHV_STANCE_ARRIVE_M)
  slot.nav.preciseArrival = slot.order.preciseStance || slot.order.hasCover || tac.proactiveCoverValid || now < tac.clearLofUntil || tac.state == WTO_STATE_PEEK_OUT
  let rawHold = wto_bhv_hold_reason(now, c, slot)
  c.holdReason = (c.transitBypass && rawHold != WTO_HOLD_RALLY) ? WTO_HOLD_NONE : rawHold
  c.stale = stale
  c.crowded = slot.crowd.isCrowded

// Builds the tick's context and evaluates Q2 duel, proactive cover and unseen-contact choices.
[never_inline]
def public wto_bhv_context(world : WtoWorldSnap const&; now : float; myPos, hullFwd : float3; stale : bool; var slot : WtoBotSlot&; var c : WtoBhvCtx&)
  assume p = slot.perceive
  assume tac = slot.tactics
  c.temper = wto_bot_temper(slot.eid)
  wto_bhv_sync_goal_and_station(world, now, myPos, false, slot, c)
  c.hasTarget = p.hasClearLos && !!p.targetEid && !p.targetIsAir
  c.distTarget = c.hasTarget ? sqrt(wto_xz_dist_sq(myPos, p.knownPos)) : 9999.0
  c.remembered = !!p.targetEid && (now - p.lastSeenAt) <= WTO_AI_TACTICS_MEMORY_TTL_SEC
  let inCoverLoop = tac.state == WTO_STATE_RETREAT_COVER || tac.state == WTO_STATE_COVER_RELOAD || tac.state == WTO_STATE_PEEK_OUT
  c.threatPos = c.remembered ? p.knownPos : ((inCoverLoop && tac.duel.peekTargetValid) ? tac.duel.peekTargetPos : c.baseGoal)
  if slot.threat.topIdx >= 0
    c.topDanger = slot.threat.entries[slot.threat.topIdx].danger
  if !!slot.focus.eid
    c.threatPos = slot.focus.pos
  for i in range(slot.threat.count)
    if slot.threat.entries[i].aiming && slot.threat.entries[i].seesMe
      c.aimingCount++
      c.nearThreat = c.nearThreat || slot.threat.entries[i].dist <= WTO_AI_FC_CLOSE_RANGE_M
  c.urgent = slot.order.valid && slot.order.urgency == WTO_URGENCY_HIGH
  c.offensive = wto_order_is_offensive(slot.order.role)
  assume tr = slot.trigger
  if c.hasTarget && slot.fire.gunReady && !slot.fire.reloading && !slot.spec.isAutocannon
    wto_trig_sync_speed(world, now, myPos, abs(slot.drive.lastVFwd), c.distTarget, slot)
  c.targetValue = min(1.0, wto_threat_danger_of(slot, p.targetEid)) * tr.hitProbAligned
  let requestFresh = (now - tr.wantSpeedAt) <= WTO_AI_TACTICS_TICK_SEC * 3.0
  c.haltWanted = requestFresh && tr.targetEid == p.targetEid && slot.fire.gunReady && !slot.fire.reloading && !slot.spec.isAutocannon && tr.wantSpeedMps <= WTO_AI_FC_STOP_SPEED_MAX_MPS
  c.turnWanted = !slot.fire.reloading && wto_face_has_request(slot)
  c.stopRangeOk = c.hasTarget && wto_bhv_stop_range_ok(c.distTarget, slot)
  wto_duel_eval(world, now, myPos, c.hasTarget, c.urgent, c.aimingCount, slot, c.canPush, c.outgunnedHide, c.wantCoverAdv, c.hasUnseen, c.wantSeek, c.unseenPos, c.unseenDist)
  wto_bhv_finalize_ctx(world, now, myPos, hullFwd, stale, slot, c)

def private wto_bhv_name(bhv : int) : string
  return bhv == WTO_BHV_ADVANCE ? "advance" : (bhv == WTO_BHV_ENGAGE ? "engage" : (bhv == WTO_BHV_HALT ? "halt" : (bhv == WTO_BHV_COVER ? "cover" : (bhv == WTO_BHV_REPOSITION ? "reposition" : (bhv == WTO_BHV_HOLD ? "hold" : (bhv == WTO_BHV_DISPERSE ? "disperse" : (bhv == WTO_BHV_WITHDRAW ? "withdraw" : "repair")))))))

def private wto_bhv_apply_transit(c : WtoBhvCtx const&; slot : WtoBotSlot const&; var s : float[9]&)
  let reloadAdv = c.inTransit && !c.selfDefense && slot.order.role != WTO_CMD_RESERVE && slot.fire.reloading && !slot.spec.isAutocannon
  if (!c.transitBypass && !reloadAdv) || c.holdReason == WTO_HOLD_RALLY
    return
  s[WTO_BHV_HALT] = 0.0
  s[WTO_BHV_COVER] = 0.0
  s[WTO_BHV_REPOSITION] = c.transitBypass ? 0.0 : s[WTO_BHV_REPOSITION]
  s[WTO_BHV_HOLD] = 0.0
  s[WTO_BHV_ENGAGE] = min(s[WTO_BHV_ENGAGE], 0.65)
  s[WTO_BHV_ADVANCE] = 0.78

[never_inline]
def private wto_bhv_scores(now : float; c : WtoBhvCtx const&; slot : WtoBotSlot const&; var s : float[9]&)
  for i in range(WTO_BHV_COUNT)
    s[i] = 0.0
  let urgentF = c.urgent ? 1.0 : 0.0
  let allowAdv = !c.hasTarget && !c.atProactiveCover && (c.proactiveCover || !c.underThreat || (!slot.fire.reloading && c.frontalGoal) || (c.inTransit && !c.selfDefense))
  if (!c.atGoal || (c.proactiveCover && !c.atProactiveCover)) && c.holdReason != WTO_HOLD_RALLY && c.holdReason != WTO_HOLD_AMBUSH && allowAdv
    s[WTO_BHV_ADVANCE] = (c.proactiveCover && !c.atProactiveCover) ? (WTO_AI_BHV_HOLD + 0.03) : WTO_AI_BHV_ADVANCE
  if c.hasTarget && (!c.atGoal || c.canPush || c.wantCoverAdv || slot.fire.reloading)
    if c.wantCoverAdv
      s[WTO_BHV_ENGAGE] = slot.fire.reloading ? 0.73 : (!wto_duel_focus_aiming(slot) ? (WTO_AI_BHV_HALT + 0.04) : WTO_AI_BHV_DUEL_PUSH)
    elif c.canPush
      s[WTO_BHV_ENGAGE] = WTO_AI_BHV_DUEL_PUSH + 0.12 * max(0.0, c.temper) + WTO_AI_BHV_TARGET_VALUE_W * c.targetValue
    else
      s[WTO_BHV_ENGAGE] = WTO_AI_BHV_ENGAGE + WTO_AI_BHV_URGENCY_W * urgentF + WTO_AI_BHV_TARGET_VALUE_W * c.targetValue
  let halting = slot.tactics.behavior == WTO_BHV_HALT && slot.tactics.state == WTO_STATE_SHORT_HALT
  let canHalt = c.turnWanted || ((c.haltWanted || halting) && now >= slot.tactics.shortHaltCooldownUntil)
  if c.saclosGuiding
    s[WTO_BHV_HALT] = 0.96
  elif canHalt && c.stopRangeOk
    let crossfire = float(max(0, c.aimingCount - 1))
    let near = c.nearThreat || c.distTarget <= WTO_AI_PERC_NEAR_AWARE_M
    s[WTO_BHV_HALT] = max(0.82, WTO_AI_BHV_HALT + (near ? WTO_AI_BHV_NEAR_HALT_BONUS : 0.0)) - WTO_AI_BHV_CROSSFIRE * crossfire
  let coverRetry = now - slot.tactics.coverFailedAt >= WTO_AI_BHV_COVER_RETRY_SEC
  let holdCoverReload = slot.tactics.state == WTO_STATE_COVER_RELOAD && (slot.fire.reloading || (now - slot.tactics.stateEnteredAt) < 1.6)
  let reloadThreat = slot.fire.reloading && (c.hasTarget || slot.focus.visible || c.remembered || c.wantCoverAdv) && !(c.canPush && c.distTarget <= 70.0)
  if !c.saclosGuiding
    if c.peekingOut
      s[WTO_BHV_COVER] = 0.86
    elif holdCoverReload
      s[WTO_BHV_COVER] = 0.85
    elif !slot.spec.isAutocannon && coverRetry && (reloadThreat || c.outgunnedHide)
      let cfBonus = 0.08 * float(max(0, c.aimingCount - 1))
      s[WTO_BHV_COVER] = WTO_AI_BHV_COVER + WTO_AI_BHV_COVER_DANGER_W * min(1.0, c.topDanger) + cfBonus - 0.12 * c.temper
  if c.clearLofActive
    s[WTO_BHV_REPOSITION] = 0.88
  elif c.stale || slot.tactics.repositionActive
    s[WTO_BHV_REPOSITION] = WTO_AI_BHV_REPOSITION
  elif c.hasUnseen && c.wantSeek
    s[WTO_BHV_REPOSITION] = WTO_AI_BHV_UNSEEN_SEEK + 0.12 * max(0.0, c.temper)
  if c.holdReason != WTO_HOLD_NONE
    s[WTO_BHV_HOLD] = c.holdReason == WTO_HOLD_AMBUSH ? (WTO_AI_BHV_HOLD + 0.05) : WTO_AI_BHV_HOLD
  let hardJam = slot.crowd.nearestAllyDistM < 7.0 && abs(slot.drive.lastVFwd) < 1.5
  let pileup = slot.crowd.nearPersonalCount >= 2 && slot.crowd.nearestAllyDistM < 9.5
  if c.crowded && !c.saclosGuiding && (!(c.selfDefense && c.hasTarget) || hardJam)
    s[WTO_BHV_DISPERSE] = (hardJam || pileup) ? 0.84 : WTO_AI_BHV_DISPERSE
  wto_bhv_apply_transit(c, slot, s)
  for i in range(WTO_BHV_COUNT)
    s[i] = clamp(s[i], 0.0, 1.0)

def private wto_bhv_best(s : float[9] const&; skip : int; var bestScore, secondScore : float&; var second : int&) : int
  var best = WTO_BHV_ADVANCE
  bestScore = -1.0
  secondScore = -1.0
  second = -1
  for i in range(WTO_BHV_COUNT)
    if i != skip
      if s[i] > bestScore
        secondScore = bestScore
        second = best
        bestScore = s[i]
        best = i
      elif s[i] > secondScore
        secondScore = s[i]
        second = i
  return best

def private wto_bhv_hold_sec(bhv : int) : float
  return bhv == WTO_BHV_ADVANCE ? WTO_AI_BHV_ADVANCE_HOLD_SEC : (bhv == WTO_BHV_ENGAGE ? WTO_AI_BHV_ENGAGE_HOLD_SEC : (bhv == WTO_BHV_HALT ? WTO_AI_BHV_HALT_HOLD_SEC : (bhv == WTO_BHV_COVER ? WTO_AI_BHV_COVER_HOLD_SEC : (bhv == WTO_BHV_REPOSITION ? WTO_AI_BHV_REPOSITION_HOLD_SEC : (bhv == WTO_BHV_HOLD ? WTO_AI_BHV_POST_HOLD_SEC : (bhv == WTO_BHV_DISPERSE ? WTO_AI_BHV_DISPERSE_HOLD_SEC : 0.0))))))

// The retreat/peek-transition action owns movement until transition or timeout.
[never_inline]
def public wto_bhv_choose(now : float; c : WtoBhvCtx const&; force : bool; var slot : WtoBotSlot&)
  assume tac = slot.tactics
  let transitSwitch = c.transitBypass || (c.inTransit && !c.selfDefense && slot.order.role != WTO_CMD_RESERVE && slot.fire.reloading && !slot.spec.isAutocannon)
  if !force && !transitSwitch && tac.behavior == WTO_BHV_COVER && !c.saclosGuiding && (tac.state == WTO_STATE_RETREAT_COVER || c.readyToPeek)
    return
  let emergency = slot.perceive.lastDamagedAt > tac.scoredDamageAt || (c.nearThreat && !tac.scoredNearThreat) || c.aimingCount >= 2
  let urgentHalt = !c.transitBypass && (((c.haltWanted || c.turnWanted) && c.stopRangeOk && now >= tac.shortHaltCooldownUntil && tac.behavior != WTO_BHV_HALT && tac.behavior != WTO_BHV_COVER) || (c.saclosGuiding && tac.behavior != WTO_BHV_HALT))
  let urgentLof = !c.transitBypass && c.clearLofActive && tac.behavior != WTO_BHV_REPOSITION
  let urgentDisperse = c.crowded && slot.crowd.nearestAllyDistM < 7.0 && abs(slot.drive.lastVFwd) < 1.5 && tac.behavior != WTO_BHV_DISPERSE
  let due = force || emergency || urgentHalt || urgentLof || urgentDisperse || now >= tac.nextScoreAt || c.hasTarget != tac.scoredHasTarget || slot.fire.reloading != tac.scoredReloading || c.peekingOut || (transitSwitch && tac.behavior != WTO_BHV_ADVANCE)
  if !due
    return
  tac.nextScoreAt = now + WTO_AI_BHV_SCORE_SEC
  tac.scoredHasTarget = c.hasTarget
  tac.scoredReloading = slot.fire.reloading
  tac.scoredNearThreat = c.nearThreat
  tac.scoredDamageAt = slot.perceive.lastDamagedAt
  var s : float[9]
  wto_bhv_scores(now, c, slot, s)
  var bestScore = 0.0
  var secondScore = 0.0
  var second = -1
  let best = wto_bhv_best(s, force ? tac.behavior : -1, bestScore, secondScore, second)
  let cur = tac.behavior
  let curScore = s[cur]
  tac.behaviorScore = curScore
  if best == cur || bestScore <= 0.0
    return
  let held = (now - tac.behaviorSince) < wto_bhv_hold_sec(cur)
  let urgentSwitch = (urgentHalt && best == WTO_BHV_HALT) || (urgentLof && best == WTO_BHV_REPOSITION) || (urgentDisperse && best == WTO_BHV_DISPERSE) || (transitSwitch && best == WTO_BHV_ADVANCE)
  if !force && !urgentSwitch && curScore > 0.0 && held && !emergency && bestScore < curScore + WTO_AI_BHV_SWITCH_MARGIN
    return
  if WTO_AI_DIAG_TELEMETRY
    let secondName = second >= 0 ? wto_bhv_name(second) : "-"
    print("WTO_AI|BEHAVIOR|t={now}|eid={uint(slot.eid)}|from={wto_bhv_name(cur)}|to={wto_bhv_name(best)}|score={bestScore}|cur={curScore}|second={secondName}:{secondScore}|force={force}\n")
  tac.behavior = best
  tac.behaviorScore = bestScore
  tac.behaviorSince = now

// A behavior that is not scored (repair, ridge withdrawal) took over this tick.
def public wto_bhv_take_over(now : float; bhv : int; var slot : WtoBotSlot&)
  assume tac = slot.tactics
  if tac.behavior != bhv
    if WTO_AI_DIAG_TELEMETRY
      print("WTO_AI|BEHAVIOR|t={now}|eid={uint(slot.eid)}|from={wto_bhv_name(tac.behavior)}|to={wto_bhv_name(bhv)}|score=1|cur=0|second=-:0|force=true\n")
    tac.behavior = bhv
    tac.behaviorSince = now
  tac.behaviorScore = 1.0
  tac.nextScoreAt = now
