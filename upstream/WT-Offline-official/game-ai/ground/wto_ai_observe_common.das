// Looking around apart from the gun (revision plan 4.2, 4.3). A player keeps the turret on the
// direction enemies are expected from and looks around with free look or the commander's view.
// The bot does the same:
// - Belief directions: where it thinks enemies are, from its threats (weight = danger), allies'
//   spots (turret.radioBeliefWeight), the direction it was hit from (turret.hitBeliefWeight) and
//   the enemy side, the nearest zone it does not hold or else the enemy spawn
//   (turret.priorBeliefWeight). Directions closer than turret.beliefMergeDeg merge; a weight fades
//   over turret.beliefDecaySec once it is not renewed.
// - The turret holds the strongest belief direction (a challenger needs turret.beliefSwitchMargin
//   more weight) and sways only turret.scanArcDeg around it.
// - The observation direction, which perception uses besides the gunner's sight, sweeps
//   perception.observeSweepDeg either side of the gun while idle and stays on the gun while there
//   is a focus. Every perception.lookAroundSec, also in combat, it glances for
//   perception.lookAroundHoldSec behind the gun, left and right in turn, or at a believed threat
//   direction the gun does not cover; a sound or a hit away from the gun gets a glance at once.
//   No glance while the gun has settled on its target for a shot.
options indenting = 2
options no_global_heap = true
module wto_ai_observe_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common

def private wto_obs_yaw_dir(yaw : float) : float3
  return float3(cos(yaw), 0.0, sin(yaw))

def private wto_obs_yaw_of(dir : float3) : float
  return atan2(dir.z, dir.x)

def private wto_obs_angle(a, b : float) : float
  return abs(wto_wrap_rad(a - b))

def public wto_belief_weight(o : WtoObserveState const&; i : int; now : float) : float
  if o.beliefWeight[i] <= 0.0
    return 0.0
  return o.beliefWeight[i] * exp(-max(0.0, now - o.beliefAt[i]) / WTO_AI_TURRET_BELIEF_DECAY_SEC)

// Renews the belief direction near `yaw`, or takes the weakest place for it.
[never_inline]
def private wto_belief_add(var o : WtoObserveState&; now, yaw, weight : float)
  let merge = WTO_AI_TURRET_BELIEF_MERGE_DEG * WTO_DEG_TO_RAD
  var weakest = 0
  var weakestW = 1.0e9
  for i in range(WTO_MAX_BELIEFS)
    let w = wto_belief_weight(o, i, now)
    if w > 0.0 && wto_obs_angle(o.beliefYaw[i], yaw) <= merge
      if weight >= w
        o.beliefYaw[i] = yaw
      o.beliefWeight[i] = max(w, weight)
      o.beliefAt[i] = now
      return
    if w < weakestW
      weakestW = w
      weakest = i
  if weight > weakestW
    o.beliefYaw[weakest] = yaw
    o.beliefWeight[weakest] = weight
    o.beliefAt[weakest] = now

def private wto_belief_toward(var o : WtoObserveState&; now : float; myPos, at : float3; weight : float)
  let d = at - myPos
  if d.x * d.x + d.z * d.z > 1.0
    wto_belief_add(o, now, atan2(d.z, d.x), weight)

// The enemy side: the nearest zone the bot's team does not hold and the bot is not inside, else
// the enemy team's spawn.
[never_inline]
def private wto_belief_prior(world : WtoWorldSnap const&; now : float; myPos : float3; army : int; var o : WtoObserveState&)
  var best = -1
  var bestSq = 1.0e12
  for c in range(world.capCount)
    assume z = world.caps[c]
    let dSq = wto_xz_dist_sq(myPos, z.center)
    if z.ownerArmy != army && dSq > wto_sq(z.radius) && dSq < bestSq
      bestSq = dSq
      best = c
  let enemy = army == 1 ? 2 : 1
  if best >= 0
    wto_belief_toward(o, now, myPos, world.caps[best].center, WTO_AI_TURRET_PRIOR_BELIEF_W)
  elif world.teamSpawnValid[enemy]
    wto_belief_toward(o, now, myPos, world.teamSpawnCenter[enemy], WTO_AI_TURRET_PRIOR_BELIEF_W)

// Per perception tick, after the threat table and the focus.
[never_inline]
def public wto_belief_update(world : WtoWorldSnap const&; now : float; myPos : float3; var slot : WtoBotSlot&)
  assume o = slot.observe
  assume p = slot.perceive
  for i in range(slot.threat.count)
    wto_belief_toward(o, now, myPos, slot.threat.entries[i].pos, slot.threat.entries[i].danger)
  if p.lastDamagedAt > o.lastHitAt
    o.lastHitAt = p.lastDamagedAt
    wto_belief_add(o, now, p.lastHitYawRad, WTO_AI_TURRET_HIT_BELIEF_W)
  if now < p.cueUntil
    wto_belief_toward(o, now, myPos, p.cuePos, WTO_AI_TURRET_AUDIO_BELIEF_W)
  let radioSq = wto_sq(WTO_AI_TACTICS_RADIO_SHARE_M)
  for r in range(WTO_MAX_RADIO)
    assume sp = world.radioSpots[r]
    if sp.untilAt > now && sp.army == slot.army && wto_xz_dist_sq(myPos, sp.pos) <= radioSq
      wto_belief_toward(o, now, myPos, sp.pos, WTO_AI_TURRET_RADIO_BELIEF_W)
  if slot.order.valid && slot.order.hasWatchDir && wto_xz_dist_sq(myPos, slot.order.goalPos) <= 1225.0
    wto_belief_add(o, now, atan2(slot.order.watchDir.z, slot.order.watchDir.x), 0.42)
  else
    wto_belief_prior(world, now, myPos, slot.army, o)
  for i in range(WTO_MAX_BELIEFS)
    if wto_belief_weight(o, i, now) < 0.01
      o.beliefWeight[i] = 0.0

