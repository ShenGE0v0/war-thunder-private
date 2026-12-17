// Hull channel actions (decision layer design, 7.1): damage retreat & repair (rebuild plan 6.1),
// cover pull-back while reloading, and stalemate detection / reposition. The behaviors in
// wto_ai_tactics_common.das run them.
options indenting = 2
options no_global_heap = true
module wto_ai_tactics_actions_common shared

require ecs
require math
require %game.unit.repair_system_events
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_nav_types_common
require %appGame.wtoai.wto_ai_terrain_common
require %appGame.wtoai.wto_ai_cover_common
require %appGame.wtoai.wto_ai_navquery_common
require %appGame.wtoai.wto_ai_world_common

[never_inline]
def public wto_sm_set_state(now : float; newState : int; goalPos : float3; speedMps : float;
                            reason : string; distXZ : float; var slot : WtoBotSlot&)
  assume tac = slot.tactics
  if tac.state != newState
    if WTO_AI_DIAG_TELEMETRY
      print("WTO_AI|STATE|t={now}|eid={uint(slot.eid)}|from={tac.state}|to={newState}|reason={reason}|dist={distXZ}|v={slot.drive.lastVFwd}\n")
    tac.state = newState
    tac.stateEnteredAt = now
    slot.nextNavAt = now
    if newState == WTO_STATE_SHORT_HALT || newState == WTO_STATE_HULL_ANGLE
      tac.haltEnterAt = now
      tac.haltStartShots = slot.fire.shotCount
  elif speedMps <= 0.05 && abs(slot.drive.lastVFwd) > 0.15
    slot.nextNavAt = now
  tac.moveGoal = goalPos
  tac.desiredSpeedMps = speedMps

[never_inline]
def public wto_friendly_retreat_dir(world : WtoWorldSnap const&; army : int;
                                    myPos, threatDir : float3) : float3
  if world.teamSpawnValid[army]
    let toSpawn = wto_xz_normalize(world.teamSpawnCenter[army] - myPos, -threatDir)
    let blended = toSpawn * 0.65 - threatDir * 0.35
    return wto_xz_normalize(blended, toSpawn)
  return wto_xz_normalize(-threatDir, float3(1.0, 0.0, 0.0))

[never_inline]
def public wto_sm_handle_spaa(world : WtoWorldSnap const&; now : float;
                              myPos, threatDir : float3; distXZ : float; var slot : WtoBotSlot&) : bool
  assume p = slot.perceive
  if slot.spec.role != WTO_ROLE_SPAA || !p.hasClearLos || !p.targetEid
    return false
  if p.targetIsAir
    slot.tactics.spaaYieldAir = true
    wto_sm_set_state(now, WTO_STATE_MARCH, myPos, 0.0, "spaa_air_engage", distXZ, slot)
    return true
  if distXZ >= 220.0
    return false
  let backDir = wto_friendly_retreat_dir(world, slot.army, myPos, threatDir)
  let goal = wto_clamp_battle_xz(myPos + backDir * 70.0, world.battleCenter, world.battleRadius, 40.0)
  wto_sm_set_state(now, WTO_STATE_DISABLED, goal, slot.spec.vMaxFwd, "spaa_evade_tank", distXZ, slot)
  return true

