// Battle statistics for comparing builds (decision layer design, section 12). Cumulative per
// vehicle role and logged as WTO_AI|BATTLE_STATS every statsLogIntervalSec and when the battle
// ends: time from acquiring a target to the first shot at it, time with a target in sight and the
// gun ready split by the last reason a shot was refused, shots by distance band and motion, and a
// sample every statsSampleSec of the nearest enemy in line of sight (known or not, turret error,
// rear facing it). "Known" means discovered: in the bot's threat table.
options indenting = 2
options no_global_heap = true
module wto_ai_stats_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_sight_common

// Arrays of five are indexed by WTO_ROLE_*; bands are within closeRangeM, within midRangeM and
// beyond; denySec is indexed by WTO_DENY_*.
[safe_when_uninitialized]
struct public WtoBattleStats
  active : bool = false
  nextLogAt : float = 0.0
  spotted : int[5]
  spotShot : int[5]
  spotShotSec : float[5]
  spotNoShot : int[5]
  windowSec : float[5]
  samples : int[5]
  unaware : int[5]
  turretSamples : int[5]
  turretErrSum : float[5]
  rearSamples : int[5]
  rearExposed : int[5]
  shots : int[5]
  movingShots : int[5]
  bandShots : int[3]
  bandMoving : int[3]
  denySec : float[14]
  acWindowSec : float = 0.0
  acShots : int = 0
  auxShots : int = 0
  atgmShots : int = 0

def private wto_stats_role(slot : WtoBotSlot const&) : int
  return clamp(slot.spec.role, 0, 4)

def private wto_stats_role_name(role : int) : string
  if role == WTO_ROLE_LIGHT
    return "light"
  if role == WTO_ROLE_HEAVY
    return "heavy"
  if role == WTO_ROLE_TD
    return "td"
  if role == WTO_ROLE_SPAA
    return "spaa"
  return "medium"

def private wto_stats_ratio(part, whole : int) : float
  return whole > 0 ? float(part) / float(whole) : 0.0

def private wto_stats_band(dist : float) : int
  if dist <= WTO_AI_FC_CLOSE_RANGE_M
    return 0
  return dist <= WTO_AI_FC_MID_RANGE_M ? 1 : 2

// A target acquired (seen clearly) and whether it was shot at before the bot let it go.
[never_inline]
def private wto_stats_spot(now : float; groundTgt : bool; var slot : WtoBotSlot&; var bs : WtoBattleStats&)
  assume st = slot.stats
  let role = wto_stats_role(slot)
  if st.spotPending && slot.fire.shotCount > st.spotShots
    st.spotPending = false
    bs.spotShot[role]++
    bs.spotShotSec[role] += now - st.spotAt
  let tgt = slot.perceive.targetEid
  if groundTgt && tgt != st.spotEid
    if st.spotPending
      bs.spotNoShot[role]++
    st.spotEid = tgt
    st.spotAt = now
    st.spotShots = slot.fire.shotCount
    st.spotPending = true
    bs.spotted[role]++
  elif !tgt
    if st.spotPending
      bs.spotNoShot[role]++
    st.spotPending = false
    st.spotEid = INVALID_ENTITY_ID

[never_inline]
def private wto_stats_shots(myPos : float3; var slot : WtoBotSlot&; var bs : WtoBattleStats&)
  assume st = slot.stats
  bs.auxShots += slot.trigger.auxShots - st.lastAuxShots
  st.lastAuxShots = slot.trigger.auxShots
  bs.atgmShots += slot.trigger.atgmShots - st.lastAtgmShots
  st.lastAtgmShots = slot.trigger.atgmShots
  let fired = slot.fire.shotCount - st.lastShots
  st.lastShots = slot.fire.shotCount
  if fired <= 0
    return
  let role = wto_stats_role(slot)
  let band = wto_stats_band(sqrt(wto_xz_dist_sq(myPos, slot.perceive.knownPos)))
  bs.shots[role] += fired
  bs.bandShots[band] += fired
  if abs(slot.drive.lastVFwd) >= WTO_AI_PF_STATIONARY_MPS
    bs.movingShots[role] += fired
    bs.bandMoving[band] += fired
  if slot.spec.isAutocannon
    bs.acShots += fired