// The belief direction the turret holds, kept against challengers below the switch margin; -1
// when there is none.
[never_inline]
def private wto_belief_pick(now : float; var o : WtoObserveState&) : int
  var best = -1
  var bestW = 0.0
  for i in range(WTO_MAX_BELIEFS)
    let w = wto_belief_weight(o, i, now)
    if w > bestW
      bestW = w
      best = i
  let heldW = o.holdIdx >= 0 ? wto_belief_weight(o, o.holdIdx, now) : 0.0
  if heldW > 0.0 && bestW <= heldW * (1.0 + WTO_AI_TURRET_BELIEF_SWITCH_MARGIN)
    return o.holdIdx
  o.holdIdx = best
  return best

// The turret's direction when it has no focus, target memory or cue: the held belief direction
// with a slow small sway; false when the bot believes nothing yet.
[never_inline]
def public wto_observe_hold_dir(now : float; var slot : WtoBotSlot&; var dir : float3&) : bool
  let idx = wto_belief_pick(now, slot.observe)
  if idx < 0
    return false
  let phase = now * 6.2831853 / WTO_AI_TURRET_SCAN_PERIOD_SEC + float(int(uint(slot.eid) % 16u)) * 0.4
  dir = wto_obs_yaw_dir(slot.observe.beliefYaw[idx] + WTO_AI_TURRET_SCAN_ARC_DEG * WTO_DEG_TO_RAD * sin(phase))
  return true

// A glance target: a believed threat direction the gun does not cover and that clearly outweighs
// the enemy-side prior (not twice in a row), else behind the gun, left and right in turn.
[never_inline]
def private wto_observe_glance_dir(now, gunYaw : float; var o : WtoObserveState&) : float3
  if !o.lastGlanceBelief
    let fov = WTO_AI_PERC_OBS_FOV_HALF_DEG * WTO_DEG_TO_RAD
    var best = -1
    var bestW = 2.0 * WTO_AI_TURRET_PRIOR_BELIEF_W
    for i in range(WTO_MAX_BELIEFS)
      let w = wto_belief_weight(o, i, now)
      if w > bestW && wto_obs_angle(o.beliefYaw[i], gunYaw) > fov
        bestW = w
        best = i
    if best >= 0
      o.lastGlanceBelief = true
      return wto_obs_yaw_dir(o.beliefYaw[best])
  o.lastGlanceBelief = false
  o.glanceCount++
  let side = (o.glanceCount & 1) == 0 ? 1.0 : -1.0
  return wto_obs_yaw_dir(gunYaw + side * 135.0 * WTO_DEG_TO_RAD)

// A heard enemy or a hit away from the gun: glance there now, again every second glance length
// while the cue lasts.
def private wto_observe_cue_glance(now, gunYaw : float; p : WtoPerceiveState const&; var o : WtoObserveState&) : bool
  if now >= p.alertUntil || now < o.nextCueGlanceAt || now < o.glanceUntil
    return false
  if wto_obs_angle(p.alertYawRad, gunYaw) <= WTO_AI_PERC_OBS_FOV_HALF_DEG * WTO_DEG_TO_RAD
    return false
  o.glanceDir = wto_obs_yaw_dir(p.alertYawRad)
  o.glanceUntil = now + WTO_AI_PERC_LOOK_AROUND_HOLD_SEC
  o.nextCueGlanceAt = now + 2.0 * WTO_AI_PERC_LOOK_AROUND_HOLD_SEC
  return true

// Per perception tick, last: the observation direction perception uses on the next tick.
[never_inline]
def public wto_observe_update(now : float; hullFwd : float3; var slot : WtoBotSlot&)
  assume o = slot.observe
  let gun = slot.fire.hasBarrelSight ? slot.fire.barrelSight : hullFwd
  let gunYaw = wto_obs_yaw_of(gun)
  if o.nextGlanceAt <= 0.0
    o.nextGlanceAt = now + float(int(uint(slot.eid) % 8u))
  let aboutToFire = slot.perceive.hasClearLos && slot.fire.lastAligned
  if !aboutToFire && wto_observe_cue_glance(now, gunYaw, slot.perceive, o)
    pass
  elif now >= o.nextGlanceAt && !aboutToFire
    o.glanceDir = wto_observe_glance_dir(now, gunYaw, o)
    o.glanceUntil = now + WTO_AI_PERC_LOOK_AROUND_HOLD_SEC
    o.nextGlanceAt = now + WTO_AI_PERC_LOOK_AROUND_SEC
  if now < o.glanceUntil && !aboutToFire
    o.dir = o.glanceDir
  elif !!slot.focus.eid
    o.dir = wto_obs_yaw_dir(gunYaw)
  else
    let phase = now * 6.2831853 / WTO_AI_PERC_OBS_SWEEP_SEC + float(int(uint(slot.eid) % 16u)) * 0.7
    o.dir = wto_obs_yaw_dir(gunYaw + WTO_AI_PERC_OBS_SWEEP_DEG * WTO_DEG_TO_RAD * sin(phase))