[never_inline]
def public wto_sm_handle_disabled_and_repair(world : WtoWorldSnap const&; now : float;
                                              myPos, threatPos, threatDir : float3;
                                              isBurn : bool; repairRemainingSec, distXZ : float;
                                              var slot : WtoBotSlot&) : bool
  assume tac = slot.tactics
  assume p = slot.perceive
  if tac.immobilized
    tac.repairCoverValid = false
    if !isBurn && repairRemainingSec <= 0.0
      sendEvent(slot.eid, EventRepairSystemRequestRepair(repair = true))
    wto_sm_set_state(now, WTO_STATE_DISABLED, myPos, 0.0, "immobilized_repair", distXZ, slot)
    return true
  if slot.fire.gunDamaged || isBurn
    let inSafeSpot = (tac.repairCoverValid && wto_xz_dist_sq(myPos, tac.repairCoverGoal) <= 25.0) || (wto_cover_is_hull_concealed(world, slot.eid, p.targetEid, myPos, threatPos) && distXZ > 90.0)
    if inSafeSpot
      if !isBurn && repairRemainingSec <= 0.0
        sendEvent(slot.eid, EventRepairSystemRequestRepair(repair = true))
      wto_sm_set_state(now, WTO_STATE_DISABLED, myPos, 0.0, "cover_repair_hold", distXZ, slot)
      return true
    if !tac.repairCoverValid
      var cov = myPos
      if wto_cover_pick_candidate(world, now, myPos, threatPos, true, slot, cov)
        tac.repairCoverGoal = cov
      else
        let backDir = wto_friendly_retreat_dir(world, slot.army, myPos, threatDir)
        tac.repairCoverGoal = wto_clamp_battle_xz(myPos + backDir * 75.0, world.battleCenter, world.battleRadius, 40.0)
      tac.repairCoverValid = true
    wto_sm_set_state(now, WTO_STATE_DISABLED, tac.repairCoverGoal, slot.spec.vMaxFwd, slot.fire.gunDamaged ? "gun_damaged_retreat" : "burn_retreat", distXZ, slot)
    return true
  tac.repairCoverValid = false
  if repairRemainingSec > 0.0
    wto_sm_set_state(now, WTO_STATE_DISABLED, myPos, 0.0, "finishing_repair", distXZ, slot)
    return true
  return false

[never_inline]
def private wto_sm_begin_peek_out(world : WtoWorldSnap const&; now : float; myPos : float3;
                                  distXZ : float; var slot : WtoBotSlot&) : bool
  assume tac = slot.tactics
  assume d = tac.duel
  if !d.hasPeek || slot.fire.reloading
    return false
  if !!d.peekEnemyEid
    let eIdx = wto_world_find_unit(world, d.peekEnemyEid)
    if eIdx < 0 || !world.units[eIdx].isAlive
      d.hasPeek = false
      return false
  slot.nav.preciseArrival = true
  let spd = min(slot.spec.vMaxFwd * 0.68, 5.5)
  let pDist = sqrt(wto_xz_dist_sq(myPos, d.peekPos))
  d.peekUntil = now + max(WTO_AI_BHV_PEEK_OUT_SEC, pDist / max(2.0, spd) + 2.0)
  d.choice = WTO_DUEL_PEEK
  wto_sm_set_state(now, WTO_STATE_PEEK_OUT, d.peekPos, spd, "peek_out", distXZ, slot)
  return true