// A shooting window: a ground target seen clearly within engagement range and the gun ready.
[never_inline]
def private wto_stats_window(dt : float; myPos : float3; groundTgt : bool; slot : WtoBotSlot const&;
                             var bs : WtoBattleStats&)
  // An autocannon is briefly not ready between rounds; that still counts as a window.
  let ready = slot.fire.gunReady || slot.spec.isAutocannon
  if !groundTgt || !ready || slot.fire.reloading
    return
  if wto_xz_dist_sq(myPos, slot.perceive.knownPos) > WTO_AI_FC_MAX_RANGE_M * WTO_AI_FC_MAX_RANGE_M
    return
  bs.windowSec[wto_stats_role(slot)] += dt
  bs.denySec[clamp(slot.fire.lastDenyReason, 0, WTO_DENY_COUNT - 1)] += dt
  if slot.spec.isAutocannon
    bs.acWindowSec += dt

// The nearest enemy ground vehicle within statsSampleRangeM if it is in line of sight, else -1.
[never_inline]
def private wto_stats_nearest_seen(world : WtoWorldSnap const&; myPos : float3; slot : WtoBotSlot const&) : int
  var best = -1
  var bestDistSq = WTO_AI_STATS_RANGE_M * WTO_AI_STATS_RANGE_M
  for i in range(world.unitCount)
    assume u = world.units[i]
    if !u.isAlive || !u.isGround || u.army == slot.army
      continue
    let distSq = wto_xz_dist_sq(myPos, u.pos)
    if distSq < bestDistSq
      bestDistSq = distSq
      best = i
  if best < 0
    return -1
  let eye = myPos + float3(0.0, 2.15, 0.0)
  assume enemy = world.units[best]
  return wto_sight_visual_clear(world, slot.eid, enemy.eid, eye, enemy.pos + float3(0.0, 1.3, 0.0)) == WTO_BLOCK_NONE ? best : -1

def private wto_stats_knows(slot : WtoBotSlot const&; eid : EntityId) : bool
  if slot.perceive.targetEid == eid
    return true
  for i in range(slot.threat.count)
    if slot.threat.entries[i].eid == eid
      return true
  return false

[never_inline]
def private wto_stats_sample(world : WtoWorldSnap const&; now : float; myPos, hullFwd : float3;
                             var slot : WtoBotSlot&; var bs : WtoBattleStats&)
  if now < slot.stats.nextSampleAt
    return
  slot.stats.nextSampleAt = now + WTO_AI_STATS_SAMPLE_SEC
  let idx = wto_stats_nearest_seen(world, myPos, slot)
  if idx < 0
    return
  assume u = world.units[idx]
  let role = wto_stats_role(slot)
  let fwd = wto_xz_normalize(hullFwd, float3(1.0, 0.0, 0.0))
  let toEnemy = wto_xz_normalize(u.pos - myPos, fwd)
  bs.samples[role]++
  if !wto_stats_knows(slot, u.eid)
    bs.unaware[role]++
  if slot.fire.hasBarrelSight
    let gunDir = wto_xz_normalize(slot.fire.barrelSight, fwd)
    bs.turretSamples[role]++
    bs.turretErrSum[role] += acos(clamp(dot(gunDir, toEnemy), -1.0, 1.0)) * WTO_RAD_TO_DEG
  if role == WTO_ROLE_MEDIUM || role == WTO_ROLE_HEAVY || role == WTO_ROLE_TD
    bs.rearSamples[role]++
    if acos(clamp(dot(-fwd, toEnemy), -1.0, 1.0)) * WTO_RAD_TO_DEG <= WTO_AI_STATS_REAR_ARC_DEG * 0.5
      bs.rearExposed[role]++

