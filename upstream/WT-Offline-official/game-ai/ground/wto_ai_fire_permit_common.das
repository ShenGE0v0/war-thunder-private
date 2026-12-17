// Main weapon fire permission before the barrel safety checks: hit probability against the
// threshold, barrel settling, readiness and the long-range window for a single-shot gun, burst
// timing for an automatic gun. The game (wto_ai_fire_gate_common) and the simulator then check the
// fired barrels and fire; both note the shot here.
options indenting = 2
options no_global_heap = true
module wto_ai_fire_permit_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_trigger_common
require %appGame.wtoai.wto_ai_fire_budget_common
require %appGame.wtoai.wto_ai_missile_types_common

[never_inline]
def private wto_permit_track_aim(now : float; offset : float3; target : EntityId;
                                 aligned, close : bool; var fc : WtoFireState&)
  let age = now - fc.prevAimAt
  let sameTrack = target == fc.aimTargetEid && age >= 0.0 && age <= WTO_AI_TACTICS_TICK_SEC
  if !sameTrack || age > 0.0
    // Compare offsets so steady tracking can pass while the turret is turning.
    fc.aimDriftDegSec = sameTrack && age > 0.0 ? length(offset - fc.prevAimOffset) * WTO_RAD_TO_DEG / age : 0.0
    fc.prevAimOffset = offset
    fc.prevAimAt = now
    fc.aimTargetEid = target
  let settled = sameTrack && aligned && (close || fc.aimDriftDegSec <= WTO_AI_FC_BARREL_SETTLE_DEG_SEC)
  fc.lastAligned = settled
  if !sameTrack
    fc.settleHoldSec = 0.0
  elif settled
    fc.settleHoldSec += age
  else
    fc.settleHoldSec = max(0.0, fc.settleHoldSec - age)

[never_inline]
def public wto_permit_log_deny(now, distXZ : float; reason, blk : int; var slot : WtoBotSlot&)
  assume fc = slot.fire
  assume tr = slot.trigger
  let changed = fc.lastDenyReason != reason || fc.lastDenyBlock != blk
  fc.lastDenyReason = reason
  fc.lastDenyBlock = blk
  if reason == WTO_DENY_MUZZLE_HARD || reason == WTO_DENY_ARC_HARD
    fc.hardUnblockPending = true
  let logged = reason >= WTO_DENY_HIT_PROB && reason != WTO_DENY_BURST_PAUSE
  if WTO_AI_DIAG_TELEMETRY && logged && (changed || (now - fc.lastDenyLogAt) >= 4.0)
    fc.lastDenyLogAt = now
    print("WTO_AI|DENY|eid={uint(slot.eid)}|reason={reason}|block={blk}|dist={distXZ}|p={tr.hitProb}|pAligned={tr.hitProbAligned}|thr={tr.threshold}|wantV={tr.wantSpeedMps}|err={fc.lastAimErrDeg}|drift={fc.aimDriftDegSec}\n")

// Aim error and hit probability of this frame; `withinTraverse` tells whether the mount can aim
// without the hull turning. Returns whether the hit probability reaches the threshold.
[never_inline]
def private wto_permit_evaluate(world : WtoWorldSnap const&; now, distXZ, speedMps : float; myPos, liveDir, wishDir : float3;
                               var slot : WtoBotSlot&; var withinTraverse : bool&) : bool
  assume fc = slot.fire
  fc.lastAimErrDeg = acos(clamp(dot(liveDir, wishDir), -1.0, 1.0)) * WTO_RAD_TO_DEG
  let turnDegSec = abs(slot.drive.omegaYawRad) * WTO_RAD_TO_DEG
  withinTraverse = fc.mountCanAim && fc.hullAimTarget == INVALID_ENTITY_ID
  return wto_trig_evaluate(world, now, myPos, speedMps, turnDegSec, distXZ, wto_trig_aim_error(liveDir, wishDir), slot)

def private wto_permit_needs_long_window(distXZ : float; slot : WtoBotSlot const&) : bool
  if slot.spec.hasLaserRf
    return false
  let longRangeM = min(WTO_AI_FC_LONG_RANGE_M, slot.spec.effectiveRangeM * 0.72)
  return distXZ > longRangeM && slot.perceive.goodLosSec < WTO_AI_FC_LONG_WINDOW_SEC

def private wto_primary_guided(slot : WtoBotSlot const&) : bool
  assume fc = slot.fire
  let legacy = slot.spec.isGuidedAtgm && (fc.activeDragCx <= 0.01 || slot.spec.isPureLauncher)
  return fc.activeGuidance == WTO_GUIDANCE_SACLOS || (fc.activeGuidance == WTO_GUIDANCE_NONE && legacy)