[never_inline]
def public wto_sm_continue_cover_retreat(world : WtoWorldSnap const&; now : float;
                                         myPos, threatPos : float3; distXZ : float;
                                         var slot : WtoBotSlot&) : bool
  assume tac = slot.tactics
  let tgtEid = !!slot.focus.eid ? slot.focus.eid : slot.perceive.targetEid
  if slot.perceive.hasClearLos || slot.focus.visible
    tac.duel.peekTargetPos = threatPos
    tac.duel.peekTargetValid = true
  let effThreat = (!slot.perceive.hasClearLos && !slot.focus.visible && tac.duel.peekTargetValid) ? tac.duel.peekTargetPos : threatPos
  if tac.state == WTO_STATE_RETREAT_COVER
    while tac.retreatPathIdx < tac.retreatPathLen - 1 && wto_xz_dist_sq(myPos, tac.retreatPath[tac.retreatPathIdx]) <= 4.84
      tac.retreatPathIdx++
    if tac.retreatPathLen > 0
      tac.retreatTarget = tac.retreatPath[tac.retreatPathIdx]
    let atFinal = (tac.retreatPathLen == 0 || tac.retreatPathIdx >= tac.retreatPathLen - 1) && wto_xz_dist_sq(myPos, tac.retreatTarget) <= 4.84
    let awayPeek = !tac.duel.hasPeek || wto_xz_dist_sq(myPos, tac.duel.peekPos) >= 2.25
    let concealed = awayPeek && wto_cover_is_eye_concealed_h(world, slot.eid, tgtEid, myPos, effThreat, slot.spec.eyeHeightM)
    if atFinal || concealed
      tac.duel.choice = WTO_DUEL_HIDE
      wto_sm_set_state(now, WTO_STATE_COVER_RELOAD, myPos, 0.0, "cover_reached", distXZ, slot)
      return true
    if now >= tac.retreatMoveCheckAt
      if wto_xz_dist_sq(myPos, tac.retreatMoveOrigin) < 0.64 || (tac.retreatReverse && (slot.nav.rearClearM - slot.spec.halfLen) < 0.45)
        return false
      tac.retreatMoveOrigin = myPos
      tac.retreatMoveCheckAt = now + 2.0
    if now >= tac.retreatUntil
      return false
    tac.duel.choice = WTO_DUEL_HIDE
    wto_sm_set_state(now, WTO_STATE_RETREAT_COVER, tac.retreatTarget, tac.retreatReverse ? max(1.5, slot.spec.vMaxRev) : (slot.spec.vMaxFwd * 0.92), "cover_retreating", distXZ, slot)
    return true
  if tac.state == WTO_STATE_COVER_RELOAD
    if !slot.fire.reloading && (now - tac.stateEnteredAt) >= 1.6
      return wto_sm_begin_peek_out(world, now, myPos, distXZ, slot)
    tac.duel.choice = WTO_DUEL_HIDE
    wto_sm_set_state(now, WTO_STATE_COVER_RELOAD, myPos, 0.0, "cover_reloading", distXZ, slot)
    return true
  if tac.state == WTO_STATE_PEEK_OUT
    slot.nav.preciseArrival = true
    if slot.perceive.hasClearLos || wto_xz_dist_sq(myPos, tac.duel.peekPos) <= wto_sq(WTO_AI_BHV_STANCE_ARRIVE_M) || now >= tac.duel.peekUntil || slot.fire.reloading
      tac.duel.hasPeek = false
      return false
    tac.duel.choice = WTO_DUEL_PEEK
    wto_sm_set_state(now, WTO_STATE_PEEK_OUT, tac.duel.peekPos, min(slot.spec.vMaxFwd * 0.68, 5.5), "peek_out", distXZ, slot)
    return true
  return false

[never_inline]
def private wto_sm_init_retreat_path(myPos, cov : float3; var slot : WtoBotSlot&)
  assume tac = slot.tactics
  assume ord = slot.order
  tac.retreatPathLen = 0
  tac.retreatPathIdx = 0
  tac.retreatTarget = cov
  if ord.valid && ord.retreatPtCount > 0 && wto_xz_dist_sq(myPos, ord.goalPos) <= 81.0
    let cnt = clamp(ord.retreatPtCount, 1, 4)
    let fwdOrder = wto_xz_dist_sq(cov, ord.retreatPts[cnt - 1]) <= wto_xz_dist_sq(cov, ord.retreatPts[0])
    let matchHide = wto_xz_dist_sq(cov, fwdOrder ? ord.retreatPts[cnt - 1] : ord.retreatPts[0]) <= 25.0
    if matchHide
      tac.retreatPathLen = cnt
      for i in range(cnt)
        tac.retreatPath[i] = ord.retreatPts[fwdOrder ? i : (cnt - 1 - i)]
      tac.retreatPath[cnt - 1] = cov
      while tac.retreatPathIdx < cnt - 1 && wto_xz_dist_sq(myPos, tac.retreatPath[tac.retreatPathIdx]) <= 4.84
        tac.retreatPathIdx++
      tac.retreatTarget = tac.retreatPath[tac.retreatPathIdx]

