// Sight-based team task planner (Q3 + WP5): dynamic ticket-driven urgency, sniper/flank/overwatch
// vantage splits, zero-turtling back-cap discipline, forward enemy-half screen on cap/route
// advantage, and capped hair-trigger-free recall.
options indenting = 2
options no_global_heap = true
module wto_ai_commander_plans_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_lanes_common

[never_inline]
def private wto_cmd_push_demands(capIdx, role, urgency, count : int;
                                 var dCap : int[64]&; var dRole : int[64]&; var dUrg : int[64]&;
                                 var dCount : int&)
  for _k in range(count)
    if dCount >= WTO_MAX_BOTS
      return
    dCap[dCount] = capIdx
    dRole[dCount] = role
    dUrg[dCount] = urgency
    dCount++

// HIGH urgency only under genuine ticket/score deficit or an owned cap actively de-capping.
[never_inline]
def public wto_cmd_offense_urgency(world : WtoWorldSnap const&; army : int) : int
  let enemy = army == 1 ? 2 : 1
  var ownedCaps = 0
  var enemyCaps = 0
  for c in range(world.capCount)
    if world.caps[c].ownerArmy == army
      ownedCaps++
      if world.caps[c].contested || abs(world.caps[c].progress) < 96.0
        return WTO_URGENCY_HIGH
    elif world.caps[c].ownerArmy == enemy
      enemyCaps++
  if world.ticketsValid
    let myTickets = world.teamTickets[army]
    let enemyTickets = world.teamTickets[enemy]
    let maxT = max(1.0, world.teamMaxTickets[army])
    if (myTickets / maxT) <= WTO_AI_CMD_URGENT_TICKET_RATIO || (ownedCaps < enemyCaps && myTickets < enemyTickets * 0.85)
      return WTO_URGENCY_HIGH
  return WTO_URGENCY_MED

def private wto_cmd_allow_capper(world : WtoWorldSnap const&; army, capIdx, alliesNear : int;
                                 lanes : WtoTeamLanes const&) : bool
  assume cap = world.caps[capIdx]
  if cap.ownerArmy == army
    return false
  let knownNear = wto_lanes_known_near(army, cap.center, cap.radius + 190.0, lanes)
  if cap.ownerArmy == 0
    return knownNear == 0 || alliesNear >= knownNear + 1
  return (knownNear == 0 && !cap.contested) || (alliesNear >= max(2, knownNear + 1))

// Splits `share` vehicles attacking/contesting `capIdx`: <= 1 capper, 38% outer snipers/flankers
// across wide corridors, and inner overwatch/defend, pushed in specialist-first order.
[never_inline]
def private wto_cmd_split_attack(world : WtoWorldSnap const&; army, capIdx, share, snipersAvail, alliesNear : int;
                                 urg : int; lanes : WtoTeamLanes const&;
                                 var dCap : int[64]&; var dRole : int[64]&; var dUrg : int[64]&;
                                 var dCount : int&)
  if share <= 0
    return
  let nCap = wto_cmd_allow_capper(world, army, capIdx, alliesNear, lanes) ? 1 : 0
  if nCap > 0
    wto_cmd_push_demands(capIdx, WTO_CMD_ASSAULT, urg, nCap, dCap, dRole, dUrg, dCount)
  let outside = share - nCap
  if outside <= 0
    return
  let outerTotal = outside >= 2 ? max(1, int(round(float(outside) * WTO_AI_CMD_OUTER_CORRIDOR_SHARE))) : 0
  let wantSnipe = outerTotal >= 2 ? ((outerTotal + 1) / 2) : (snipersAvail > 0 ? outerTotal : 0)
  let nSnipe = min(snipersAvail, wantSnipe)
  let nFlank = outerTotal - nSnipe
  let rem = outside - outerTotal
  let nCut = (rem + 1) / 2
  let nWatch = rem - nCut
  wto_cmd_push_demands(capIdx, WTO_CMD_RESERVE, WTO_URGENCY_MED, nSnipe, dCap, dRole, dUrg, dCount)
  wto_cmd_push_demands(capIdx, WTO_CMD_FLANK, urg, nFlank, dCap, dRole, dUrg, dCount)
  wto_cmd_push_demands(capIdx, WTO_CMD_OVERWATCH, urg, nCut, dCap, dRole, dUrg, dCount)
  wto_cmd_push_demands(capIdx, WTO_CMD_DEFEND, urg, nWatch, dCap, dRole, dUrg, dCount)

