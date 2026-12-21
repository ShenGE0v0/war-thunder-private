// Whole-team commander (Q3 + WP5): fog-of-war intel, task decomposition, vehicle-trait matching,
// `.wtovant` vantage station assignment, distinct A* multi-route dispatch, advantage forward-press,
// capper exit-on-capture, and opening departure stagger.
options indenting = 2
options no_global_heap = true
module wto_ai_commander_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_navquery_common
require %appGame.wtoai.wto_ai_world_common
require %appGame.wtoai.wto_ai_lanes_common
require %appGame.wtoai.wto_ai_lanes_build_common
require %appGame.wtoai.wto_ai_commander_anchors_common
require %appGame.wtoai.wto_ai_commander_posts_common
require %appGame.wtoai.wto_ai_commander_plans_common
require %appGame.wtoai.wto_ai_commander_corridors_common

def private wto_cmd_station_stale(world : WtoWorldSnap const&; army, capIdx : int; now : float;
                                  myPos : float3; lanes : WtoTeamLanes const&; slot : WtoBotSlot const&) : bool
  assume ord = slot.order
  if slot.tactics.stationExposedAt >= 0.0 && (now - slot.tactics.stationExposedAt) < WTO_AI_MACRO_EXPOSE_COOLDOWN_SEC
    if wto_xz_dist_sq(ord.goalPos, slot.tactics.exposedStationPos) < wto_sq(WTO_AI_CMD_STATION_SPACING_M)
      return true
  let capPt = world.caps[capIdx].center
  let toEnemy = wto_lanes_enemy_dir(world, army, capIdx)
  let rel = float3(myPos.x - capPt.x, 0.0, myPos.z - capPt.z)
  if dot(rel, toEnemy) > 30.0 && abs(dot(rel, float3(-toEnemy.z, 0.0, toEnemy.x))) < 420.0
    if dot(float3(ord.goalPos.x - myPos.x, 0.0, ord.goalPos.z - myPos.z), toEnemy) < -35.0
      return true
  var postOff = 0.0
  var postBias = 0.0
  if ord.role != WTO_CMD_ASSAULT && wto_lanes_cap_posture(world, army, capIdx, now, lanes, postOff, postBias)
    if postBias >= 0.85 && dot(float3(ord.goalPos.x - capPt.x, 0.0, ord.goalPos.z - capPt.z), toEnemy) < 25.0
      return true
  return false

[never_inline]
def private wto_cmd_apply_order(world : WtoWorldSnap const&; army : int; now : float; myPos : float3;
                                capIdx, cmdRole, urgency, corridorId, slotRank : int; vantLoaded : bool;
                                lanes : WtoTeamLanes const&; keepStation : bool;
                                var claimed : WtoClaimedPosts&; var capInsiders, capAssigned : int[8]&;
                                var slot : WtoBotSlot&)
  assume ord = slot.order
  let insideCircle = cmdRole == WTO_CMD_ASSAULT
  if insideCircle
    capInsiders[capIdx]++
  capAssigned[capIdx]++
  ord.role = cmdRole
  ord.capIndex = capIdx
  ord.urgency = urgency
  ord.maxStopRangeM = wto_order_max_stop_range(cmdRole, urgency, WTO_AI_FC_MAX_RANGE_M)
  ord.overwatchOutside = !insideCircle
  let useKeep = keepStation && !wto_cmd_station_stale(world, army, capIdx, now, myPos, lanes, slot)
  let nearKills = wto_cmd_death_zone_kills(world, army, useKeep ? ord.goalPos : world.caps[capIdx].center, now)
  ord.cautious = nearKills >= WTO_AI_MACRO_DEATH_ZONE_MIN_KILLS
  if useKeep && !ord.cautious
    wto_posts_claim(ord.goalPos, claimed)
  else
    ord.corridorId = corridorId
    wto_cmd_pick_station(world, army, now, myPos, capIdx, cmdRole, slotRank, vantLoaded, lanes, slot.spec, claimed, ord)
    wto_lanes_assign_route(world, army, capIdx, cmdRole, slotRank, myPos, vantLoaded, lanes, ord)
    wto_cmd_assign_corridor_gate(world, army, capIdx, now, myPos, lanes.navState, slot.spec.isTracked, ord)
    ord.assignedAt = now
  ord.expiresAt = now + max(12.0, WTO_AI_CMD_ROLE_HOLD_SEC * 2.0)
  ord.valid = true