// Reloading or outgunned: reverse into baked/polyline/rear cover or slide into proactive duel cover.
[never_inline]
def public wto_sm_start_cover_retreat(world : WtoWorldSnap const&; now : float;
                                      myPos, hullFwd, threatPos : float3; distXZ : float;
                                      var slot : WtoBotSlot&) : bool
  assume tac = slot.tactics
  let rearOk = (slot.nav.rearClearM - slot.spec.halfLen) >= 1.1 && slot.spec.vMaxRev >= 1.0 && slot.nav.rearTrafficSpeedCap >= 0.5
  let maxPullDot = -cos(WTO_AI_BHV_SIDESCRAPE_MAX_DEG * WTO_DEG_TO_RAD)
  var cov = myPos
  var peek = myPos
  var hasPeek = false
  var useReverse = false
  if rearOk && wto_cover_pick_retreat(world, now, myPos, threatPos, false, slot, cov, peek, hasPeek)
    let toCov = wto_xz_normalize(cov - myPos, -hullFwd)
    let threatDir = wto_xz_normalize(threatPos - myPos, hullFwd)
    useReverse = dot(toCov, hullFwd) <= 0.35 && dot(toCov, threatDir) <= maxPullDot
  if useReverse
    wto_sm_init_retreat_path(myPos, cov, slot)
    tac.retreatUntil = now + clamp(sqrt(wto_xz_dist_sq(myPos, cov)) / max(1.0, slot.spec.vMaxRev) + 2.5, WTO_AI_SM_COVER_RETREAT_SEC, 11.5)
    tac.duel.hasPeek = hasPeek
    tac.duel.peekPos = peek
    tac.duel.peekEnemyEid = !!slot.focus.eid ? slot.focus.eid : slot.perceive.targetEid
  elif slot.fire.reloading && tac.duel.advCoverValid && now < tac.duel.advCoverUntil && wto_xz_dist_sq(myPos, tac.duel.advCoverGoal) > 3.24
    tac.retreatPathLen = 0
    tac.retreatPathIdx = 0
    tac.retreatTarget = tac.duel.advCoverGoal
    tac.retreatUntil = now + WTO_AI_SM_COVER_RETREAT_SEC
  else
    return false
  tac.retreatReverse = useReverse
  tac.retreatMoveOrigin = myPos
  tac.retreatMoveCheckAt = now + 2.2
  tac.duel.peekTargetPos = threatPos
  tac.duel.peekTargetValid = true
  tac.duel.choice = WTO_DUEL_HIDE
  let spd = useReverse ? max(1.5, slot.spec.vMaxRev) : (slot.spec.vMaxFwd * 0.92)
  wto_sm_set_state(now, WTO_STATE_RETREAT_COVER, tac.retreatTarget, spd, useReverse ? "duel_hide" : "proactive_hide_slide", distXZ, slot)
  return true

def public wto_sm_reposition_stale(now : float; slot : WtoBotSlot const&) : bool
  assume tac = slot.tactics
  if tac.engageNoShotHalts >= WTO_AI_SM_STALE_NOSHOT_HALTS && (now - slot.fire.lastShotAt) >= 1.5
    return true
  return !(slot.perceive.hasClearLos || slot.focus.visible) && tac.engageTotalHaltSec >= WTO_AI_SM_MAX_TOTAL_HALT_SEC

