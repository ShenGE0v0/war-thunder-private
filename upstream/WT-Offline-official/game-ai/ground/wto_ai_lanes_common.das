// Team-level flank lanes, fog-of-war enemy knowledge (spotted threats + team radio spots only,
// never omniscient world units), cap recall timers, and enemy air tracking (Q3).
options indenting = 2
options no_global_heap = true
module wto_ai_lanes_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_world_common

let public WTO_LANE_CENTER = 0
let public WTO_LANE_LEFT = 1
let public WTO_LANE_RIGHT = 2

let public WTO_LANES_IDLE = 0
let public WTO_LANES_CENTER = 1
let public WTO_LANES_LEGS = 2
let public WTO_LANES_BUILT = 3

[safe_when_uninitialized]
struct public WtoTeamLanes
  navState : int = 0
  phase : int[16]
  ticket : int[80]
  centerLen : float[16]
  centerMid : float3[16]
  flankValid : bool[32]
  flankRelay : float3[32]
  capSafeSince : float[16]
  clearSince : float[16]
  recallActive : bool[16]
  enemyAirActive : bool[3]
  enemyAirSeenAt : float[3]
  knownCount : int[3]
  knownEid : EntityId[64]
  knownPos : float3[64]

[never_inline]
def public wto_lanes_cap_key(army, capIdx : int) : int
  return clamp(army - 1, 0, 1) * 8 + clamp(capIdx, 0, 7)

[never_inline]
def public wto_lanes_reset(var lanes : WtoTeamLanes&)
  for i in range(16)
    lanes.phase[i] = WTO_LANES_IDLE
    lanes.centerLen[i] = 0.0
    lanes.centerMid[i] = float3(0.0, 0.0, 0.0)
    lanes.capSafeSince[i] = -100.0
    lanes.clearSince[i] = -100.0
    lanes.recallActive[i] = false
  for i in range(32)
    lanes.flankValid[i] = false
    lanes.flankRelay[i] = float3(0.0, 0.0, 0.0)
  for i in range(80)
    lanes.ticket[i] = 0
  for a in range(3)
    lanes.enemyAirActive[a] = false
    lanes.enemyAirSeenAt[a] = -100.0
    lanes.knownCount[a] = 0

def public wto_lanes_enemy_dir(world : WtoWorldSnap const&; army, capIdx : int) : float3
  let enemy = army == 1 ? 2 : 1
  let capPt = world.caps[capIdx].center
  let mySpawn = world.teamSpawnValid[army] ? world.teamSpawnCenter[army] : world.battleCenter
  let fallback = wto_xz_normalize(capPt - mySpawn, float3(1.0, 0.0, 0.0))
  if world.teamSpawnValid[enemy]
    let toSp = wto_xz_normalize(world.teamSpawnCenter[enemy] - capPt, fallback)
    if world.teamSpawnValid[army]
      let axis = wto_xz_normalize(world.teamSpawnCenter[enemy] - mySpawn, toSp)
      return wto_xz_normalize(axis * 0.6 + toSp * 0.4, toSp)
    return toSp
  return fallback

def public wto_lanes_route_clear_push(world : WtoWorldSnap const&; army, capIdx : int; now : float;
                                      lanes : WtoTeamLanes const&) : bool
  if capIdx < 0 || capIdx >= world.capCount || now <= world.matchStartAt + 45.0
    return false
  let k = wto_lanes_cap_key(army, capIdx)
  return lanes.clearSince[k] >= 0.0 && (now - lanes.clearSince[k]) >= WTO_AI_CMD_ROUTE_CLEAR_PUSH_SEC

[never_inline]
def public wto_lanes_cap_posture(world : WtoWorldSnap const&; army, capIdx : int; now : float;
                                 lanes : WtoTeamLanes const&;
                                 var outFwdOffset, outFwdBias : float&) : bool
  outFwdOffset = 0.0
  outFwdBias = 0.0
  if capIdx < 0 || capIdx >= world.capCount
    return false
  let enemy = army == 1 ? 2 : 1
  var ownedCaps = 0
  var enemyCaps = 0
  for c in range(world.capCount)
    if world.caps[c].ownerArmy == army
      ownedCaps++
    elif world.caps[c].ownerArmy == enemy
      enemyCaps++
  let allDomOwned = world.capCount >= 2 && ownedCaps == world.capCount
  let conqOwned = (world.battleMode == WTO_MODE_CONQ || world.capCount == 1) && world.caps[capIdx].ownerArmy == army && !world.caps[capIdx].contested
  let clearPush = wto_lanes_route_clear_push(world, army, capIdx, now, lanes) && !world.caps[capIdx].contested
  if allDomOwned || conqOwned || clearPush
    outFwdOffset = WTO_AI_CMD_ADV_PUSH_OFFSET_M
    outFwdBias = 0.90
    return true
  if world.capCount >= 3 && ownedCaps >= 2 && ownedCaps > enemyCaps
    if world.caps[capIdx].ownerArmy != army
      outFwdOffset = WTO_AI_CMD_ADV_PUSH_OFFSET_M * 0.65
      outFwdBias = 0.60
      return true
    if !world.caps[capIdx].contested
      outFwdOffset = 85.0
      outFwdBias = 0.45
  return false

