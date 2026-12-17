// Threats measured by this bot. Near and mid visual contacts can enter before confirmation.
// Danger falls with distance and rises steeply inside threat.closeRangeM (revision plan 4.6): a
// close enemy can turn its gun at any moment, so not aiming at the bot discounts it less there.
options indenting = 2
options no_global_heap = true
module wto_ai_threat_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_world_common

// The enemy hit the bot within hitMemorySec (the last attacker, or any tracked one).
def public wto_threat_hit_recently(now : float; eid : EntityId; p : WtoPerceiveState const&) : bool
  if p.lastOffenderEid == eid && now - p.lastDamagedAt <= WTO_AI_THREAT_HIT_MEMORY_SEC
    return true
  for i in range(WTO_MAX_EXPOSURE_TRACKS)
    if p.expEids[i] == eid
      return now - p.expHitAt[i] <= WTO_AI_THREAT_HIT_MEMORY_SEC
  return false

// The enemy's gun (or hull when unknown) points within aimConeDeg of the bot, or it hit the bot.
def private wto_threat_aiming(now : float; myPos : float3; u : WtoUnitSnap const&; p : WtoPerceiveState const&) : bool
  if wto_threat_hit_recently(now, u.eid, p)
    return true
  let toMe = wto_xz_normalize(myPos - u.pos, u.hullFwd)
  let aimDir = u.hasGun ? wto_xz_normalize(u.gunDir, u.hullFwd) : u.hullFwd
  return dot(aimDir, toMe) >= cos(WTO_AI_THREAT_AIM_CONE_DEG * WTO_DEG_TO_RAD)

def private wto_threat_score(now, dist : float; aiming : bool; eid : EntityId; p : WtoPerceiveState const&) : float
  let close = clamp(1.0 - dist / WTO_AI_THREAT_CLOSE_RANGE_M, 0.0, 1.0)
  var danger = 1.0 / (1.0 + dist / WTO_AI_THREAT_RANGE_SCALE_M) + WTO_AI_THREAT_CLOSE_W * close * close
  if !aiming
    danger *= lerp(WTO_AI_THREAT_NOT_AIMING_MUL, WTO_AI_THREAT_CLOSE_NOT_AIMING_MUL, close)
  if wto_threat_hit_recently(now, eid, p)
    danger *= WTO_AI_THREAT_HIT_MUL
  return danger

// The same danger model ranks visible targets at every distance.
def public wto_threat_observed_danger(now : float; eye : float3; u : WtoUnitSnap const&; p : WtoPerceiveState const&) : float
  let dist = sqrt(wto_xz_dist_sq(eye, u.pos))
  return wto_threat_score(now, dist, wto_threat_aiming(now, eye, u, p), u.eid, p)

[never_inline]
def private wto_threat_add(now : float; myPos : float3; u : WtoUnitSnap const&; track : int; var slot : WtoBotSlot&)
  assume tt = slot.threat
  assume p = slot.perceive
  assume e = tt.entries[tt.count]
  e.eid = u.eid
  e.seesMe = p.expSeenAt[track] >= now
  e.seen = e.seesMe && p.expScore[track] >= 0.999
  e.pos = p.expPos[track]
  e.dist = sqrt(wto_xz_dist_sq(myPos, e.pos))
  e.aiming = wto_threat_aiming(now, myPos, u, p)
  e.danger = wto_threat_score(now, e.dist, e.aiming, u.eid, p)
  if !e.seen
    e.danger *= WTO_AI_THREAT_DISCOVERED_MUL
  if !e.seesMe
    e.danger *= WTO_AI_THREAT_UNSEEN_MUL
  if tt.topIdx < 0 || e.danger > tt.entries[tt.topIdx].danger
    tt.topIdx = tt.count
  if e.seesMe && (tt.topVisibleIdx < 0 || e.danger > tt.entries[tt.topVisibleIdx].danger)
    tt.topVisibleIdx = tt.count
  tt.count++

// Per perception tick, right after wto_perceive_update.
[never_inline]
def public wto_threat_update(world : WtoWorldSnap const&; now : float; myPos : float3; var slot : WtoBotSlot&)
  slot.threat = WtoThreatTable()
  assume p = slot.perceive
  for k in range(WTO_MAX_EXPOSURE_TRACKS)
    if !p.expEids[k]
      continue
    let awareness = max(WTO_AI_PERC_NEAR_AWARE_M, WTO_AI_PERC_MID_AWARE_M)
    let fresh = p.expSeenAt[k] >= now && wto_xz_dist_sq(myPos, p.expPos[k]) <= wto_sq(awareness)
    if p.expScore[k] < WTO_AI_PERC_DISCOVER_SCORE && !fresh
      continue
    let uIdx = wto_world_find_unit(world, p.expEids[k])
    if uIdx >= 0 && world.units[uIdx].isAlive && !world.units[uIdx].isAir
      wto_threat_add(now, myPos, world.units[uIdx], k, slot)

// Danger of `eid` in the bot's table; 0 when it is not there.
def public wto_threat_danger_of(slot : WtoBotSlot const&; eid : EntityId) : float
  for i in range(slot.threat.count)
    if slot.threat.entries[i].eid == eid
      return slot.threat.entries[i].danger
  return 0.0
