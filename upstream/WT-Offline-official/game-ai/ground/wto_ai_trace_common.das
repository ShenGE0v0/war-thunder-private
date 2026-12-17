// Replay trace for the ground AI viewer (apps/ai-lab), written every diagnostics.traceIntervalSec:
//   WTO_AI|TRACE_CAP  capture zones (position, radius, owner, progress)
//   WTO_AI|TRACE_U    every ground unit, bots and players alike (position, hull attitude, gun
//                     direction, speed)
//   WTO_AI|TRACE_B    every bot's decision state (order, behavior, targets, focus, turret,
//                     observation and held belief direction, trigger)
// and as they happen: WTO_AI|UNIT (a ground unit's model and hull size when it first appears),
// WTO_AI|HIT (part damage with its offender) and WTO_AI|DEATH.
// Positions are whole metres, headings whole degrees of atan2(z, x) in world space.
// The simulator writes the same lines, so this module uses no engine module.
options indenting = 2
options no_global_heap = true
module wto_ai_trace_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common

def private wto_tr_m(v : float) : int
  return int(floor(v + 0.5))

def private wto_tr_yaw(dir : float3) : int
  return int(floor(atan2(dir.z, dir.x) * WTO_RAD_TO_DEG + 0.5))

def private wto_tr_b(flag : bool) : int
  return flag ? 1 : 0

def private wto_tr_is_bot(bots : WtoBotSlot[64] const&; eid : EntityId) : int
  for i in range(WTO_MAX_BOTS)
    if bots[i].used && bots[i].eid == eid
      return 1
  return 0

def private wto_tr_pitch(dir : float3) : int
  return int(floor(asin(clamp(dir.y, -1.0, 1.0)) * WTO_RAD_TO_DEG + 0.5))

// The world refresh reads every gun on the frames this returns true.
def public wto_trace_is_due(now, nextAt : float) : bool
  return WTO_AI_TRACE_ENABLED && now >= nextAt

// True when this frame writes a trace sample; then the capture zones and all ground units are
// written at once, and the pipeline adds one TRACE_B line per bot.
[never_inline]
def public wto_trace_tick(world : WtoWorldSnap const&; now : float; bots : WtoBotSlot[64] const&;
                          var nextAt : float&) : bool
  if !wto_trace_is_due(now, nextAt)
    return false
  nextAt = now + WTO_AI_TRACE_SEC
  for c in range(world.capCount)
    assume z = world.caps[c]
    print("WTO_AI|TRACE_CAP|t={now}|idx={c}|x={wto_tr_m(z.center.x)}|z={wto_tr_m(z.center.z)}|r={wto_tr_m(z.radius)}|owner={z.ownerArmy}|prog={z.progress}\n")
  for i in range(world.unitCount)
    assume u = world.units[i]
    if !u.isGround
      continue
    let bot = wto_tr_is_bot(bots, u.eid)
    // hp: hull pitch, nose up positive; hr: roll, left side up positive; gy, gp: gun world yaw
    // and pitch, 9999 when the gun was not read.
    let gy = u.hasGun ? wto_tr_yaw(u.gunDir) : 9999
    let gp = u.hasGun ? wto_tr_pitch(u.gunDir) : 9999
    print("WTO_AI|TRACE_U|t={now}|eid={uint(u.eid)}|army={u.army}|bot={bot}|human={wto_tr_b(u.isHuman)}|alive={wto_tr_b(u.isAlive)}|x={wto_tr_m(u.pos.x)}|y={wto_tr_m(u.pos.y)}|z={wto_tr_m(u.pos.z)}|yaw={wto_tr_yaw(u.hullFwd)}|v={length(u.vel)}|shoot={wto_tr_b(u.isShooting)}|light={wto_tr_b(u.isLightTag)}|hp={wto_tr_pitch(u.hullFwd3)}|hr={wto_tr_pitch(u.hullLeft)}|gy={gy}|gp={gp}\n")
  return true

def private wto_tr_threat_eid(slot : WtoBotSlot const&; idx : int) : uint
  return idx >= 0 && idx < slot.threat.count ? uint(slot.threat.entries[idx].eid) : 0u

