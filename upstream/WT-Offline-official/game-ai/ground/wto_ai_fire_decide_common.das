// Fire control decisions, free of weapons and turret objects so the simulator runs them as they
// are: whether the bot engages its perceived target, whether it wants a soft shell, and where
// the turret should look. wto_ai_fire_common reads the weapons and drives the turret around them.
options indenting = 2
options no_global_heap = true
module wto_ai_fire_decide_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_world_common
require %appGame.wtoai.wto_ai_sight_common
require %appGame.wtoai.wto_ai_estimate_common
require %appGame.wtoai.wto_ai_turret_common
require %appGame.wtoai.wto_ai_trigger_common

[never_inline]
def public wto_fire_has_engagement(slot : WtoBotSlot const&) : bool
  assume p = slot.perceive
  let yielding = slot.spec.role == WTO_ROLE_SPAA && slot.tactics.state == WTO_STATE_DISABLED
  return p.hasClearLos && !!p.targetEid && !p.targetIsAir && !yielding

def public wto_fire_wants_soft(world : WtoWorldSnap const&; slot : WtoBotSlot const&) : bool
  if !slot.perceive.hasClearLos || slot.perceive.targetIsAir
    return false
  // Ground bots keep their APFSDS/anti-armour belt loaded. Switching to a soft
  // HEAT/HE round against light vehicles or SPAA threw away the primary dart.
  return false

def public wto_fire_clear_aim_tracking(var fc : WtoFireState&)
  fc.aimTargetEid = INVALID_ENTITY_ID
  fc.aimDriftDegSec = 0.0
  fc.settleHoldSec = 0.0
  fc.lastAligned = false
  fc.lastDenyReason = WTO_DENY_NO_TARGET
  fc.hardUnblockPending = false

// No shot this frame: forget the aim tracking and lift the trigger's speed request.
def public wto_fire_hold(var slot : WtoBotSlot&)
  wto_fire_clear_aim_tracking(slot.fire)
  slot.trigger.wantSpeedMps = 99.0
  slot.trigger.wantSpeedAt = -100.0

def private wto_aim_corridor_clear(world : WtoWorldSnap const&; slot : WtoBotSlot const&;
                                   muzzlePos, targetWorldPt : float3) : bool
  return wto_sight_hard_segment_blocked(world, slot.eid, slot.perceive.targetEid, muzzlePos, targetWorldPt,
    WTO_AI_FC_BALLISTIC_SWEEP_R_M, 0.35, 0.65) == WTO_BLOCK_NONE

[never_inline]
def private wto_unblock_engaged_aim(world : WtoWorldSnap const&; now : float; muzzlePos, unitVel, extrap, usedVel : float3;
                                    var distToTgt : float&; var slot : WtoBotSlot&; var aimPt, wishDir : float3&)
  assume fc = slot.fire
  assume p = slot.perceive
  let guided = wto_is_guided_missile_shot(slot.spec, fc.activeDragCx)
  let drag = guided ? 0.0 : wto_shot_drag(fc.activeDragCx, fc.activeMassKg, fc.activeCaliberM)
  let vEff = wto_est_avg_speed(fc.activeSpeedMps, drag, distToTgt)
  let tof = clamp(distToTgt / vEff, 0.0, 3.5)
  let carrierOff = guided ? float3(0.0, 0.0, 0.0) : unitVel * tof
  let hardPending = fc.hardUnblockPending && now >= fc.nextHardUnblockAt
  let aimBlocked = !wto_aim_corridor_clear(world, slot, muzzlePos, aimPt + carrierOff)
  if !hardPending && !aimBlocked
    return
  if hardPending
    fc.hardUnblockPending = false
    fc.nextHardUnblockAt = now + WTO_AI_TACTICS_TICK_SEC * 3.0
  let velLead = extrap + usedVel * tof
  let zeroClear = wto_aim_corridor_clear(world, slot, muzzlePos, p.visibleAimPt + velLead)
  if hardPending || zeroClear
    slot.trigger.biasEpoch++
  var chosenBase = p.visibleAimPt + extrap
  if !zeroClear
    for k in range(p.visSampleCount)
      if wto_aim_corridor_clear(world, slot, muzzlePos, p.visSamples[k] + velLead)
        chosenBase = p.visSamples[k] + extrap
        break
  distToTgt = wto_solve_ballistic_aim_ex(muzzlePos, unitVel, chosenBase, fc.activeSpeedMps, fc.activeDragCx,
    fc.activeMassKg, fc.activeCaliberM, false, slot, aimPt, wishDir)

// Maintains active SACLOS guidance state; clears it on expiry or target death.
def public wto_fire_guiding_saclos(world : WtoWorldSnap const&; now : float; engage : bool; var slot : WtoBotSlot&) : bool
  assume fc = slot.fire
  let idx = wto_world_find_unit(world, fc.saclosTargetEid)
  if now >= fc.missileInFlightUntil || idx < 0 || !world.units[idx].isAlive
    fc.saclosTargetEid = INVALID_ENTITY_ID
    fc.saclosGroup = -1
    fc.missileInFlightUntil = -100.0
    return false
  if engage && slot.perceive.targetEid == fc.saclosTargetEid
    let since = clamp(now - slot.perceive.lastSeenAt, 0.0, WTO_AI_EST_AIM_EXTRAP_MAX_SEC)
    fc.saclosAimPt = slot.perceive.visibleAimPt + wto_est_target_vel(slot.perceive) * since
  return true

// Returns the gun's ballistic aim. A shared turret may follow missile guidance while the gun
// still checks its own firing solution against the live barrel.
[never_inline]
def public wto_fire_decide_aim(world : WtoWorldSnap const&; now : float; engage : bool;
                               muzzlePos, unitPos, unitVel, hullFwd : float3;
                               var slot : WtoBotSlot&; var aimPt, wishDir : float3&) : float
  wto_trig_set_target(engage ? slot.perceive.targetEid : INVALID_ENTITY_ID, slot.trigger)
  var distToTgt = 9999.0
  aimPt = muzzlePos
  if engage
    assume fc = slot.fire
    let since = clamp(now - slot.perceive.lastSeenAt, 0.0, WTO_AI_EST_AIM_EXTRAP_MAX_SEC)
    let usedVel = wto_est_target_vel(slot.perceive)
    let extrap = usedVel * since
    let aimBase = slot.perceive.visibleAimPt + extrap
    distToTgt = wto_solve_ballistic_aim(muzzlePos, unitVel, aimBase, fc.activeSpeedMps, fc.activeDragCx,
                                        fc.activeMassKg, fc.activeCaliberM, slot, aimPt, wishDir)
    wto_unblock_engaged_aim(world, now, muzzlePos, unitVel, extrap, usedVel, distToTgt, slot, aimPt, wishDir)
    slot.turret.lookReason = WTO_LOOK_ENGAGE
  else
    wishDir = wto_turret_look_dir(now, muzzlePos, unitPos, hullFwd, slot)
  slot.turret.wishDir = wishDir
  return distToTgt
