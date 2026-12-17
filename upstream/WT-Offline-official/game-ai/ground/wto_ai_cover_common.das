// Cover memory, baked cover & corner-peek lookup (wtoNav "cover" / "vant_seek"), local concealment
// fallback, proactive duel cover lookup, and unseen-contact angle search (Q2).
options indenting = 2
options no_global_heap = true
module wto_ai_cover_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_nav_types_common
require %appGame.wtoai.wto_ai_terrain_common
require %appGame.wtoai.wto_ai_sight_common
require %appGame.wtoai.wto_ai_navquery_common

[never_inline]
def public wto_cover_is_hull_concealed(world : WtoWorldSnap const&;
                                       selfEid, targetEid : EntityId;
                                       myPos, threatPos : float3) : bool
  let myHull = myPos + float3(0.0, 1.15, 0.0)
  let tgtMuz = threatPos + float3(0.0, 1.85, 0.0)
  return wto_sight_hard_segment_blocked(world, selfEid, targetEid, myHull, tgtMuz, 0.0, 0.45, 0.65) != WTO_BLOCK_NONE

[never_inline]
def public wto_cover_is_eye_concealed_h(world : WtoWorldSnap const&;
                                        selfEid, targetEid : EntityId;
                                        myPos, threatPos : float3; eyeH : float) : bool
  let myEye = myPos + float3(0.0, max(1.85, eyeH), 0.0)
  let tgtEye = threatPos + float3(0.0, 2.15, 0.0)
  return wto_sight_hard_segment_blocked(world, selfEid, targetEid, myEye, tgtEye, 0.0, 0.45, 0.65) != WTO_BLOCK_NONE

[never_inline]
def public wto_cover_is_eye_concealed(world : WtoWorldSnap const&;
                                      selfEid, targetEid : EntityId;
                                      myPos, threatPos : float3) : bool
  return wto_cover_is_eye_concealed_h(world, selfEid, targetEid, myPos, threatPos, 2.15)

[never_inline]
def public wto_cover_update_memory(world : WtoWorldSnap const&; now : float;
                                   myPos : float3; var slot : WtoBotSlot&)
  assume tac = slot.tactics
  assume p = slot.perceive
  if tac.state == WTO_STATE_RETREAT_COVER || tac.state == WTO_STATE_COVER_RELOAD || tac.state == WTO_STATE_DISABLED
    return
  let eid = !!slot.focus.eid ? slot.focus.eid : p.targetEid
  let tPos = !!slot.focus.eid ? slot.focus.pos : p.knownPos
  if !eid || p.targetIsAir
    return
  if wto_cover_is_hull_concealed(world, slot.eid, eid, myPos, tPos)
    tac.lastCoverPos = myPos
    tac.lastCoverValid = true
    tac.lastCoverAt = now

// Fog-of-war compliant danger around a repair/retreat candidate: uses ONLY discovered threats
// in the bot's own threat table and active friendly radio spots.
[never_inline]
def private wto_cover_enemy_danger(world : WtoWorldSnap const&; now : float;
                                   slot : WtoBotSlot const&; cand : float3) : float
  var danger = 0.0
  let safeR = WTO_AI_SM_REPAIR_SAFE_DIST_M
  let safeRSq = safeR * safeR
  for i in range(slot.threat.count)
    assume e = slot.threat.entries[i]
    let dSq = wto_xz_dist_sq(cand, e.pos)
    if dSq < safeRSq
      let w = e.seen ? 2.5 : 1.6
      danger += (safeR - sqrt(dSq)) * w
  for r in range(WTO_MAX_RADIO)
    assume sp = world.radioSpots[r]
    if sp.untilAt > now && sp.army == slot.army
      let dSq = wto_xz_dist_sq(cand, sp.pos)
      if dSq < safeRSq
        danger += (safeR - sqrt(dSq)) * 1.2
  return danger

