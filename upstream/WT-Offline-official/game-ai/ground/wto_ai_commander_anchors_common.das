// Vehicle suitability matching, death-zone queries, SPAA rear placement, and commander telemetry (Q3).
options indenting = 2
options no_global_heap = true
module wto_ai_commander_anchors_common shared

require ecs
require math
require DagorMath
require Dacoll
require PhysMat
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_terrain_common

[never_inline]
def public wto_cmd_is_sniper_candidate(spec : WtoVehicleSpec const&) : bool
  if spec.hasAtgm || spec.role == WTO_ROLE_TD || !spec.hasTurret
    return true
  if spec.isAutocannon
    return false
  return spec.effectiveRangeM >= 780.0 || spec.hasApfsds || spec.hasLaserRf || spec.hasOpticalRf || spec.muzzleSpeedMps >= WTO_AI_CMD_SNIPER_MUZZLE_MIN_MPS

// Cost adjustment (in equivalent metres) matching vehicle traits from game files to Q3 tasks:
//   ASSAULT (0)   = enter circle to cap (fast lights/mediums; never casemate TDs or ATGMs)
//   FLANK (1)     = wide flank (lights & fast vehicles)
//   OVERWATCH (2) = cut enemy approach routes (MBTs, heavies, TDs)
//   DEFEND (3)    = watch capture circle from outside
//   RESERVE (4)   = long-range support / snipe (ATGMs, casemate, TDs & high-velocity MBTs)
[never_inline]
def public wto_cmd_vehicle_penalty(spec : WtoVehicleSpec const&; cmdRole : int) : float
  if cmdRole == WTO_CMD_ASSAULT
    if spec.hasAtgm || !spec.hasTurret
      return 520.0
    if spec.role == WTO_ROLE_HEAVY
      return 180.0
    let speedBonus = clamp((spec.vMaxFwd - 11.0) * 32.0, -60.0, 220.0)
    return (spec.role == WTO_ROLE_LIGHT ? -140.0 : -30.0) - speedBonus
  if cmdRole == WTO_CMD_FLANK
    if !spec.hasTurret || spec.role == WTO_ROLE_HEAVY
      return 340.0
    let speedBonus = clamp((spec.vMaxFwd - 11.5) * 28.0, -40.0, 180.0)
    return (spec.role == WTO_ROLE_LIGHT ? -160.0 : 0.0) - speedBonus
  if cmdRole == WTO_CMD_RESERVE
    if spec.hasAtgm
      return -380.0
    if spec.role == WTO_ROLE_TD || !spec.hasTurret
      return -220.0
    if !spec.isAutocannon && (spec.effectiveRangeM >= 780.0 || spec.hasApfsds || spec.hasLaserRf || spec.hasOpticalRf || spec.muzzleSpeedMps >= WTO_AI_CMD_SNIPER_MUZZLE_MIN_MPS)
      var bonus = -90.0
      if spec.hasLaserRf
        bonus -= 65.0
      elif spec.hasOpticalRf
        bonus -= 30.0
      if spec.hasApfsds
        bonus -= 45.0
      return bonus
    return spec.role == WTO_ROLE_LIGHT ? 160.0 : 40.0
  if cmdRole == WTO_CMD_OVERWATCH || cmdRole == WTO_CMD_DEFEND
    if spec.hasAtgm
      return cmdRole == WTO_CMD_OVERWATCH ? -60.0 : 90.0
    let rangeBonus = (cmdRole == WTO_CMD_OVERWATCH && spec.effectiveRangeM >= 780.0 && (spec.hasLaserRf || spec.hasApfsds)) ? -35.0 : 0.0
    if spec.role == WTO_ROLE_TD || spec.role == WTO_ROLE_HEAVY
      return -110.0 + rangeBonus
    if spec.role == WTO_ROLE_MEDIUM
      return -70.0 + rangeBonus
    return 90.0
  return 0.0

[never_inline]
def public wto_cmd_log_summary(world : WtoWorldSnap const&; army : int; now : float;
                               candCount : int; cands : int[64]; candPos : float3[64];
                               capAssigned, capInsiders : int[8]; spaaCount : int;
                               bots : WtoBotSlot[64])
  if !WTO_AI_DIAG_TELEMETRY
    return
  var rCnt : int[6]
  for r in range(6)
    rCnt[r] = 0
  rCnt[WTO_CMD_SPAA] = spaaCount
  var atFront = 0
  for ci in range(candCount)
    assume b = bots[cands[ci]]
    rCnt[clamp(b.order.role, 0, 5)]++
    if b.order.capIndex >= 0 && wto_xz_dist_sq(candPos[ci], world.caps[b.order.capIndex].center) <= 90000.0
      atFront++
  print("WTO_AI|CMD|t={now}|army={army}|mode={world.battleMode}|n={candCount}|roles={rCnt[0]}/{rCnt[1]}/{rCnt[2]}/{rCnt[3]}/{rCnt[4]}/{rCnt[5]}|caps={capAssigned[0]}/{capAssigned[1]}/{capAssigned[2]}|in={capInsiders[0]}/{capInsiders[1]}/{capInsiders[2]}|front={atFront}\n")