[never_inline]
def private wto_cmd_keep_existing(world : WtoWorldSnap const&; army : int; now : float;
                                  vantLoaded : bool; lanes : WtoTeamLanes const&;
                                  candCount : int; cands : int[64]; candPos : float3[64];
                                  dCount : int; dCap, dRole, dUrg, dCorridor : int[64];
                                  var botUsed, demUsed : bool[64]&; var roleRank : int[6]&;
                                  var claimed : WtoClaimedPosts&;
                                  var capInsiders, capAssigned : int[8]&; var bots : WtoBotSlot[64]&)
  for ci in range(candCount)
    let bIdx = cands[ci]
    assume ord = bots[bIdx].order
    if !ord.valid || (now - ord.assignedAt) >= WTO_AI_CMD_ROLE_HOLD_SEC || now >= ord.expiresAt || ord.capIndex < 0
      continue
    if ord.role == WTO_CMD_ASSAULT && world.caps[ord.capIndex].ownerArmy == army && !world.caps[ord.capIndex].contested
      continue
    var closerToRecall = false
    if ord.role != WTO_CMD_ASSAULT
      let curSq = wto_xz_dist_sq(candPos[ci], world.caps[ord.capIndex].center)
      for rc in range(world.capCount)
        if rc != ord.capIndex && lanes.recallActive[wto_lanes_cap_key(army, rc)] && wto_xz_dist_sq(candPos[ci], world.caps[rc].center) < curSq
          closerToRecall = true
    if closerToRecall
      continue
    var matchDi = -1
    for di in range(dCount)
      if !demUsed[di] && dCap[di] == ord.capIndex && dRole[di] == ord.role
        if dCorridor[di] == ord.corridorId
          matchDi = di
          break
        elif matchDi < 0 && abs(dCorridor[di] - ord.corridorId) <= 1
          matchDi = di
    if matchDi >= 0
      demUsed[matchDi] = true
      botUsed[ci] = true
      let rk = roleRank[clamp(ord.role, 0, 5)]++
      wto_cmd_apply_order(world, army, now, candPos[ci], dCap[matchDi], dRole[matchDi], dUrg[matchDi], ord.corridorId, rk, vantLoaded, lanes, true, claimed, capInsiders, capAssigned, bots[bIdx])

[never_inline]
def private wto_cmd_pick_cand(world : WtoWorldSnap const&; army : int; now : float;
                              lanes : WtoTeamLanes const&; capIdx, role, corr : int;
                              candCount : int; cands : int[64]; candPos : float3[64];
                              normBotLat : float[64]; botUsed : bool[64];
                              bots : WtoBotSlot[64]) : int
  var bestCi = -1
  var bestScore = 1.0e12
  var bestEid = 0xffffffffu
  var postOff = 0.0
  var postBias = 0.0
  wto_lanes_cap_posture(world, army, capIdx, now, lanes, postOff, postBias)
  let tgtPos = world.caps[capIdx].center + wto_lanes_enemy_dir(world, army, capIdx) * (role == WTO_CMD_ASSAULT ? 0.0 : postOff)
  for ci in range(candCount)
    if !botUsed[ci]
      let latCost = abs(normBotLat[ci] - float(corr) * 0.45) * 420.0
      let sc = sqrt(wto_xz_dist_sq(candPos[ci], tgtPos)) * 0.55 + wto_cmd_vehicle_penalty(bots[cands[ci]].spec, role) + latCost
      let eidU = uint(bots[cands[ci]].eid)
      if sc < bestScore - 0.1 || (abs(sc - bestScore) <= 0.1 && eidU < bestEid)
        bestScore = sc
        bestEid = eidU
        bestCi = ci
  return bestCi