[never_inline]
def private wto_cover_eval_candidate(world : WtoWorldSnap const&; now : float;
                                     myPos, threatPos, spawnDir : float3;
                                     avoidEnemies, isOriginalCover : bool;
                                     candIn : float3; slot : WtoBotSlot const&;
                                     var bestScore : float&; var outPos : float3&) : bool
  var cand = wto_clamp_battle_xz(candIn, world.battleCenter, world.battleRadius, 35.0)
  let filter = slot.spec.isTracked ? 0 : 1
  var snapped = cand
  if wto_navq_nearest(1, filter, cand, 8.0, snapped)
    cand = snapped
  elif !wto_terrain_point_valid(slot.army, cand)
    return false
  let tgtEid = !!slot.focus.eid ? slot.focus.eid : slot.perceive.targetEid
  if !wto_cover_is_hull_concealed(world, slot.eid, tgtEid, cand, threatPos)
    return false
  let toThreat = wto_xz_normalize(threatPos - myPos, float3(1.0, 0.0, 0.0))
  let stepDir = wto_xz_normalize(cand - myPos, spawnDir)
  let maxPullDot = -cos(WTO_AI_BHV_SIDESCRAPE_MAX_DEG * WTO_DEG_TO_RAD)
  if !avoidEnemies && dot(stepDir, toThreat) > maxPullDot
    return false
  let fullHide = wto_cover_is_eye_concealed_h(world, slot.eid, tgtEid, cand, threatPos, slot.spec.eyeHeightM)
  let dist = sqrt(wto_xz_dist_sq(myPos, cand))
  var sc = dist - (fullHide ? 8.0 : 0.0) - (isOriginalCover ? 14.0 : 0.0)
  sc -= dot(stepDir, spawnDir) * (avoidEnemies ? 18.0 : 6.0)
  if avoidEnemies
    sc += wto_cover_enemy_danger(world, now, slot, cand)
  if sc < bestScore
    bestScore = sc
    outPos = cand
    return true
  return false

[never_inline]
def private wto_cover_try_baked(world : WtoWorldSnap const&; myPos, threatPos, threatDir : float3;
                                maxRevM : float; slot : WtoBotSlot const&;
                                var outPos, outPeek : float3&; var hasPeek : bool&) : bool
  let tgtEid = !!slot.focus.eid ? slot.focus.eid : slot.perceive.targetEid
  let maxPullDot = -cos(WTO_AI_BHV_SIDESCRAPE_MAX_DEG * WTO_DEG_TO_RAD)
  assume ord = slot.order
  if ord.valid && (ord.hasCover || ord.retreatPtCount > 0)
    let hidePt = ord.hasCover ? ord.coverPos : ord.retreatPts[ord.retreatPtCount - 1]
    let dHideSq = wto_xz_dist_sq(myPos, hidePt)
    if dHideSq >= 2.25 && dHideSq <= wto_sq(maxRevM + 6.0)
      let ordStep = wto_xz_normalize(hidePt - myPos, -threatDir)
      if dot(ordStep, threatDir) <= maxPullDot && wto_cover_is_hull_concealed(world, slot.eid, tgtEid, hidePt, threatPos)
        outPos = hidePt
        outPeek = ord.hasCover ? ord.peekPos : ord.goalPos
        hasPeek = true
        return true
  assume tac = slot.tactics
  if tac.proactiveCoverValid && wto_xz_dist_sq(myPos, tac.proactiveHidePos) <= wto_sq(maxRevM + 4.0)
    let pStep = wto_xz_normalize(tac.proactiveHidePos - myPos, -threatDir)
    if dot(pStep, threatDir) <= maxPullDot && wto_cover_is_hull_concealed(world, slot.eid, tgtEid, tac.proactiveHidePos, threatPos)
      outPos = tac.proactiveHidePos
      outPeek = tac.proactiveCoverGoal
      hasPeek = true
      return true
  var vp = WtoVantagePostOut()
  if wto_navq_vantage_seek(myPos, threatPos, maxRevM, true, vp) && vp.kind >= 2
    let dVpSq = wto_xz_dist_sq(myPos, vp.hide)
    if dVpSq >= 2.25 && dVpSq <= wto_sq(maxRevM + 4.0)
      let vpStep = wto_xz_normalize(vp.hide - myPos, -threatDir)
      if dot(vpStep, threatDir) <= maxPullDot && wto_cover_is_hull_concealed(world, slot.eid, tgtEid, vp.hide, threatPos)
        outPos = vp.hide
        outPeek = wto_xz_dist_sq(myPos, vp.stance) <= 49.0 ? vp.stance : myPos
        hasPeek = true
        return true
  var navCov = WtoNavCoverOut()
  if wto_navq_cover(myPos, threatPos, min(4.0, WTO_AI_SM_COVER_MIN_DIST_M), maxRevM, false, true, navCov)
    let navStep = wto_xz_normalize(navCov.pos - myPos, -threatDir)
    if dot(navStep, threatDir) <= maxPullDot && wto_cover_is_hull_concealed(world, slot.eid, tgtEid, navCov.pos, threatPos)
      outPos = navCov.pos
      outPeek = ord.valid && ord.hasCover && wto_xz_dist_sq(myPos, ord.peekPos) <= 64.0 ? ord.peekPos : (navCov.hasPeek ? navCov.peek : myPos)
      hasPeek = true
      return true
  return false