[never_inline]
def public wto_cmd_death_zone_kills(world : WtoWorldSnap const&; army : int; pos : float3; now : float) : int
  let radSq = wto_sq(WTO_AI_MACRO_DEATH_ZONE_RAD_M)
  var kills = 0
  for i in range(WTO_MAX_DEATHS)
    assume d = world.deaths[i]
    if d.army == army && (now - d.at) <= WTO_AI_MACRO_DEATH_ZONE_TTL_SEC && wto_xz_dist_sq(pos, d.pos) <= radSq
      kills++
  return kills

[never_inline]
def public wto_cmd_clamp_away_enemy_spawn(world : WtoWorldSnap const&; army : int; pos : float3) : float3
  let enemyArmy = army == 1 ? 2 : 1
  if enemyArmy < 1 || enemyArmy > 2 || !world.teamSpawnValid[enemyArmy]
    return pos
  let eSpawn = world.teamSpawnCenter[enemyArmy]
  let minDist = WTO_AI_MACRO_ENEMY_SPAWN_AVOID_M
  let dSq = wto_xz_dist_sq(pos, eSpawn)
  if dSq >= minDist * minDist
    return pos
  let away = wto_xz_normalize(pos - eSpawn, float3(1.0, 0.0, 0.0))
  return float3(eSpawn.x + away.x * minDist, pos.y, eSpawn.z + away.z * minDist)

[never_inline]
def private wto_cmd_has_open_sky(pos : float3) : bool
  var p0 = pos + float3(0.0, 2.5, 0.0)
  let up = float3(0.0, 1.0, 0.0)
  return !rayhit_normalized(p0, up, 45.0, ETF_ALL, PHYSMAT_INVALID)

[never_inline]
def private wto_cmd_pick_spaa_anchor(world : WtoWorldSnap const&; army : int; eid : EntityId;
                                     now : float; myPos, frontPt : float3; airActive : bool) : float3
  let spawnPt = world.teamSpawnValid[army] ? world.teamSpawnCenter[army] : myPos
  let toFront = wto_xz_normalize(frontPt - spawnPt, float3(1.0, 0.0, 0.0))
  let lat = float3(-toFront.z, 0.0, toFront.x)
  let followOff = airActive ? (WTO_AI_CMD_SPAA_FOLLOW_OFFSET_M * 1.15) : WTO_AI_CMD_SPAA_FOLLOW_OFFSET_M
  let base = lerp(spawnPt, frontPt, 0.32) - toFront * (followOff * 0.25)
  let tickIdx = max(0, int(now / max(5.0, WTO_AI_MACRO_SPAA_RELOCATE_SEC)))
  var picked = myPos
  var foundOpen = false
  for attempt in range(5)
    let phase = int((uint(eid) + uint(tickIdx) + uint(attempt)) % 5u)
    var cand = wto_clamp_battle_xz(base + lat * (float(phase - 2) * 44.0), world.battleCenter, world.battleRadius, 45.0)
    cand = wto_cmd_clamp_away_enemy_spawn(world, army, cand)
    if !wto_terrain_point_valid(army, cand)
      continue
    if !foundOpen
      picked = cand
    if wto_cmd_has_open_sky(cand)
      picked = cand
      foundOpen = true
      break
  return picked

[never_inline]
def public wto_cmd_assign_spaa(world : WtoWorldSnap const&; now : float; myPos, frontPt : float3;
                               airActive : bool; var slot : WtoBotSlot&)
  let army = slot.army
  assume ord = slot.order
  let shotTriggered = slot.fire.lastShotAt > ord.spaaRelocateAt - WTO_AI_MACRO_SPAA_RELOCATE_SEC && (now - slot.fire.lastShotAt) > 3.0
  if !ord.spaaAnchorValid || now >= ord.spaaRelocateAt || shotTriggered
    ord.spaaAnchorPos = wto_cmd_pick_spaa_anchor(world, army, slot.eid, now, myPos, frontPt, airActive)
    ord.spaaAnchorValid = true
    ord.spaaRelocateAt = now + WTO_AI_MACRO_SPAA_RELOCATE_SEC
  ord.role = WTO_CMD_SPAA
  ord.capIndex = -1
  ord.laneId = 0
  ord.corridorId = 0
  ord.corridorGateValid = false
  ord.corridorGateReached = false
  ord.corridorGatePos = float3(0.0, 0.0, 0.0)
  ord.routeIdx = -1
  ord.routeRelayValid = false
  ord.routeWaypointCount = 0
  ord.routeWaypointIdx = 0
  ord.rallyHold = false
  ord.hasCover = false
  ord.preciseStance = false
  ord.hasAltGoal = false
  ord.retreatPtCount = 0
  ord.hasWatchDir = true
  ord.watchDir = wto_xz_normalize(frontPt - ord.spaaAnchorPos, float3(1.0, 0.0, 0.0))
  ord.goalPos = ord.spaaAnchorPos
  ord.urgency = airActive ? WTO_URGENCY_MED : WTO_URGENCY_LOW
  ord.maxStopRangeM = wto_order_max_stop_range(WTO_CMD_SPAA, ord.urgency, WTO_AI_FC_MAX_RANGE_M)
  ord.overwatchOutside = true
  ord.cautious = false
  ord.assignedAt = now
  ord.expiresAt = now + WTO_AI_MACRO_SPAA_RELOCATE_SEC
  ord.valid = true