[never_inline]
def private wto_cmd_match_and_log(world : WtoWorldSnap const&; army : int; now : float; forceRebalance : bool;
                                  vantLoaded : bool; lanes : WtoTeamLanes const&;
                                  candCount : int; cands : int[64]; candPos : float3[64];
                                  dCount : int; dCap, dRole, dUrg, dCorridor : int[64];
                                  spaaCount : int; var bots : WtoBotSlot[64]&)
  var botUsed : bool[64]
  var demUsed : bool[64]
  for i in range(WTO_MAX_BOTS)
    botUsed[i] = false
    demUsed[i] = false
  var roleRank : int[6]
  for r in range(6)
    roleRank[r] = 0
  var capInsiders : int[8]
  var capAssigned : int[8]
  for c in range(WTO_MAX_CAPS)
    capInsiders[c] = 0
    capAssigned[c] = 0
  var normBotLat : float[64]
  wto_cmd_compute_lat_ranks(world, army, candCount, candPos, normBotLat)
  var claimed = WtoClaimedPosts()
  wto_posts_seed_hazards(world, army, now, bots, claimed)
  if !forceRebalance
    wto_cmd_keep_existing(world, army, now, vantLoaded, lanes, candCount, cands, candPos, dCount, dCap, dRole, dUrg, dCorridor,
      botUsed, demUsed, roleRank, claimed, capInsiders, capAssigned, bots)
  for di in range(dCount)
    if demUsed[di]
      continue
    let bestCi = wto_cmd_pick_cand(world, army, now, lanes, dCap[di], dRole[di], dCorridor[di], candCount, cands, candPos, normBotLat, botUsed, bots)
    if bestCi >= 0
      demUsed[di] = true
      botUsed[bestCi] = true
      let rk = roleRank[clamp(dRole[di], 0, 5)]++
      wto_cmd_apply_order(world, army, now, candPos[bestCi], dCap[di], dRole[di], dUrg[di], dCorridor[di], rk, vantLoaded, lanes, false, claimed, capInsiders, capAssigned, bots[cands[bestCi]])
  wto_cmd_stagger_departure(world, now, candCount, cands, candPos, bots)
  wto_cmd_log_summary(world, army, now, candCount, cands, candPos, capAssigned, capInsiders, spaaCount, bots)

[never_inline]
def private wto_cmd_collect_army(world : WtoWorldSnap const&; army : int; bots : WtoBotSlot[64] const&;
                                 var cands : int[64]&; var candPos : float3[64]&; var candCount : int&;
                                 var spaaIdx : int[64]&; var spaaPos : float3[64]&; var spaaCount : int&;
                                 var alliesNear : int[8]&; var snipersAvail : int&)
  candCount = 0
  spaaCount = 0
  snipersAvail = 0
  for c in range(WTO_MAX_CAPS)
    alliesNear[c] = 0
  for i in range(WTO_MAX_BOTS)
    if !bots[i].used || bots[i].army != army || (WTO_AI_SPLIT_SAM_ENABLED && bots[i].spec.isSplitSam)
      continue
    let uIdx = wto_world_find_unit(world, bots[i].eid)
    if uIdx < 0
      continue
    let p = world.units[uIdx].pos
    if bots[i].spec.role == WTO_ROLE_SPAA
      spaaIdx[spaaCount] = i
      spaaPos[spaaCount] = p
      spaaCount++
    else
      cands[candCount] = i
      candPos[candCount] = p
      candCount++
      if wto_cmd_is_sniper_candidate(bots[i].spec)
        snipersAvail++
      for c in range(world.capCount)
        if wto_xz_dist_sq(p, world.caps[c].center) <= 90000.0
          alliesNear[c]++