// Pull-back cover for reload, crossfire or repair; supports ~40-55 deg corner-peek pullbacks while
// keeping frontal/angled armor toward the threat instead of turning broadside.
[never_inline]
def public wto_cover_pick_retreat(world : WtoWorldSnap const&; now : float;
                                  myPos, threatPos : float3; avoidEnemies : bool;
                                  slot : WtoBotSlot const&; var outPos, outPeek : float3&;
                                  var hasPeek : bool&) : bool
  hasPeek = false
  outPeek = myPos
  let threatDir = wto_xz_normalize(threatPos - myPos, float3(1.0, 0.0, 0.0))
  let maxRevM = clamp(slot.spec.vMaxRev * 6.5, 11.0, WTO_AI_SM_COVER_MAX_DIST_M + 8.0)
  if !avoidEnemies && wto_cover_try_baked(world, myPos, threatPos, threatDir, maxRevM, slot, outPos, outPeek, hasPeek)
    return true
  let away = -threatDir
  let lat = float3(-threatDir.z, 0.0, threatDir.x)
  let spawnDir = world.teamSpawnValid[slot.army] ? wto_xz_normalize(world.teamSpawnCenter[slot.army] - myPos, away) : away
  var bestScore = 1.0e9
  var found = false
  assume tac = slot.tactics
  if tac.lastCoverValid && (now - tac.lastCoverAt) <= 25.0
    let dOrig = sqrt(wto_xz_dist_sq(myPos, tac.lastCoverPos))
    if dOrig >= 4.0 && dOrig <= (avoidEnemies ? 45.0 : maxRevM)
      if wto_cover_eval_candidate(world, now, myPos, threatPos, spawnDir, avoidEnemies, true, tac.lastCoverPos, slot, bestScore, outPos)
        found = true
  let r1 = avoidEnemies ? 24.0 : min(9.5, maxRevM)
  let r2 = avoidEnemies ? 44.0 : maxRevM
  let spread1 = avoidEnemies ? 0.65 : 0.55
  let spread2 = avoidEnemies ? 0.95 : 0.85
  var offsets : float3[6]
  for z in range(6)
    offsets[z] = float3(0.0, 0.0, 0.0)
  offsets[0] = away * r1
  offsets[1] = wto_xz_normalize(away + lat * spread1, away) * r1
  offsets[2] = wto_xz_normalize(away - lat * spread1, away) * r1
  offsets[3] = away * r2
  offsets[4] = wto_xz_normalize(away + lat * spread2, away) * r2
  offsets[5] = wto_xz_normalize(away - lat * spread2, away) * r2
  for k in range(6)
    if wto_cover_eval_candidate(world, now, myPos, threatPos, spawnDir, avoidEnemies, false, myPos + offsets[k], slot, bestScore, outPos)
      found = true
  if found && !avoidEnemies
    hasPeek = true
    outPeek = (slot.order.valid && slot.order.hasCover && wto_xz_dist_sq(myPos, slot.order.peekPos) <= 64.0) ? slot.order.peekPos : myPos
  return found

[never_inline]
def public wto_cover_pick_candidate(world : WtoWorldSnap const&; now : float;
                                    myPos, threatPos : float3; avoidEnemies : bool;
                                    slot : WtoBotSlot const&; var outPos : float3&) : bool
  var peek = myPos
  var hasPeek = false
  return wto_cover_pick_retreat(world, now, myPos, threatPos, avoidEnemies, slot, outPos, peek, hasPeek)