// Forward Enemy-Half Screen (3/3 Domination or owned uncontested 1/1 Conquest).
[never_inline]
def private wto_cmd_push_forward_screen(capIdx, share, snipersAvail, urg : int;
                                        var dCap : int[64]&; var dRole : int[64]&; var dUrg : int[64]&;
                                        var dCount : int&)
  if share <= 0
    return
  let outerTotal = share >= 2 ? max(1, int(round(float(share) * WTO_AI_CMD_OUTER_CORRIDOR_SHARE))) : 0
  let nSnipe = min(snipersAvail, outerTotal >= 2 ? ((outerTotal + 1) / 2) : 0)
  let nFlank = outerTotal - nSnipe
  let nCut = max(0, share - outerTotal)
  wto_cmd_push_demands(capIdx, WTO_CMD_RESERVE, WTO_URGENCY_MED, nSnipe, dCap, dRole, dUrg, dCount)
  wto_cmd_push_demands(capIdx, WTO_CMD_FLANK, urg, nFlank, dCap, dRole, dUrg, dCount)
  wto_cmd_push_demands(capIdx, WTO_CMD_OVERWATCH, urg, nCut, dCap, dRole, dUrg, dCount)

[never_inline]
def public wto_cmd_plan_bttl(world : WtoWorldSnap const&; army, n, snipersAvail : int;
                             alliesNear : int[8]; lanes : WtoTeamLanes const&;
                             var dCap : int[64]&; var dRole : int[64]&; var dUrg : int[64]&;
                             var dCount : int&) : int
  let spawnPt = world.teamSpawnValid[army] ? world.teamSpawnCenter[army] : world.battleCenter
  var enemyCap = 0
  var friendlyCap = 0
  var bestEnemyD = 1.0e12
  var bestFriendD = 1.0e12
  for c in range(world.capCount)
    let dSq = wto_xz_dist_sq(spawnPt, world.caps[c].center)
    if world.caps[c].ownerArmy != army && dSq < bestEnemyD
      bestEnemyD = dSq
      enemyCap = c
    elif world.caps[c].ownerArmy == army && dSq < bestFriendD
      bestFriendD = dSq
      friendlyCap = c
  let homeThreat = world.caps[friendlyCap].contested || wto_lanes_known_near(army, world.caps[friendlyCap].center, world.caps[friendlyCap].radius + 260.0, lanes) > 0
  let nHome = homeThreat ? (n >= 4 ? clamp(n / 4, 1, 2) : 0) : (n >= 5 ? 1 : 0)
  let defUrg = world.caps[friendlyCap].contested ? WTO_URGENCY_HIGH : WTO_URGENCY_LOW
  wto_cmd_push_demands(friendlyCap, WTO_CMD_DEFEND, defUrg, nHome, dCap, dRole, dUrg, dCount)
  let offUrg = wto_cmd_offense_urgency(world, army)
  wto_cmd_split_attack(world, army, enemyCap, n - nHome, snipersAvail, alliesNear[enemyCap], offUrg, lanes, dCap, dRole, dUrg, dCount)
  return enemyCap

[never_inline]
def public wto_cmd_plan_conq(world : WtoWorldSnap const&; army, n, snipersAvail : int;
                             alliesNear : int[8]; lanes : WtoTeamLanes const&;
                             var dCap : int[64]&; var dRole : int[64]&; var dUrg : int[64]&;
                             var dCount : int&) : int
  let offUrg = wto_cmd_offense_urgency(world, army)
  if world.caps[0].ownerArmy != army
    wto_cmd_split_attack(world, army, 0, n, snipersAvail, alliesNear[0], offUrg, lanes, dCap, dRole, dUrg, dCount)
    return 0
  if !world.caps[0].contested && abs(world.caps[0].progress) >= 96.0
    wto_cmd_push_forward_screen(0, n, snipersAvail, WTO_URGENCY_MED, dCap, dRole, dUrg, dCount)
    return 0
  let outerTotal = n >= 3 ? max(1, int(round(float(n) * WTO_AI_CMD_OUTER_CORRIDOR_SHARE))) : 0
  let nSnipe = min(snipersAvail, outerTotal >= 2 ? ((outerTotal + 1) / 2) : 0)
  let nFlank = outerTotal - nSnipe
  let rem = n - outerTotal
  let nWatch = max(1, (rem + 1) / 2)
  let nCut = max(0, rem - nWatch)
  wto_cmd_push_demands(0, WTO_CMD_RESERVE, WTO_URGENCY_MED, nSnipe, dCap, dRole, dUrg, dCount)
  wto_cmd_push_demands(0, WTO_CMD_FLANK, WTO_URGENCY_MED, nFlank, dCap, dRole, dUrg, dCount)
  wto_cmd_push_demands(0, WTO_CMD_OVERWATCH, WTO_URGENCY_HIGH, nCut, dCap, dRole, dUrg, dCount)
  wto_cmd_push_demands(0, WTO_CMD_DEFEND, WTO_URGENCY_HIGH, nWatch, dCap, dRole, dUrg, dCount)
  return 0