// Check the single-shot firing conditions before scheduling the barrel checks.
[never_inline]
def private wto_permit_single(now, distXZ : float; liveDir, wishDir : float3; probOk, withinTraverse : bool;
                              var slot : WtoBotSlot&) : int
  assume fc = slot.fire
  let close = distXZ <= WTO_AI_FC_CLOSE_RANGE_M
  wto_permit_track_aim(now, liveDir - wishDir, slot.perceive.targetEid, withinTraverse && probOk, close, fc)
  let reqHold = close ? WTO_AI_FC_CLOSE_SETTLE_HOLD_SEC : WTO_AI_FC_SETTLE_HOLD_SEC
  if !withinTraverse
    return WTO_DENY_TRAVERSE
  let guidanceBusy = wto_primary_guided(slot) && now < fc.missileInFlightUntil
  if !fc.gunReady || now < fc.cartridgeReloadUntil || guidanceBusy || (now - fc.lastShotAt) < WTO_AI_FC_MIN_SHOT_INTERVAL_SEC
    return WTO_DENY_NOT_READY
  if wto_permit_needs_long_window(distXZ, slot)
    return WTO_DENY_LONG_WINDOW
  if !probOk
    // Only the barrel still swinging onto the target, or the shot itself not good enough.
    return slot.trigger.hitProbAligned >= slot.trigger.threshold ? WTO_DENY_AIM_ERR : WTO_DENY_HIT_PROB
  if !fc.lastAligned || fc.settleHoldSec < reqHold
    return WTO_DENY_SETTLE
  return WTO_DENY_OK

// A running burst uses a wider aim window. Start its timer only after the first shot is issued.
[never_inline]
def private wto_permit_burst(now, distXZ : float; withinTraverse : bool; slot : WtoBotSlot const&;
                             var startsBurst : bool&) : int
  assume fc = slot.fire
  assume tr = slot.trigger
  if !withinTraverse
    return WTO_DENY_TRAVERSE
  if !fc.gunReady
    return WTO_DENY_NOT_READY
  if wto_permit_needs_long_window(distXZ, slot)
    return WTO_DENY_LONG_WINDOW
  let inBurst = now < tr.burstUntil
  let slack = inBurst ? tr.aimSlackDeg * WTO_AI_FC_BURST_HOLD_SLACK_MUL : tr.aimSlackDeg
  let deny = wto_trig_burst_gate(now, fc.lastAimErrDeg <= slack, tr.burstUntil, tr.burstPauseUntil)
  startsBurst = deny == WTO_DENY_OK && !inBurst
  return deny

[never_inline]
def public wto_permit_primary(world : WtoWorldSnap const&; now, distXZ, speedMps : float;
                              myPos, liveDir, wishDir : float3; slotIndex : int; var slot : WtoBotSlot&;
                              var fireBudget : WtoFireBudget&; var startsBurst : bool&) : bool
  var withinTraverse = false
  let probOk = wto_permit_evaluate(world, now, distXZ, speedMps, myPos, liveDir, wishDir, slot, withinTraverse)
  startsBurst = false
  var deny = WTO_DENY_OK
  if slot.spec.isAutocannon
    deny = wto_permit_burst(now, distXZ, withinTraverse, slot, startsBurst)
  else
    deny = wto_permit_single(now, distXZ, liveDir, wishDir, probOk, withinTraverse, slot)
  if deny == WTO_DENY_OK && !wto_fire_budget_take(slotIndex, WTO_FIRE_CHECK_PRIMARY, slot, fireBudget)
    deny = WTO_DENY_BUDGET
  if deny != WTO_DENY_OK
    wto_permit_log_deny(now, distXZ, deny, WTO_BLOCK_NONE, slot)
  return deny == WTO_DENY_OK

// Bookkeeping of a fired main weapon shot.
[never_inline]
def public wto_permit_note_shot(now, distXZ, speedMps : float; burstStarted : bool; var slot : WtoBotSlot&)
  assume fc = slot.fire
  let firstOfBurst = !slot.spec.isAutocannon || (now - fc.lastShotAt) > 0.5
  fc.lastShotAt = now
  fc.pendingShotConfirm = true
  fc.pendingShotAt = now
  if !slot.spec.isAutocannon
    slot.nextTacticsAt = now
    slot.nextNavAt = now
  fc.lastDenyReason = WTO_DENY_OK
  fc.lastDenyBlock = WTO_BLOCK_NONE
  fc.hardUnblockPending = false
  fc.shotErrSumDeg += fc.lastAimErrDeg
  fc.maxShotErrDeg = max(fc.maxShotErrDeg, fc.lastAimErrDeg)
  if !slot.spec.isAutocannon
    fc.settleHoldSec = 0.0
    slot.trigger.biasEpoch++
    if slot.spec.primaryCartridge > 1
      fc.cartridgeFired++
      if fc.cartridgeFired >= slot.spec.primaryCartridge
        fc.cartridgeFired = 0
        fc.cartridgeReloadUntil = now + max(4.0, slot.spec.reloadSec)
    if wto_primary_guided(slot)
      fc.missileInFlightUntil = now + min(8.0, distXZ / max(180.0, fc.activeSpeedMps) + 0.6)
      fc.saclosGroup = WTO_FIRE_CHECK_PRIMARY
      fc.saclosTargetEid = slot.perceive.targetEid
      fc.saclosAimPt = slot.perceive.visibleAimPt
  elif burstStarted
    wto_trig_start_burst(now, slot.trigger.burstUntil, slot.trigger.burstPauseUntil)
    slot.trigger.biasEpoch++
  if WTO_AI_DIAG_TELEMETRY && firstOfBurst
    print("WTO_AI|SHOT|eid={uint(slot.eid)}|tgt={uint(slot.perceive.targetEid)}|dist={distXZ}|spd={speedMps}|p={slot.trigger.hitProb}|thr={slot.trigger.threshold}|v0={fc.activeSpeedMps}|err={fc.lastAimErrDeg}\n")