// Nearby hull-down or corner-peek vantage cover within proactiveCoverM (frontal/diagonal slide).
[never_inline]
def public wto_cover_pick_proactive_duel(world : WtoWorldSnap const&; myPos, threatPos : float3;
                                         reloading : bool; slot : WtoBotSlot const&;
                                         var outGoal, outPeek : float3&; var hasPeek : bool&) : bool
  let tgtEid = !!slot.focus.eid ? slot.focus.eid : slot.perceive.targetEid
  let threatDir = wto_xz_normalize(threatPos - myPos, float3(1.0, 0.0, 0.0))
  let tgtAim = slot.perceive.hasClearLos ? slot.perceive.visibleAimPt : (threatPos + float3(0.0, 1.45, 0.0))
  let muzOff = float3(0.0, max(1.65, slot.spec.muzzleHeightM), 0.0)
  let minSq = wto_sq(WTO_AI_BHV_STANCE_ARRIVE_M)
  var vp = WtoVantagePostOut()
  if wto_navq_vantage_seek(myPos, threatPos, WTO_AI_BHV_PROACTIVE_COVER_M, true, vp) && vp.kind >= 2
    let cand = reloading ? vp.hide : vp.stance
    let hideCheck = (reloading || vp.kind >= 3) ? vp.hide : vp.stance
    if wto_xz_dist_sq(myPos, cand) > minSq && dot(wto_xz_normalize(cand - myPos, threatDir), threatDir) >= -0.25
      let sees = wto_sight_hard_segment_blocked(world, slot.eid, tgtEid, vp.stance + muzOff, tgtAim, 0.0, 0.45, 0.65) == WTO_BLOCK_NONE
      if sees && wto_cover_is_hull_concealed(world, slot.eid, tgtEid, hideCheck, threatPos)
        outGoal = cand
        outPeek = vp.stance
        hasPeek = true
        return true
  var navCov = WtoNavCoverOut()
  if !wto_navq_cover(myPos, threatPos, 4.0, WTO_AI_BHV_PROACTIVE_COVER_M, true, false, navCov)
    return false
  if !wto_cover_is_hull_concealed(world, slot.eid, tgtEid, navCov.pos, threatPos)
    return false
  let stance = (navCov.kind == 2 || !navCov.hasPeek) ? navCov.pos : navCov.peek
  let cand = reloading ? navCov.pos : stance
  if wto_xz_dist_sq(myPos, cand) <= minSq || dot(wto_xz_normalize(cand - myPos, threatDir), threatDir) < -0.25
    return false
  if wto_sight_hard_segment_blocked(world, slot.eid, tgtEid, stance + muzOff, tgtAim, 0.0, 0.45, 0.65) != WTO_BLOCK_NONE
    return false
  outGoal = cand
  outPeek = stance
  hasPeek = true
  return true

[never_inline]
def public wto_cover_pick_advance(world : WtoWorldSnap const&; myPos, threatPos : float3;
                                  slot : WtoBotSlot const&; var outPos, outPeek : float3&;
                                  var hasPeek : bool&) : bool
  return wto_cover_pick_proactive_duel(world, myPos, threatPos, false, slot, outPos, outPeek, hasPeek)

// Walkable point around an obstacle that opens LOS to a close unseen enemy (Q2, 5.3).
[never_inline]
def public wto_cover_pick_seek_pos(world : WtoWorldSnap const&; myPos, unseenPos : float3;
                                   sidePref : float; slot : WtoBotSlot const&; var outPos : float3&) : bool
  let eyeOff = float3(0.0, max(1.85, slot.spec.eyeHeightM), 0.0)
  let tgtEye = unseenPos + float3(0.0, 1.45, 0.0)
  var vp = WtoVantagePostOut()
  if wto_navq_vantage_seek(myPos, unseenPos, 48.0, true, vp) && wto_xz_dist_sq(myPos, vp.stance) >= 25.0
    if wto_sight_hard_segment_blocked(world, slot.eid, INVALID_ENTITY_ID, vp.stance + eyeOff, tgtEye, 0.0, 0.45, 0.65) == WTO_BLOCK_NONE
      outPos = vp.stance
      return true
  let toMe = wto_xz_normalize(myPos - unseenPos, float3(1.0, 0.0, 0.0))
  let baseR = clamp(sqrt(wto_xz_dist_sq(myPos, unseenPos)), 18.0, 40.0)
  let filter = slot.spec.isTracked ? 0 : 1
  var angles : float[6]
  for z in range(6)
    angles[z] = 0.0
  angles[0] = 42.0 * sidePref
  angles[1] = -42.0 * sidePref
  angles[2] = 72.0 * sidePref
  angles[3] = -72.0 * sidePref
  angles[4] = 102.0 * sidePref
  angles[5] = -102.0 * sidePref
  for ring in range(2)
    let dist = ring == 0 ? baseR : min(58.0, baseR * 1.55)
    for i in range(6)
      let rad = angles[i] * WTO_DEG_TO_RAD
      let dir = float3(toMe.x * cos(rad) - toMe.z * sin(rad), 0.0, toMe.x * sin(rad) + toMe.z * cos(rad))
      let raw = wto_clamp_battle_xz(unseenPos + dir * dist, world.battleCenter, world.battleRadius, 35.0)
      var cand = raw
      if !wto_navq_nearest(1, filter, raw, 12.0, cand) && !wto_terrain_point_valid(slot.army, cand)
        continue
      if wto_xz_dist_sq(myPos, cand) < 49.0
        continue
      if wto_sight_hard_segment_blocked(world, slot.eid, INVALID_ENTITY_ID, cand + eyeOff, tgtEye, 0.0, 0.45, 0.65) == WTO_BLOCK_NONE
        outPos = cand
        return true
  return false