[never_inline]
def private wto_cmd_build_demands(world : WtoWorldSnap const&; army, candCount, snipersAvail : int;
                                  alliesNear, enemiesInCap : int[8]; lanes : WtoTeamLanes const&;
                                  var dCap, dRole, dUrg, dCorridor : int[64]&; var dCount : int&) : int
  var primaryCap = 0
  if world.battleMode == WTO_MODE_BTTL
    primaryCap = wto_cmd_plan_bttl(world, army, candCount, snipersAvail, alliesNear, lanes, dCap, dRole, dUrg, dCount)
  elif world.battleMode == WTO_MODE_CONQ || world.capCount == 1
    primaryCap = wto_cmd_plan_conq(world, army, candCount, snipersAvail, alliesNear, lanes, dCap, dRole, dUrg, dCount)
  else
    primaryCap = wto_cmd_plan_dom(world, army, candCount, snipersAvail, alliesNear, lanes, dCap, dRole, dUrg, dCount)
  wto_cmd_apply_recall_demands(army, candCount, lanes, enemiesInCap, dCap, dRole, dUrg, dCount)
  wto_cmd_assign_corridors(world, army, dCount, dCap, dRole, dCorridor)
  return primaryCap

[never_inline]
def private wto_cmd_assign_army(world : WtoWorldSnap const&; army : int; now : float;
                                forceRebalance, vantLoaded : bool; var lanes : WtoTeamLanes&;
                                var bots : WtoBotSlot[64]&)
  var cands, spaaIdx, dCap, dRole, dUrg, dCorridor : int[64]
  var candPos, spaaPos : float3[64]
  for z in range(WTO_MAX_BOTS)
    cands[z] = 0
    spaaIdx[z] = 0
    dCap[z] = 0
    dRole[z] = 0
    dUrg[z] = 0
    dCorridor[z] = 0
    candPos[z] = float3(0.0, 0.0, 0.0)
    spaaPos[z] = float3(0.0, 0.0, 0.0)
  var alliesNear, enemiesInCap : int[8]
  for c in range(WTO_MAX_CAPS)
    alliesNear[c] = 0
    enemiesInCap[c] = 0
  var candCount = 0
  var spaaCount = 0
  var snipersAvail = 0
  wto_cmd_collect_army(world, army, bots, cands, candPos, candCount, spaaIdx, spaaPos, spaaCount, alliesNear, snipersAvail)
  if world.capCount <= 0
    wto_cmd_no_caps(world, army, now, lanes.enemyAirActive[army], candCount, cands, spaaCount, spaaIdx, spaaPos, bots)
    return
  wto_lanes_update_recall(world, army, now, lanes, enemiesInCap)
  if !vantLoaded
    for c in range(world.capCount)
      wto_lanes_ensure_cap(world, army, c, lanes)
  var dCount = 0
  var primaryCap = 0
  if candCount > 0
    primaryCap = wto_cmd_build_demands(world, army, candCount, snipersAvail, alliesNear, enemiesInCap, lanes, dCap, dRole, dUrg, dCorridor, dCount)
    wto_cmd_match_and_log(world, army, now, forceRebalance, vantLoaded, lanes, candCount, cands, candPos, dCount, dCap, dRole, dUrg, dCorridor, spaaCount, bots)
  let pCap = clamp(primaryCap, 0, world.capCount - 1)
  var postOff = 0.0
  var postBias = 0.0
  wto_lanes_cap_posture(world, army, pCap, now, lanes, postOff, postBias)
  let frontPt = wto_cmd_clamp_away_enemy_spawn(world, army, world.caps[pCap].center + wto_lanes_enemy_dir(world, army, pCap) * (postOff * 0.5))
  for si in range(spaaCount)
    wto_cmd_assign_spaa(world, now, spaaPos[si], frontPt, lanes.enemyAirActive[army], bots[spaaIdx[si]])

[never_inline]
def public wto_commander_update_all(world : WtoWorldSnap const&; now : float;
                                    forceRebalance : bool; var lanes : WtoTeamLanes&;
                                    var bots : WtoBotSlot[64]&)
  let vantLoaded = wto_navq_vantage_loaded()
  wto_lanes_gather_intel(world, now, bots, lanes)
  wto_cmd_assign_army(world, 1, now, forceRebalance, vantLoaded, lanes, bots)
  wto_cmd_assign_army(world, 2, now, forceRebalance, vantLoaded, lanes, bots)