// Per frame and bot, after fire control.
[never_inline]
def public wto_stats_bot_frame(world : WtoWorldSnap const&; now, dt : float; myPos, hullFwd : float3;
                               var slot : WtoBotSlot&; var bs : WtoBattleStats&)
  if !WTO_AI_STATS_ENABLED
    return
  bs.active = true
  let groundTgt = slot.perceive.hasClearLos && !!slot.perceive.targetEid && !slot.perceive.targetIsAir
  wto_stats_spot(now, groundTgt, slot, bs)
  wto_stats_shots(myPos, slot, bs)
  wto_stats_window(dt, myPos, groundTgt, slot, bs)
  wto_stats_sample(world, now, myPos, hullFwd, slot, bs)

[never_inline]
def private wto_stats_log_role(now : float; why : string; role : int; bs : WtoBattleStats const&)
  let spotAvg = bs.spotShot[role] > 0 ? bs.spotShotSec[role] / float(bs.spotShot[role]) : 0.0
  let turretErr = bs.turretSamples[role] > 0 ? bs.turretErrSum[role] / float(bs.turretSamples[role]) : 0.0
  print("WTO_AI|BATTLE_STATS|why={why}|t={now}|class={wto_stats_role_name(role)}|spotted={bs.spotted[role]}|spotToShotSec={spotAvg}|spotShot={bs.spotShot[role]}|spotNoShot={bs.spotNoShot[role]}|windowSec={bs.windowSec[role]}|samples={bs.samples[role]}|unaware={wto_stats_ratio(bs.unaware[role], bs.samples[role])}|turretErrDeg={turretErr}|rear={wto_stats_ratio(bs.rearExposed[role], bs.rearSamples[role])}|shots={bs.shots[role]}|moving={wto_stats_ratio(bs.movingShots[role], bs.shots[role])}\n")

[never_inline]
def private wto_stats_log(now : float; why : string; bs : WtoBattleStats const&)
  for role in range(5)
    if bs.spotted[role] + bs.samples[role] + bs.shots[role] > 0
      wto_stats_log_role(now, why, role, bs)
  assume d = bs.denySec
  print("WTO_AI|BATTLE_STATS_FIRE|why={why}|t={now}|shotsBand={bs.bandShots[0]}/{bs.bandShots[1]}/{bs.bandShots[2]}|movingBand={bs.bandMoving[0]}/{bs.bandMoving[1]}/{bs.bandMoving[2]}|denySec=ok:{d[0]},noTarget:{d[1]},notReady:{d[2]},hitProb:{d[3]},longWindow:{d[4]},aimErr:{d[5]},settle:{d[6]},budget:{d[7]},muzzle:{d[8]},arc:{d[9]},friendly:{d[10]},multiGun:{d[11]},traverse:{d[12]},burstPause:{d[13]}|acWindowSec={bs.acWindowSec}|acShots={bs.acShots}|auxShots={bs.auxShots}|atgmShots={bs.atgmShots}\n")

// Per world tick: the cumulative statistics every statsLogIntervalSec.
[never_inline]
def public wto_stats_tick(now : float; var bs : WtoBattleStats&)
  if !WTO_AI_STATS_ENABLED || !bs.active
    return
  if bs.nextLogAt <= 0.0
    bs.nextLogAt = now + WTO_AI_STATS_LOG_SEC
  elif now >= bs.nextLogAt
    bs.nextLogAt = now + WTO_AI_STATS_LOG_SEC
    wto_stats_log(now, "periodic", bs)

// Battle over (or a new one loading): the final statistics, then a clean slate.
[never_inline]
def public wto_stats_battle_end(now : float; var bs : WtoBattleStats&)
  if WTO_AI_STATS_ENABLED && bs.active
    wto_stats_log(now, "end", bs)
  bs = WtoBattleStats()
