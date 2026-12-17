// Where the turret points when it is not aiming at an engaged target: at the focus (not seen
// clearly yet, or out of sight for the moment), the target's exit point, its last known position,
// a directional cue, and otherwise the belief direction it holds (wto_ai_observe_common) with a
// small sway. Only a bot that believes nothing yet sways around its route. Looking around is the
// observation direction's job, not the turret's (revision plan 4.2).
options indenting = 2
options no_global_heap = true
module wto_ai_turret_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_nav_types_common
require %appGame.wtoai.wto_ai_observe_common

// Sway around the route: scanArcDeg either side of where the bot drives (or of its order goal
// when it stands), one sweep every scanPeriodSec, phase spread by entity id.
[never_inline]
def private wto_turret_scan_dir(now : float; myPos, hullFwd : float3; slot : WtoBotSlot const&) : float3
  var base = wto_xz_normalize(hullFwd, float3(1.0, 0.0, 0.0))
  if slot.tactics.desiredSpeedMps > 0.5
    base = wto_xz_normalize(slot.nav.steerDir, base)
  elif slot.order.valid
    base = wto_xz_normalize(slot.order.goalPos - myPos, base)
  let phase = now * 6.2831853 / WTO_AI_TURRET_SCAN_PERIOD_SEC + float(int(uint(slot.eid) % 16u)) * 0.4
  let yaw = atan2(base.z, base.x) + WTO_AI_TURRET_SCAN_ARC_DEG * WTO_DEG_TO_RAD * sin(phase)
  return float3(cos(yaw), 0.0, sin(yaw))

// World direction from the muzzle for the turret when it is not aiming at an engaged target. Of
// the directional cues only a hit turns the turret; sounds and allies' spots are for the
// observation view and the belief directions.
[never_inline]
def public wto_turret_look_dir(now : float; muzzlePos, myPos, hullFwd : float3; var slot : WtoBotSlot&) : float3
  assume p = slot.perceive
  assume tr = slot.turret
  assume f = slot.focus
  tr.lookEid = f.eid
  if !!f.eid && f.visible
    tr.lookReason = WTO_LOOK_THREAT
    return normalize((f.pos + float3(0.0, 1.4, 0.0)) - muzzlePos)
  let st = slot.tactics.state
  if (st == WTO_STATE_COVER_RELOAD || st == WTO_STATE_PEEK_OUT) && slot.tactics.duel.peekTargetValid
    if !!slot.tactics.duel.peekEnemyEid
      tr.lookEid = slot.tactics.duel.peekEnemyEid
    tr.lookReason = WTO_LOOK_WATCH
    return normalize((slot.tactics.duel.peekTargetPos + float3(0.0, 1.3, 0.0)) - muzzlePos)
  if !!f.eid
    tr.lookReason = WTO_LOOK_MEMORY
    return normalize((f.pos + float3(0.0, 1.4, 0.0)) - muzzlePos)
  if now < p.watchUntil
    tr.lookReason = WTO_LOOK_WATCH
    return normalize(p.watchPos - muzzlePos)
  if !!p.targetEid && (now - p.lastSeenAt) <= WTO_AI_TACTICS_MEMORY_TTL_SEC
    tr.lookReason = WTO_LOOK_MEMORY
    return normalize((p.knownPos + float3(0.0, 1.4, 0.0)) - muzzlePos)
  if now < p.alertUntil && now - p.lastDamagedAt <= WTO_HIT_CUE_SEC
    tr.lookReason = WTO_LOOK_CUE
    return float3(cos(p.alertYawRad), 0.0, sin(p.alertYawRad))
  var held = float3(1.0, 0.0, 0.0)
  if wto_observe_hold_dir(now, slot, held)
    tr.lookReason = WTO_LOOK_BELIEF
    return held
  tr.lookReason = WTO_LOOK_SCAN
  return wto_turret_scan_dir(now, myPos, hullFwd, slot)