def private wto_dom_pick_objectives(world : WtoWorldSnap const&; army : int; alliesNear : int[8];
                                    var homeCap, mainCap, secCap : int&)
  let mySpawn = world.teamSpawnValid[army] ? world.teamSpawnCenter[army] : world.battleCenter
  let enemy = army == 1 ? 2 : 1
  let eSpawn = world.teamSpawnValid[enemy] ? world.teamSpawnCenter[enemy] : world.battleCenter
  homeCap = -1
  mainCap = -1
  secCap = -1
  var bestMainSc = 1.0e12
  for c in range(world.capCount)
    if world.caps[c].ownerArmy == army
      continue
    let dMy = sqrt(wto_xz_dist_sq(world.caps[c].center, mySpawn))
    let dEn = sqrt(wto_xz_dist_sq(world.caps[c].center, eSpawn))
    if world.caps[c].ownerArmy == 0 && dMy < dEn * 0.78 && homeCap < 0
      homeCap = c
      continue
    let sc = sqrt(wto_xz_dist_sq(world.caps[c].center, world.battleCenter)) - float(alliesNear[c]) * 45.0
    if sc < bestMainSc
      secCap = mainCap
      bestMainSc = sc
      mainCap = c
    elif secCap < 0
      secCap = c
  if mainCap < 0
    mainCap = homeCap
    homeCap = -1

[never_inline]
def private wto_dom_owned_defenders(world : WtoWorldSnap const&; army, mainCap : int;
                                    lanes : WtoTeamLanes const&; var rem : int&;
                                    var dCap : int[64]&; var dRole : int[64]&; var dUrg : int[64]&;
                                    var dCount : int&)
  let enemy = army == 1 ? 2 : 1
  let eSpawn = world.teamSpawnValid[enemy] ? world.teamSpawnCenter[enemy] : world.battleCenter
  var ownedCaps = 0
  var guardCap = -1
  var bestGuardD = 1.0e12
  for c in range(world.capCount)
    if world.caps[c].ownerArmy == army
      ownedCaps++
      let dSq = wto_xz_dist_sq(world.caps[c].center, eSpawn)
      if !world.caps[c].contested && dSq < bestGuardD
        bestGuardD = dSq
        guardCap = c
  let minReserve = mainCap >= 0 ? 2 : 0
  for c in range(world.capCount)
    if world.caps[c].ownerArmy != army || rem <= minReserve
      continue
    let losing = world.caps[c].contested || abs(world.caps[c].progress) < 96.0
    let nearEnemy = wto_lanes_known_near(army, world.caps[c].center, world.caps[c].radius + 260.0, lanes)
    var keep = 0
    var urg = WTO_URGENCY_LOW
    if losing
      keep = min(2, rem - minReserve)
      urg = WTO_URGENCY_HIGH
    elif nearEnemy > 0
      keep = min(1, rem - minReserve)
      urg = WTO_URGENCY_MED
    elif mainCap >= 0
      keep = ownedCaps >= 2 ? ((c == guardCap && rem >= 5) ? 1 : 0) : (rem >= 7 ? 1 : 0)
    if keep > 0
      wto_cmd_push_demands(c, WTO_CMD_DEFEND, urg, keep, dCap, dRole, dUrg, dCount)
      rem -= keep

def private wto_dom_pick_fwd_cap(world : WtoWorldSnap const&; army : int) : int
  let enemy = army == 1 ? 2 : 1
  let eSpawn = world.teamSpawnValid[enemy] ? world.teamSpawnCenter[enemy] : world.battleCenter
  var fwdCap = 0
  var bestD = 1.0e12
  for c in range(world.capCount)
    let dSq = wto_xz_dist_sq(world.caps[c].center, eSpawn)
    if dSq < bestD
      bestD = dSq
      fwdCap = c
  return fwdCap