[never_inline]
def private wto_sm_start_reposition(world : WtoWorldSnap const&; now : float;
                                    myPos, threatDir, baseGoal, unseenPos : float3;
                                    seekUnseen : bool; distXZ : float; var slot : WtoBotSlot&) : bool
  assume tac = slot.tactics
  if seekUnseen
    var seekGoal = baseGoal
    tac.duel.seekSide = -tac.duel.seekSide
    if !wto_cover_pick_seek_pos(world, myPos, unseenPos, tac.duel.seekSide, slot, seekGoal)
      tac.duel.seekFailedAt = now
      return false
    slot.nav.preciseArrival = true
    tac.repositionOrigin = myPos
    tac.repositionGoal = seekGoal
    tac.repositionActive = true
    tac.duel.ambushSince = now
    tac.duel.choice = WTO_DUEL_SEEK
    wto_sm_set_state(now, WTO_STATE_REPOSITION, seekGoal, slot.spec.vMaxFwd * 0.72, "seek_unseen", distXZ, slot)
    return true
  if !wto_sm_reposition_stale(now, slot)
    return false
  let lat = float3(-threatDir.z, 0.0, threatDir.x)
  let side = (uint(slot.eid) & 1u) == 0u ? 1.0 : -1.0
  let filter = slot.spec.isTracked ? 0 : 1
  var goal = baseGoal
  for attempt in range(2)
    let raw = wto_clamp_battle_xz(myPos + lat * ((attempt == 0 ? side : -side) * WTO_AI_SM_REPOS_STEP_M) + threatDir * 14.0, world.battleCenter, world.battleRadius, 35.0)
    var snapped = raw
    if wto_navq_nearest(1, filter, raw, 12.0, snapped) || wto_terrain_point_valid(slot.army, snapped)
      goal = snapped
      break
  tac.repositionOrigin = myPos
  tac.repositionGoal = goal
  tac.repositionActive = true
  tac.engageShotsNoEffect = 0
  tac.engageNoShotHalts = 0
  tac.engageTotalHaltSec = 0.0
  wto_sm_set_state(now, WTO_STATE_REPOSITION, goal, slot.spec.vMaxFwd * 0.92, "stale_engagement", distXZ, slot)
  return true

[never_inline]
def public wto_sm_handle_reposition(world : WtoWorldSnap const&; now : float;
                                    myPos, threatDir, baseGoal, unseenPos : float3;
                                    seekUnseen : bool; distXZ : float; var slot : WtoBotSlot&) : bool
  assume tac = slot.tactics
  if now < tac.clearLofUntil
    slot.nav.preciseArrival = true
    let rev = dot(wto_xz_normalize(tac.clearLofGoal - myPos, threatDir), threatDir) < -0.25 && (slot.nav.rearClearM - slot.spec.halfLen) >= 1.2 && slot.spec.vMaxRev >= 1.0
    let spd = rev ? min(slot.spec.vMaxRev, 3.2) : min(slot.spec.vMaxFwd * 0.5, 3.8)
    wto_sm_set_state(now, rev ? WTO_STATE_RIDGE_WITHDRAW : WTO_STATE_REPOSITION, tac.clearLofGoal, spd, rev ? "clear_lof_rev" : "clear_lof_step", distXZ, slot)
    return true
  if tac.repositionActive
    let isSeek = tac.duel.choice == WTO_DUEL_SEEK
    let done = (isSeek && slot.perceive.hasClearLos) || ((!isSeek && wto_xz_dist_sq(myPos, tac.repositionOrigin) >= wto_sq(WTO_AI_SM_REPOS_MIN_MOVE_M)) || wto_xz_dist_sq(myPos, tac.repositionGoal) <= (isSeek ? 4.0 : 25.0))
    if done
      tac.repositionActive = false
      tac.engageTotalHaltSec = 0.0
      return false
    if isSeek
      slot.nav.preciseArrival = true
    wto_sm_set_state(now, WTO_STATE_REPOSITION, tac.repositionGoal, slot.spec.vMaxFwd * (isSeek ? 0.72 : 0.92), "reposition_move", distXZ, slot)
    return true
  return wto_sm_start_reposition(world, now, myPos, threatDir, baseGoal, unseenPos, seekUnseen, distXZ, slot)