def private wto_lanes_add_known(army : int; eid : EntityId; pos : float3; var lanes : WtoTeamLanes&)
  let base = (army - 1) * 32
  let n = lanes.knownCount[army]
  for i in range(n)
    if (!!eid && lanes.knownEid[base + i] == eid) || wto_xz_dist_sq(lanes.knownPos[base + i], pos) < 144.0
      lanes.knownPos[base + i] = pos
      return
  if n < 32
    lanes.knownEid[base + n] = eid
    lanes.knownPos[base + n] = pos
    lanes.knownCount[army] = n + 1

// Collects only enemies known to each team: live threat entries of its bots and active radio spots.
[never_inline]
def public wto_lanes_gather_intel(world : WtoWorldSnap const&; now : float; bots : WtoBotSlot[64] const&;
                                  var lanes : WtoTeamLanes&)
  for a in range(1, 3)
    lanes.knownCount[a] = 0
    var sawAir = false
    for i in range(WTO_MAX_BOTS)
      if !bots[i].used || bots[i].army != a
        continue
      if !!bots[i].perceive.airEid
        sawAir = true
      for k in range(bots[i].threat.count)
        assume e = bots[i].threat.entries[k]
        wto_lanes_add_known(a, e.eid, e.pos, lanes)
    for r in range(WTO_MAX_RADIO)
      assume sp = world.radioSpots[r]
      if sp.untilAt > now && sp.army == a
        wto_lanes_add_known(a, sp.targetEid, sp.pos, lanes)
    if sawAir
      lanes.enemyAirSeenAt[a] = now
    lanes.enemyAirActive[a] = sawAir || (now - lanes.enemyAirSeenAt[a]) <= 12.0

// Counts team-known enemies within `radiusM` of `center`.
def public wto_lanes_known_near(army : int; center : float3; radiusM : float; lanes : WtoTeamLanes const&) : int
  let base = (army - 1) * 32
  let rSq = radiusM * radiusM
  var cnt = 0
  for i in range(lanes.knownCount[army])
    if wto_xz_dist_sq(lanes.knownPos[base + i], center) <= rSq
      cnt++
  return cnt

[never_inline]
def public wto_lanes_update_recall(world : WtoWorldSnap const&; army : int; now : float;
                                   var lanes : WtoTeamLanes&; var outEnemiesInCap : int[8]&)
  for c in range(WTO_MAX_CAPS)
    outEnemiesInCap[c] = 0
  for c in range(world.capCount)
    let k = wto_lanes_cap_key(army, c)
    let toEnemy = wto_lanes_enemy_dir(world, army, c)
    let approachPt = world.caps[c].center + toEnemy * 180.0
    if wto_lanes_known_near(army, approachPt, 240.0, lanes) > 0 || world.caps[c].contested
      lanes.clearSince[k] = now
    elif lanes.clearSince[k] < 0.0
      lanes.clearSince[k] = max(now, world.matchStartAt)
    if world.caps[c].ownerArmy != army
      lanes.recallActive[k] = false
      lanes.capSafeSince[k] = now
      continue
    let losing = world.caps[c].contested || abs(world.caps[c].progress) < 96.0
    let inZone = wto_lanes_known_near(army, world.caps[c].center, world.caps[c].radius + 8.0, lanes)
    outEnemiesInCap[c] = losing ? max(1, inZone) : 0
    if losing
      if !lanes.recallActive[k] && WTO_AI_DIAG_TELEMETRY
        print("WTO_AI|RECALL|t={now}|army={army}|cap={c}|enemies={outEnemiesInCap[c]}|contested={world.caps[c].contested}\n")
      lanes.recallActive[k] = true
      lanes.capSafeSince[k] = now
    elif lanes.recallActive[k] && (now - lanes.capSafeSince[k]) >= WTO_AI_CMD_RECALL_SAFE_SEC
      lanes.recallActive[k] = false