[never_inline]
def public wto_cmd_plan_dom(world : WtoWorldSnap const&; army, n, snipersAvail : int;
                            alliesNear : int[8]; lanes : WtoTeamLanes const&;
                            var dCap : int[64]&; var dRole : int[64]&; var dUrg : int[64]&;
                            var dCount : int&) : int
  var homeCap = -1
  var mainCap = -1
  var secCap = -1
  wto_dom_pick_objectives(world, army, alliesNear, homeCap, mainCap, secCap)
  var rem = n
  wto_dom_owned_defenders(world, army, mainCap, lanes, rem, dCap, dRole, dUrg, dCount)
  let offUrg = wto_cmd_offense_urgency(world, army)
  if mainCap < 0
    let fwdCap = wto_dom_pick_fwd_cap(world, army)
    wto_cmd_push_forward_screen(fwdCap, rem, snipersAvail, WTO_URGENCY_MED, dCap, dRole, dUrg, dCount)
    return fwdCap
  let maxCap = max(3, int(ceil(float(n) * WTO_AI_CMD_DOM_MAX_CAP_SHARE)))
  var snipersLeft = snipersAvail
  if homeCap >= 0 && rem >= 3
    let homeShare = (secCap >= 0 && rem >= 9) ? min(maxCap, max(2, rem / 4)) : (secCap < 0 && rem > maxCap ? min(maxCap, rem - maxCap) : 1)
    let sH = homeShare == 1 ? 0 : min(snipersLeft, (snipersAvail * homeShare + n / 2) / max(1, n))
    snipersLeft -= sH
    if homeShare == 1
      wto_cmd_push_demands(homeCap, WTO_CMD_ASSAULT, offUrg, 1, dCap, dRole, dUrg, dCount)
    else
      wto_cmd_split_attack(world, army, homeCap, homeShare, sH, alliesNear[homeCap], offUrg, lanes, dCap, dRole, dUrg, dCount)
    rem -= homeShare
  let mainShare = secCap >= 0 ? min(maxCap, max(1, (rem * 7 + 5) / 12)) : min(maxCap, rem)
  let secShare = secCap >= 0 ? min(maxCap, rem - mainShare) : 0
  let extra = max(0, rem - mainShare - secShare)
  let sM = min(snipersLeft, (snipersAvail * mainShare + n / 2) / max(1, n))
  wto_cmd_split_attack(world, army, mainCap, mainShare, sM, alliesNear[mainCap], offUrg, lanes, dCap, dRole, dUrg, dCount)
  if secShare > 0
    let sS = min(snipersLeft - sM, extra > 0 ? (snipersLeft - sM + 1) / 2 : (snipersLeft - sM))
    wto_cmd_split_attack(world, army, secCap, secShare, sS, alliesNear[secCap], WTO_URGENCY_MED, lanes, dCap, dRole, dUrg, dCount)
    snipersLeft -= sS
  if extra > 0
    wto_cmd_push_forward_screen(wto_dom_pick_fwd_cap(world, army), extra, max(0, snipersLeft - sM), WTO_URGENCY_MED, dCap, dRole, dUrg, dCount)
  return mainCap

[never_inline]
def public wto_cmd_apply_recall_demands(army, n : int; lanes : WtoTeamLanes const&;
                                        enemiesInCap : int[8];
                                        var dCap : int[64]&; var dRole : int[64]&;
                                        var dUrg : int[64]&; dCount : int)
  let maxShare = max(1, int(float(n) * WTO_AI_CMD_RECALL_MAX_SHARE))
  for c in range(WTO_MAX_CAPS)
    if !lanes.recallActive[wto_lanes_cap_key(army, c)]
      continue
    let needed = min(maxShare, enemiesInCap[c] + 1)
    var curDef = 0
    for di in range(dCount)
      if dCap[di] == c && (dRole[di] == WTO_CMD_DEFEND || dRole[di] == WTO_CMD_OVERWATCH)
        dUrg[di] = WTO_URGENCY_HIGH
        curDef++
    var di = dCount - 1
    while di >= 0 && curDef < needed
      if dCap[di] != c && dRole[di] != WTO_CMD_ASSAULT
        dCap[di] = c
        dRole[di] = (curDef & 1) == 0 ? WTO_CMD_DEFEND : WTO_CMD_OVERWATCH
        dUrg[di] = WTO_URGENCY_HIGH
        curDef++
      di--