// The thing the turret aims at: the engaged target or the focus it looks at; 0 otherwise.
def private wto_tr_look_eid(slot : WtoBotSlot const&) : uint
  let why = slot.turret.lookReason
  if why == WTO_LOOK_ENGAGE
    return uint(slot.perceive.targetEid)
  if why == WTO_LOOK_THREAT || why == WTO_LOOK_MEMORY
    return uint(slot.turret.lookEid)
  return 0u

// The belief direction the turret holds, 9999 when none.
def private wto_tr_hold_yaw(o : WtoObserveState const&) : int
  if o.holdIdx < 0 || o.beliefWeight[o.holdIdx] <= 0.0
    return 9999
  return int(floor(o.beliefYaw[o.holdIdx] * WTO_RAD_TO_DEG + 0.5))

[never_inline]
def public wto_trace_bot(now : float; slot : WtoBotSlot const&)
  assume o = slot.order
  assume tac = slot.tactics
  assume p = slot.perceive
  assume tr = slot.trigger
  let gx = o.valid ? wto_tr_m(o.goalPos.x) : 0
  let gz = o.valid ? wto_tr_m(o.goalPos.z) : 0
  let gun = slot.fire.hasBarrelSight ? wto_tr_yaw(slot.fire.barrelSight) : 9999
  let topEid = wto_tr_threat_eid(slot, slot.threat.topIdx)
  let topVis = wto_tr_threat_eid(slot, slot.threat.topVisibleIdx)
  print("WTO_AI|TRACE_B|t={now}|eid={uint(slot.eid)}|cls={slot.spec.role}|ord={wto_tr_b(o.valid)}|cmd={o.role}|urg={o.urgency}|cap={o.capIndex}|lane={o.laneId}|gx={gx}|gz={gz}|bhv={tac.behavior}|bs={tac.behaviorScore}|st={tac.state}|wantV={tac.desiredSpeedMps}|vf={slot.drive.lastVFwd}|rev={wto_tr_b(tac.reverseTravel)}|tgt={uint(p.targetEid)}|los={wto_tr_b(p.hasClearLos)}|threats={slot.threat.count}|top={topEid}|topVis={topVis}|look={wto_tr_look_eid(slot)}|why={slot.turret.lookReason}|wish={wto_tr_yaw(slot.turret.wishDir)}|gun={gun}|ready={wto_tr_b(slot.fire.gunReady)}|reload={wto_tr_b(slot.fire.reloading)}|deny={slot.fire.lastDenyReason}|nativeAim={wto_tr_b(slot.fire.nativeAimActive)}|p={tr.hitProb}|thr={tr.threshold}|reqV={tr.wantSpeedMps}|focus={uint(slot.focus.eid)}|obs={wto_tr_yaw(slot.observe.dir)}|hold={wto_tr_hold_yaw(slot.observe)}|duel={tac.duel.choice}\n")

// Part damage on any unit with its offender, so the viewer can draw who hit whom and the last
// offender before a death. `dropped` tells whether the part lost hit points.
def public wto_trace_hit(now : float; victim, offender : EntityId; pos : float3; damage : float; damageType : int; dropped : bool)
  if WTO_AI_TRACE_ENABLED
    print("WTO_AI|HIT|t={now}|eid={uint(victim)}|off={uint(offender)}|x={wto_tr_m(pos.x)}|z={wto_tr_m(pos.z)}|dmg={damage}|type={damageType}|drop={wto_tr_b(dropped)}\n")

// A ground unit's model (the game's unit name) and hull half length and width, once when it first
// appears; the lab takes real line-ups and model shapes from it.
def public wto_trace_unit(now : float; eid : EntityId; army : int; name : string; halfLen, halfWid : float; human : bool)
  if WTO_AI_TRACE_ENABLED
    print("WTO_AI|UNIT|t={now}|eid={uint(eid)}|army={army}|name={name}|hl={halfLen}|hw={halfWid}|human={wto_tr_b(human)}\n")

def public wto_trace_death(now : float; eid : EntityId; army : int; pos : float3)
  if WTO_AI_TRACE_ENABLED
    print("WTO_AI|DEATH|t={now}|eid={uint(eid)}|army={army}|x={wto_tr_m(pos.x)}|z={wto_tr_m(pos.z)}\n")
