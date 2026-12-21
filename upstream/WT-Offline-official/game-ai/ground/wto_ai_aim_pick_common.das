// The point on the engaged target the bot aims at (decision layer design 6.2). A player picks a spot
// on what is exposed and, when hits there do not kill, tries another. The bot keeps one exposed
// sample of the target as an offset in the target's hull frame (so it follows the target), aims
// fireControl.aimPickBlend of the way from the centre of the exposed samples towards it, and moves
// to another exposed sample after aimSwitchAfterHits hits or aimSwitchAfterShots shots (bursts for
// an autocannon) there without a kill, or when the part is no longer exposed. Runs right after the
// perception tick has bound the target; the fire channel aims at perceive.visibleAimPt.
options indenting = 2
options no_global_heap = true
module wto_ai_aim_pick_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_world_common
require %appGame.wtoai.wto_ai_sight_common

def private wto_aim_hash(a, b : uint; c : int) : uint
  var h = a * 2654435761u + b * 40503u + uint(c) * 2246822519u
  h = h ^ (h >> 15u)
  h = h * 2246822519u
  return h ^ (h >> 13u)

def public wto_aim_to_local(tgt : WtoUnitSnap const&; p : float3) : float3
  let rel = p - tgt.pos
  return float3(dot(rel, tgt.hullFwd), rel.y, dot(rel, tgt.hullLeft))

def public wto_aim_to_world(tgt : WtoUnitSnap const&; off : float3) : float3
  return tgt.pos + tgt.hullFwd * off.x + float3(0.0, off.y, 0.0) + tgt.hullLeft * off.z

// The exposed sample nearest to `p`, and its distance.
def private wto_aim_nearest(p : WtoPerceiveState const&; at : float3; var outDist : float&) : int
  var best = -1
  outDist = 1.0e9
  for k in range(p.visSampleCount)
    let d = length(p.visSamples[k] - at)
    if d < outDist
      outDist = d
      best = k
  return best

def private wto_aim_reset(eid : EntityId; epoch : int; var a : WtoAimPick&)
  a.targetEid = eid
  a.hasOff = false
  a.hitsHere = 0
  a.epochAtPick = epoch
  a.switches = 0
  a.weakCount = 0
  a.weakIndex = 0
  a.weakNextAt = -100.0
  a.weakBulletIdx = -1
  a.weakTurretNo = -1
  a.weakHullFwd = float3(0.0, 0.0, 0.0)
  a.weakSpeedMps = 0.0
  a.weakMassKg = 0.0
  a.weakCaliberM = 0.0

[never_inline]
def public wto_aim_pick_update(world : WtoWorldSnap const&; var slot : WtoBotSlot&)
  assume p = slot.perceive
  assume a = slot.aimPick
  let epoch = slot.trigger.biasEpoch
  if a.targetEid != p.targetEid
    wto_aim_reset(p.targetEid, epoch, a)
  let idx = wto_world_find_unit(world, p.targetEid)
  if idx < 0 || p.targetIsAir || WTO_AI_FC_AIM_PICK_BLEND <= 0.0
    return
  assume tgt = world.units[idx]
  let spent = a.hitsHere >= WTO_AI_FC_AIM_SWITCH_HITS || (epoch - a.epochAtPick) >= WTO_AI_FC_AIM_SWITCH_SHOTS
  // Live damage-model candidates take precedence over the coarse exposed-sample fallback.
  // Every tick the active candidate must stay near an exposed sample and pass its own visual
  // line check; hidden candidates are skipped in favour of the next visible one.
  if WTO_AI_FC_WEAK_POINT_AIM && a.weakCount > 0 && a.weakIndex >= 0 && a.weakIndex < a.weakCount
    let selfIdx = wto_world_find_unit(world, slot.eid)
    let eyePos = selfIdx >= 0 ? world.units[selfIdx].pos + float3(0.0, slot.spec.eyeHeightM, 0.0) : tgt.pos
    let startIdx = a.weakIndex
    for attempt in range(a.weakCount)
      let wi = (startIdx + attempt) % a.weakCount
      let wp = wto_aim_to_world(tgt, a.weakOff[wi])
      var weakDist = 1.0e9
      let weakNear = wto_aim_nearest(p, wp, weakDist)
      if weakNear >= 0 && weakDist <= WTO_AI_FC_AIM_PICK_KEEP_M * 2.0 && wto_sight_visual_clear(world, slot.eid, p.targetEid, eyePos, wp) == WTO_BLOCK_NONE
        if spent
          a.switches++
          a.hitsHere = 0
          a.epochAtPick = epoch
          if a.weakCount > 1
            a.weakIndex = (wi + 1) % a.weakCount
          else
            a.weakIndex = wi
        else
          a.weakIndex = wi
        a.localOff = a.weakOff[a.weakIndex]
        a.hasOff = true
        p.visibleAimPt = wto_aim_to_world(tgt, a.weakOff[a.weakIndex])
        return
    a.weakCount = 0
    a.weakIndex = 0
  if p.visSampleCount < 2
    return
  var heldDist = 1.0e9
  let held = a.hasOff ? wto_aim_nearest(p, wto_aim_to_world(tgt, a.localOff), heldDist) : -1
  var pick = held
  if held < 0 || heldDist > WTO_AI_FC_AIM_PICK_KEEP_M || spent
    if spent
      a.switches++
    let count = p.visSampleCount
    let h = wto_aim_hash(uint(slot.eid), uint(p.targetEid), a.switches)
    pick = held >= 0 ? (held + 1 + int(h % uint(count - 1))) % count : int(h % uint(count))
    a.localOff = wto_aim_to_local(tgt, p.visSamples[pick])
    a.hasOff = true
    a.hitsHere = 0
    a.epochAtPick = epoch
  p.visibleAimPt = lerp(p.visibleAimPt, p.visSamples[pick], WTO_AI_FC_AIM_PICK_BLEND)
