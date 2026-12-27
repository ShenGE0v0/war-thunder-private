// Ground RB autonomous air waves: both teams continuously field high-altitude air-superiority
// fighters and SEAD / ground-attack aircraft independently of whether the local human spawns a
// fixed-wing aircraft.
//
// The server supplies per-team candidate lists and stock loadouts via customBots:
//   - fighters: wtoInterceptCountA/B & wtoInterceptEntriesA/B
//   - SEAD:     wtoSeadCountA/B & wtoSeadEntriesA/B
// forwarded verbatim through `wtoInterceptPlan`.
//
// Pacing & caps (unlimited total aircraft per battle):
//   - Fighters: open t = 50 s (slot stagger 3 s, team2 stagger 2 s), up to 10 airborne/team,
//     reinforce 40 s after loss, `wtoInterceptorBot` <-> `wtoInterceptorRtbBot` when slot 8
//     (`aam`) hits 0.
//   - SEAD:     hidden by default (`WTO_SEAD_ENABLED = false`) until the unit AI integration
//     (ground targets / weapon handoff) is fixed. When enabled: open t = 65 s (slot stagger
//     12 s, team2 stagger 3 s), up to 2 airborne/team, reinforce 40 s after loss,
//     `wtoSeadBot` <-> `wtoInterceptorRtbBot` when strike ordnance (slots 3/4/7/9) hits 0.
//     Every 12 s while in combat, assigns surviving enemy air-defence vehicles (`wto_aa_*`)
//     via `unitAttackTarget`; falls back to `fire_at_will` on ground units when enemy air
//     defence is wiped out.
//
// Telemetry:
//   WTO_AI|INTERCEPT_READY, INTERCEPT_SPAWN, INTERCEPT_PLAN, INTERCEPT_PRESENT, INTERCEPT_STATE,
//   INTERCEPT_RTB, INTERCEPT_REARMED, INTERCEPT_RELAUNCH, INTERCEPT_DOWN, INTERCEPT_MISSING,
//   INTERCEPT_FAIL,
//   WTO_AI|SEAD_SPAWN, SEAD_PLAN, SEAD_PRESENT, SEAD_TARGET, SEAD_STATE, SEAD_RTB, SEAD_REARMED,
//   SEAD_RELAUNCH, SEAD_DOWN, SEAD_MISSING, SEAD_FAIL.
options indenting = 2
options no_global_heap = true
module wto_ai_interceptor_common shared

require ecs
require app
require math
require strings
require Dacoll
require DagorMath
require DagorDataBlock
require Mission
require Unit
require Weapon
require Plane
require FlightModelWrap
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_world_types_common
require %appGame.wtoai.wto_ai_air_defence_common
require %appGame.wtoai.wto_ai_split_sam_common

let public WTO_INTERCEPT_ENABLED : bool = true
let private WTO_INTERCEPT_OPEN_SEC = 50.0
let private WTO_INTERCEPT_SLOT_STAGGER_SEC = 3.0
let private WTO_INTERCEPT_TEAM2_STAGGER_SEC = 2.0
let private WTO_INTERCEPT_MAX_ACTIVE = 10
let private WTO_INTERCEPT_REINFORCE_SEC = 40.0
let private WTO_INTERCEPT_TICK_SEC = 0.1
let private WTO_INTERCEPT_VERIFY_TIMEOUT_SEC = 8.0
let private WTO_INTERCEPT_STATE_LOG_SEC = 2.0
let private WTO_INTERCEPT_BOOST_SPEED = 260.0
let private WTO_INTERCEPT_BEHTREE = "wtoInterceptorBot"
let private WTO_INTERCEPT_BEHTREE_RTB = "wtoInterceptorRtbBot"
let private WTO_INTERCEPT_TOTAL_SLOTS = 20

// SEAD / ground-attack wave pacing and geometry.
// Temporarily hidden: unit AI integration (ground targets / weapon handoff) is unresolved.
// Flip to true to re-enable the SEAD / ground-attack wave.
let private WTO_SEAD_ENABLED : bool = false
let private WTO_SEAD_OPEN_SEC = 65.0
let private WTO_SEAD_SLOT_STAGGER_SEC = 12.0
let private WTO_SEAD_TEAM2_STAGGER_SEC = 3.0
let private WTO_SEAD_MAX_ACTIVE = 2
let private WTO_SEAD_REINFORCE_SEC = 40.0
let private WTO_SEAD_BOOST_SPEED = 250.0
let private WTO_SEAD_BEHTREE = "wtoSeadBot"
let private WTO_SEAD_TARGET_REFRESH_SEC = 12.0
let private WTO_SEAD_RTB_MIN_AGE_SEC = 8.0
// Preferred synthetic standoff is 20 km from the battle centre; when the candidate has no
// terrain under it (off-map or unloaded mesh) the search contracts toward 12.5 km.
let private WTO_SEAD_SYNTH_DIST_M = 20000.0
let private WTO_SEAD_SYNTH_SLOT_DIST_M = 0.0
let private WTO_SEAD_FLANK_M = 3500.0
let private WTO_SEAD_SLOT0_ALT_M = 2400.0
let private WTO_SEAD_SLOT1_ALT_M = 3000.0

// WeaponTriggers indices verified in aces.exe parseTrigger table (0x72c8970).
let private WTO_TRIG_MG = 0
let private WTO_TRIG_CANNON = 1
let private WTO_TRIG_ADD_GUN = 2
let private WTO_TRIG_ROCKETS = 3
let private WTO_TRIG_BOMBS = 4
let private WTO_TRIG_ATGM = 7
let private WTO_TRIG_AAM = 8
let private WTO_TRIG_GBU = 9
let private WTO_TRIG_COUNTERMEASURES = 14

let private WTO_INTERCEPT_PHASE_COMBAT = 0
let private WTO_INTERCEPT_PHASE_RTB = 1
let private WTO_INTERCEPT_PHASE_REARMED = 2
let private WTO_INTERCEPT_RTB_MIN_AGE_SEC = 5.0
let private WTO_INTERCEPT_RELAUNCH_AGL_M = 120.0
let private WTO_INTERCEPT_RELAUNCH_SPD_MPS = 100.0

let private WTO_INTERCEPT_MIN_AIR_SPAWN_DIST_M = 12500.0
let private WTO_INTERCEPT_ENGINE_OFFSET_M = 700.0
let private WTO_INTERCEPT_AIR_SPAWN_BASE_ALT_M = 1600.0
let private WTO_INTERCEPT_SYNTH_DIST_M = 20000.0
let private WTO_INTERCEPT_SYNTH_SLOT_DIST_M = 0.0
let private WTO_INTERCEPT_SYNTH_MIN_DIST_M = 12500.0
let private WTO_INTERCEPT_SYNTH_STEP_M = 1000.0
let private WTO_SEAD_SYNTH_MIN_DIST_M = 12500.0
let private WTO_SEAD_SYNTH_STEP_M = 1000.0
let private WTO_AIR_SPAWN_GROUND_CLEAR_M = 1400.0
let private WTO_AIR_SPAWN_PROBE_TOP_M = 9000.0
let private WTO_AIR_SPAWN_PROBE_DROP_M = 14000.0
let private WTO_AIR_SPAWN_MAP_MARGIN_M = 500.0
let private WTO_AIR_SRC_ENGINE = 1
let private WTO_AIR_SRC_SYNTH = 2
let private WTO_AIR_SRC_HOME = 3
let private WTO_INTERCEPT_FLANK_TEAM1_M = 10500.0
let private WTO_INTERCEPT_FLANK_TEAM2_M = 13000.0
let private WTO_INTERCEPT_AIR_MERGE_FLANK_M = 6000.0
let private WTO_INTERCEPT_SLOT0_ALT_M = 1600.0
let private WTO_INTERCEPT_SLOT1_ALT_M = 2600.0

// Tracks 2 teams * 10 concurrent fighter slots + 2 teams * 2 concurrent SEAD slots.
// No string fields (options no_global_heap = true).
[safe_when_uninitialized]
struct public WtoInterceptorState
  ready : bool = false
  readyLogged : bool = false
  scheduleInit : bool = false
  nextTickAt : float = -100.0
  totalSpawned : int[3]
  spawnSeq : int = 0
  activeEid : EntityId[20]
  activeAlive : bool[20]
  activeSeen : bool[20]
  presentLogged : bool[20]
  slotSeq : int[20]
  hadAam : bool[20]
  rtbPhase : int[20]
  spawnFwd : float3[20]
  spawnAt : float[20]
  nextSpawnAt : float[20]
  nextStateAt : float[20]
  emptyWarned : bool[3]
  seadTotalSpawned : int[3]
  seadSpawnSeq : int = 0
  seadActiveEid : EntityId[4]
  seadActiveAlive : bool[4]
  seadActiveSeen : bool[4]
  seadPresentLogged : bool[4]
  seadSlotSeq : int[4]
  seadHadStrike : bool[4]
  seadRtbPhase : int[4]
  seadSpawnFwd : float3[4]
  seadSpawnAt : float[4]
  seadNextSpawnAt : float[4]
  seadNextStateAt : float[4]
  seadNextTargetAt : float[4]
  seadEmptyWarned : bool[3]

// Queries the server's per-team interceptor plan (`name|preset|mod1,mod2;...`).
// Strings only live inside the callback; module state never stores them.
def private wto_intercept_with_team_plan(army : int; isSead : bool; cb : block<(entries : string; count : int) : void>)
  using() <| $(var blk : DataBlock)
    call_mission_action("wtoInterceptPlan", blk)
    if isSead
      if army == 1
        invoke(cb, datablock_getStr(blk, "seadEntriesA", ""), datablock_getInt(blk, "seadCountA", 0))
      else
        invoke(cb, datablock_getStr(blk, "seadEntriesB", ""), datablock_getInt(blk, "seadCountB", 0))
    else
      if army == 1
        invoke(cb, datablock_getStr(blk, "entriesA", ""), datablock_getInt(blk, "countA", 0))
      else
        invoke(cb, datablock_getStr(blk, "entriesB", ""), datablock_getInt(blk, "countB", 0))

def private wto_intercept_entry_at(entries : string; index : int; cb : block<(piece : string) : void>)
  var from = 0
  var cur = 0
  while from <= length(entries)
    let sep = find(entries, ";", from)
    let piece = sep < 0 ? slice(entries, from) : slice(entries, from, sep)
    if !empty(piece)
      if cur == index
        invoke(cb, piece)
        return
      cur++
    if sep < 0
      return
    from = sep + 1

// One '|'-separated field of an entry piece: 0 = vehicle class, 1 = preset, 2 = mods CSV.
def private wto_intercept_field(piece : string; which : int) : string
  var from = 0
  var cur = 0
  while true
    let sep = find(piece, "|", from)
    if cur == which
      return sep < 0 ? slice(piece, from) : slice(piece, from, sep)
    if sep < 0
      return ""
    from = sep + 1
    cur++

// Spreads picks across the candidate list by (army, totalSpawned, slot, now).
def private wto_intercept_pick(count : int; now : float; army : int; slot : int; spawned : int) : int
  if count <= 1
    return 0
  var x = spawned * 131 + army * 37 + slot * 17 + int(now * 13.0)
  if x < 0
    x = -x
  return x % count

def private wto_intercept_apply_mods(var init : ComponentsInitializer; modsCsv : string)
  if empty(modsCsv)
    return
  using() <| $(var mods : StringList)
    var from = 0
    while from <= length(modsCsv)
      let sep = find(modsCsv, ",", from)
      let piece = sep < 0 ? slice(modsCsv, from) : slice(modsCsv, from, sep)
      if !empty(piece)
        mods |> push(piece)
      if sep < 0
        break
      from = sep + 1
    if length(mods) > 0
      init |> set("unit_params__modList", mods)

// Exact remaining ammo for a single WeaponTriggers slot (0=MG, 1=cannon, 2=add_gun, 3=rockets,
// 4=bombs, 7=atgm, 8=aam, 9=guided bombs, 14=cm).
def private wto_intercept_trigger_ammo(unit : Unit const?; trigger : int) : int
  if unit == null || unit.weap == null
    return 0
  var total = 0
  for w in unit.weap.Weapons |> get_weapons_by_trigger(trigger)
    if w != null && !w.isDummyGun
      let gun = as_gun(w)
      total += gun != null ? max(max(gun.currentBulletSet.bulletsCount, w.countBullets), int(gun.currentLoadedAmmoCount)) : max(0, w.countBullets)
  return total

def private wto_intercept_gun_ammo(unit : Unit const?) : int
  return (wto_intercept_trigger_ammo(unit, WTO_TRIG_MG)
    + wto_intercept_trigger_ammo(unit, WTO_TRIG_CANNON)
    + wto_intercept_trigger_ammo(unit, WTO_TRIG_ADD_GUN))

def private wto_intercept_agl(pos : float3) : float
  var dist = 5000.0
  if tracedown_normalized(pos, dist, ETF_LMESH | ETF_HEIGHTMAP)
    return dist
  return 5000.0

// Nearest active aircraft respawn point of the same team, used as RTB recovery-progress
// telemetry. Returns -1.0 when the mission exposes none.
def private wto_intercept_nearest_rp_dist(army : int; x, z : float) : float
  var best = -1.0
  get_respawn_points() <| $(active, resptype, team, p)
    if !active || team != army || resptype != "aircraft"
      return
    let dx = p.x - x
    let dz = p.z - z
    let d = sqrt(dx * dx + dz * dz)
    if best < 0.0 || d < best
      best = d
  return best

// Hot-swaps a named wave aircraft's top-level behavior tree via native unitLoadBehTree.
def private wto_intercept_set_tree(missionName : string; treeName : string)
  using() <| $(var blk : DataBlock)
    add(blk, "objects", missionName)
    add(blk, "loadType", "tree")
    add(blk, "name", treeName)
    call_mission_action("unitLoadBehTree", blk)

def private wto_battle_axis(world : WtoWorldSnap const&) : float3
  if world.teamSpawnValid[1] && world.teamSpawnValid[2]
    return wto_xz_normalize(float3(world.teamSpawnCenter[2].x - world.teamSpawnCenter[1].x, 0.0, world.teamSpawnCenter[2].z - world.teamSpawnCenter[1].z), float3(1.0, 0.0, 0.0))
  elif world.teamSpawnValid[1]
    return wto_xz_normalize(float3(world.battleCenter.x - world.teamSpawnCenter[1].x, 0.0, world.battleCenter.z - world.teamSpawnCenter[1].z), float3(1.0, 0.0, 0.0))
  elif world.teamSpawnValid[2]
    return wto_xz_normalize(float3(world.teamSpawnCenter[2].x - world.battleCenter.x, 0.0, world.teamSpawnCenter[2].z - world.battleCenter.z), float3(1.0, 0.0, 0.0))
  return float3(1.0, 0.0, 0.0)

// Read the playable map rectangle (level mapCoord0/mapCoord1) forwarded by the server through
// native wtoInterceptPlan as "minX|maxX|minZ|maxZ". Missing bounds mean a custom map: the
// terrain probe still applies, but there is no rectangle to reject candidates against.
def private wto_air_plan_bounds(var minX, maxX, minZ, maxZ : float&) : bool
  var ok = false
  using() <| $(var blk : DataBlock)
    call_mission_action("wtoInterceptPlan", blk)
    let raw = datablock_getStr(blk, "airBounds", "")
    if empty(raw)
      return
    var vals : float[4]
    vals[0] = 0.0
    vals[1] = 0.0
    vals[2] = 0.0
    vals[3] = 0.0
    var from = 0
    var idx = 0
    while from <= length(raw)
      let sep = find(raw, "|", from)
      let piece = sep < 0 ? slice(raw, from) : slice(raw, from, sep)
      if !empty(piece) && idx < 4
        vals[idx] = to_float(piece)
        idx++
      if sep < 0
        break
      from = sep + 1
    if idx == 4
      minX = vals[0]
      maxX = vals[1]
      minZ = vals[2]
      maxZ = vals[3]
      ok = true
  return ok

def private wto_air_bounds_ok(x, z, minX, maxX, minZ, maxZ : float; hasBounds : bool) : bool
  if !hasBounds
    return true
  let margin = WTO_AIR_SPAWN_MAP_MARGIN_M
  return x >= minX + margin && x <= maxX - margin && z >= minZ + margin && z <= maxZ - margin

// Downward terrain probe for air-wave spawn candidates. A miss means the candidate is off the
// loaded terrain mesh (or over water), so the caller rejects it rather than spawning blind.
def private wto_air_spawn_ground_y(world : WtoWorldSnap const&; x, z : float; var outGndY : float&) : bool
  let topY = max(world.battleCenter.y + WTO_AIR_SPAWN_PROBE_TOP_M, WTO_AIR_SPAWN_PROBE_TOP_M)
  var drop = WTO_AIR_SPAWN_PROBE_DROP_M
  var norm = float3(0.0, 1.0, 0.0)
  if tracedown_normalized(float3(x, topY, z), drop, norm, ETF_LMESH | ETF_HEIGHTMAP)
    outGndY = topY - drop
    return true
  return false

// Original aircraft respawn points are inside the mission's map bounds. Accept the farthest
// active point whose original position keeps the BVR standoff and whose actual spawn (shifted
// when possible, original point otherwise) passes both the map rectangle and a terrain probe.
def private wto_air_engine_spawn(world : WtoWorldSnap const&; army : int; offX, offZ : float;
                                 minX, maxX, minZ, maxZ : float; hasBounds : bool;
                                 var outPos : float3&; var outGndY : float&) : bool
  var found = false
  var bestDistSq = 0.0
  var bestPos = float3(0.0, 0.0, 0.0)
  var bestGnd = 0.0
  get_respawn_points() <| $(active, resptype, team, p)
    if !active || team != army || resptype != "aircraft"
      return
    let rdx = p.x - world.battleCenter.x
    let rdz = p.z - world.battleCenter.z
    let rawD2 = rdx * rdx + rdz * rdz
    if rawD2 < WTO_INTERCEPT_MIN_AIR_SPAWN_DIST_M * WTO_INTERCEPT_MIN_AIR_SPAWN_DIST_M || rawD2 <= bestDistSq
      return
    var gx = p.x + offX
    var gz = p.z + offZ
    var gy = 0.0
    if !wto_air_bounds_ok(gx, gz, minX, maxX, minZ, maxZ, hasBounds) || !wto_air_spawn_ground_y(world, gx, gz, gy)
      gx = p.x
      gz = p.z
      if !wto_air_bounds_ok(gx, gz, minX, maxX, minZ, maxZ, hasBounds) || !wto_air_spawn_ground_y(world, gx, gz, gy)
        return
    found = true
    bestDistSq = rawD2
    bestPos = float3(gx, p.y, gz)
    bestGnd = gy
  if found
    outPos = bestPos
    outGndY = bestGnd
    return true
  return false

// Walks the preferred standoff ring down toward the map core until a candidate is inside the
// playable rectangle and has a real terrain hit, then clears the ground by the configured margin.
def private wto_air_synth_ring(world : WtoWorldSnap const&; dir : float3; startDist, minDist, stepM, desiredAlt : float;
                               minX, maxX, minZ, maxZ : float; hasBounds : bool;
                               var pos : float3&; var outGndY : float&) : bool
  var dist = startDist
  while dist >= minDist - 0.5
    let px = world.battleCenter.x + dir.x * dist
    let pz = world.battleCenter.z + dir.z * dist
    if wto_air_bounds_ok(px, pz, minX, maxX, minZ, maxZ, hasBounds)
      var gy = 0.0
      if wto_air_spawn_ground_y(world, px, pz, gy)
        let alt = max(world.battleCenter.y + desiredAlt, gy + WTO_AIR_SPAWN_GROUND_CLEAR_M)
        pos = float3(px, alt, pz)
        outGndY = gy
        return true
    if dist <= minDist + 1.0
      break
    dist = max(minDist, dist - stepM)
  return false

// Final in-map fallback: a friendly ground spawn / battle centre must itself have a terrain hit
// before an aircraft is created here. A probe miss returns false so the caller skips the spawn.
def private wto_air_home_spawn(world : WtoWorldSnap const&; army : int; desiredAlt : float;
                               var pos : float3&; var outGndY : float&) : bool
  var base = world.battleCenter
  if world.teamSpawnValid[army]
    base = world.teamSpawnCenter[army]
  var gy = 0.0
  if !wto_air_spawn_ground_y(world, base.x, base.z, gy)
    return false
  outGndY = gy
  pos = float3(base.x, max(world.battleCenter.y + desiredAlt, gy + WTO_AIR_SPAWN_GROUND_CLEAR_M), base.z)
  return true

// Asymmetric flank BVR corridor spawn pose: prefers a safe original aircraft respawn point,
// then a terrain-probed 20 km synthetic ring shrunk toward 12.5 km, then an in-map fallback.
def private wto_intercept_spawn_pose(world : WtoWorldSnap const&; army : int; slot : int;
                                     now : float; seq : int; var pos : float3&; var fwd : float3&;
                                     var outGndY : float&; var outSrc : int&) : bool
  let axis = wto_battle_axis(world)
  let flankSide = wto_xz_normalize(cross(float3(0.0, 1.0, 0.0), axis), float3(0.0, 0.0, 1.0))
  let backDir = army == 1 ? -axis : axis
  let sign = slot % 2 == 0 ? -1.0 : 1.0
  var hash = (int(now * 17.0) + seq * 53 + army * 29 + slot * 11) % 7
  if hash < 0
    hash = -hash
  let jitter = float(hash - 3) * 120.0

  let slotAlt = WTO_INTERCEPT_SLOT0_ALT_M + float(slot % 4) * 350.0
  let teamFlank = army == 1 ? WTO_INTERCEPT_FLANK_TEAM1_M : WTO_INTERCEPT_FLANK_TEAM2_M
  var minX = 0.0
  var maxX = 0.0
  var minZ = 0.0
  var maxZ = 0.0
  let hasBounds = wto_air_plan_bounds(minX, maxX, minZ, maxZ)
  let engineOff = sign * (WTO_INTERCEPT_ENGINE_OFFSET_M + float(slot / 2) * 400.0) + jitter * 0.5
  var enginePos = float3(0.0, 0.0, 0.0)
  var engineGnd = 0.0
  if wto_air_engine_spawn(world, army, flankSide.x * engineOff, flankSide.z * engineOff,
                          minX, maxX, minZ, maxZ, hasBounds, enginePos, engineGnd)
    pos = float3(
      enginePos.x,
      max(enginePos.y, max(world.battleCenter.y + slotAlt, engineGnd + WTO_AIR_SPAWN_GROUND_CLEAR_M)),
      enginePos.z
    )
    outGndY = engineGnd
    outSrc = WTO_AIR_SRC_ENGINE
    let mergeAir = float3(
      world.battleCenter.x + flankSide.x * WTO_INTERCEPT_AIR_MERGE_FLANK_M,
      pos.y,
      world.battleCenter.z + flankSide.z * WTO_INTERCEPT_AIR_MERGE_FLANK_M
    )
    fwd = wto_xz_normalize(float3(mergeAir.x - pos.x, 0.0, mergeAir.z - pos.z), -backDir)
    return true
  let dist0 = WTO_INTERCEPT_SYNTH_DIST_M + float(slot) * WTO_INTERCEPT_SYNTH_SLOT_DIST_M
  let lat = teamFlank + sign * 900.0 + jitter
  let dir = wto_xz_normalize(float3(backDir.x * dist0 + flankSide.x * lat, 0.0, backDir.z * dist0 + flankSide.z * lat), backDir)
  if wto_air_synth_ring(world, dir, dist0, WTO_INTERCEPT_SYNTH_MIN_DIST_M, WTO_INTERCEPT_SYNTH_STEP_M, slotAlt,
                        minX, maxX, minZ, maxZ, hasBounds, pos, outGndY)
    outSrc = WTO_AIR_SRC_SYNTH
    let mergePt = float3(
      world.battleCenter.x + flankSide.x * teamFlank,
      pos.y,
      world.battleCenter.z + flankSide.z * teamFlank
    )
    fwd = wto_xz_normalize(float3(mergePt.x - pos.x, 0.0, mergePt.z - pos.z), -backDir)
    return true
  if wto_air_home_spawn(world, army, slotAlt, pos, outGndY)
    outSrc = WTO_AIR_SRC_HOME
    fwd = wto_xz_normalize(float3(world.battleCenter.x - pos.x, 0.0, world.battleCenter.z - pos.z), -backDir)
    return true
  outSrc = 0
  return false

// SEAD spawn pose: prefers a safe original aircraft point, then the same terrain-probed 20 km
// synthetic ring with contraction toward 12.5 km, inbound toward the enemy air-defence belt.
def private wto_sead_spawn_pose(world : WtoWorldSnap const&; army : int; slot : int;
                                now : float; seq : int; var pos : float3&; var fwd : float3&;
                                var outGndY : float&; var outSrc : int&) : bool
  let axis = wto_battle_axis(world)
  let flankSide = wto_xz_normalize(cross(float3(0.0, 1.0, 0.0), axis), float3(0.0, 0.0, 1.0))
  let backDir = army == 1 ? -axis : axis
  let sign = slot == 0 ? -1.0 : 1.0
  var hash = (int(now * 23.0) + seq * 61 + army * 31 + slot * 13) % 7
  if hash < 0
    hash = -hash
  let jitter = float(hash - 3) * 140.0
  let lat = sign * WTO_SEAD_FLANK_M + jitter
  let alt = slot == 0 ? WTO_SEAD_SLOT0_ALT_M : WTO_SEAD_SLOT1_ALT_M
  var minX = 0.0
  var maxX = 0.0
  var minZ = 0.0
  var maxZ = 0.0
  let hasBounds = wto_air_plan_bounds(minX, maxX, minZ, maxZ)
  let engineOff = sign * WTO_INTERCEPT_ENGINE_OFFSET_M + jitter * 0.5
  var enginePos = float3(0.0, 0.0, 0.0)
  var engineGnd = 0.0
  if wto_air_engine_spawn(world, army, flankSide.x * engineOff, flankSide.z * engineOff,
                          minX, maxX, minZ, maxZ, hasBounds, enginePos, engineGnd)
    pos = float3(
      enginePos.x,
      max(enginePos.y, max(world.battleCenter.y + alt, engineGnd + WTO_AIR_SPAWN_GROUND_CLEAR_M)),
      enginePos.z
    )
    outGndY = engineGnd
    outSrc = WTO_AIR_SRC_ENGINE
  else
    let dist0 = WTO_SEAD_SYNTH_DIST_M + float(slot) * WTO_SEAD_SYNTH_SLOT_DIST_M
    let dir = wto_xz_normalize(float3(backDir.x * dist0 + flankSide.x * lat, 0.0, backDir.z * dist0 + flankSide.z * lat), backDir)
    if wto_air_synth_ring(world, dir, dist0, WTO_SEAD_SYNTH_MIN_DIST_M, WTO_SEAD_SYNTH_STEP_M, alt,
                          minX, maxX, minZ, maxZ, hasBounds, pos, outGndY)
      outSrc = WTO_AIR_SRC_SYNTH
    elif wto_air_home_spawn(world, army, alt, pos, outGndY)
      outSrc = WTO_AIR_SRC_HOME
    else
      outSrc = 0
      return false
  let enemy = army == 1 ? 2 : 1
  let aimPt = world.teamSpawnValid[enemy] ? world.teamSpawnCenter[enemy] : world.battleCenter
  fwd = wto_xz_normalize(float3(aimPt.x - pos.x, 0.0, aimPt.z - pos.z), -backDir)
  return true

def private wto_intercept_create(world : WtoWorldSnap const&; now : float; army : int; slot : int;
                                 seq : int; teamSpawned : int; var emptyWarned : bool&;
                                 var outFwd : float3&) : EntityId
  var created = INVALID_ENTITY_ID
  wto_intercept_with_team_plan(army, false) <| $(entries, count)
    if count <= 0 || empty(entries)
      if !emptyWarned
        emptyWarned = true
        print("WTO_AI|INTERCEPT_FAIL|t={now}|army={army}|slot={slot}|reason=empty_plan|count={count}\n")
      return
    let pickIdx = wto_intercept_pick(count, now, army, slot, teamSpawned)
    wto_intercept_entry_at(entries, pickIdx) <| $(piece)
      let cls = wto_intercept_field(piece, 0)
      let preset = wto_intercept_field(piece, 1)
      let modsCsv = wto_intercept_field(piece, 2)
      if empty(cls)
        print("WTO_AI|INTERCEPT_FAIL|t={now}|army={army}|slot={slot}|reason=empty_class|idx={pickIdx}\n")
        return
      var pos = float3(0.0, 0.0, 0.0)
      var fwd = float3(1.0, 0.0, 0.0)
      var gndY = 0.0
      var src = 0
      if !wto_intercept_spawn_pose(world, army, slot, now, seq, pos, fwd, gndY, src)
        print("WTO_AI|INTERCEPT_FAIL|t={now}|army={army}|slot={slot}|reason=no_spawn_post\n")
        return
      outFwd = fwd
      var tm : float3x4
      tm[0] = fwd
      tm[1] = float3(0.0, 1.0, 0.0)
      tm[2] = normalize(cross(fwd, float3(0.0, 1.0, 0.0)))
      tm[3] = pos
      let missionName = "wto_air_{army}_{slot}_{seq}"
      let eid = createEntity("aircraft+unit_init_params") <| $(init)
        init |> set("unit__className", cls)
        init |> set("unit__missionName", missionName)
        init |> set("transform", tm)
        init |> set("team", army)
        init |> set("unit__ownsUnitId", true)
        init |> set("unit_params__isPlayersOwnedUnit", false)
        init |> set("unit_params__behTreeName", WTO_INTERCEPT_BEHTREE)
        init |> set("setting__aiEnabled", true)
        init |> set("setting__attack_type", "fire_at_will")
        init |> set("setting__crewSkillK", 1.0)
        init |> set("setting__accuracy", 1.0)
        init |> set("setting__targetAir", true)
        init |> set("setting__targetGnd", false)
        init |> set("setting__targetAAA", false)
        init |> set("setting__weapons", preset)
        wto_intercept_apply_mods(init, modsCsv)
      created = eid
      let dxBc = pos.x - world.battleCenter.x
      let dzBc = pos.z - world.battleCenter.z
      let distBc = sqrt(dxBc * dxBc + dzBc * dzBc)
      print("WTO_AI|INTERCEPT_SPAWN|t={now}|army={army}|slot={slot}|eid={uint(eid)}|name={missionName}|cls={cls}|preset={preset}|mods={modsCsv}|idx={pickIdx}/{count}|tree={WTO_INTERCEPT_BEHTREE}|distBc={distBc}|gndY={gndY}|src={src == WTO_AIR_SRC_ENGINE ? "engine" : (src == WTO_AIR_SRC_SYNTH ? "synth" : "home")}|x={pos.x}|y={pos.y}|z={pos.z}\n")
  return created

def private wto_sead_create(world : WtoWorldSnap const&; now : float; army : int; slot : int;
                            seq : int; teamSpawned : int; var emptyWarned : bool&;
                            var outFwd : float3&) : EntityId
  var created = INVALID_ENTITY_ID
  wto_intercept_with_team_plan(army, true) <| $(entries, count)
    if count <= 0 || empty(entries)
      if !emptyWarned
        emptyWarned = true
        print("WTO_AI|SEAD_FAIL|t={now}|army={army}|slot={slot}|reason=empty_plan|count={count}\n")
      return
    let pickIdx = wto_intercept_pick(count, now, army, slot + 10, teamSpawned)
    wto_intercept_entry_at(entries, pickIdx) <| $(piece)
      let cls = wto_intercept_field(piece, 0)
      let preset = wto_intercept_field(piece, 1)
      let modsCsv = wto_intercept_field(piece, 2)
      if empty(cls)
        print("WTO_AI|SEAD_FAIL|t={now}|army={army}|slot={slot}|reason=empty_class|idx={pickIdx}\n")
        return
      var pos = float3(0.0, 0.0, 0.0)
      var fwd = float3(1.0, 0.0, 0.0)
      var gndY = 0.0
      var src = 0
      if !wto_sead_spawn_pose(world, army, slot, now, seq, pos, fwd, gndY, src)
        print("WTO_AI|SEAD_FAIL|t={now}|army={army}|slot={slot}|reason=no_spawn_post\n")
        return
      outFwd = fwd
      var tm : float3x4
      tm[0] = fwd
      tm[1] = float3(0.0, 1.0, 0.0)
      tm[2] = normalize(cross(fwd, float3(0.0, 1.0, 0.0)))
      tm[3] = pos
      let missionName = "wto_sead_{army}_{slot}_{seq}"
      let eid = createEntity("aircraft+unit_init_params") <| $(init)
        init |> set("unit__className", cls)
        init |> set("unit__missionName", missionName)
        init |> set("transform", tm)
        init |> set("team", army)
        init |> set("unit__ownsUnitId", true)
        init |> set("unit_params__isPlayersOwnedUnit", false)
        init |> set("unit_params__behTreeName", WTO_SEAD_BEHTREE)
        init |> set("setting__aiEnabled", true)
        init |> set("setting__attack_type", "fire_at_will")
        init |> set("setting__crewSkillK", 1.0)
        init |> set("setting__accuracy", 1.0)
        init |> set("setting__targetAir", false)
        init |> set("setting__targetGnd", true)
        init |> set("setting__targetAAA", true)
        init |> set("setting__weapons", preset)
        wto_intercept_apply_mods(init, modsCsv)
      created = eid
      let dxBc = pos.x - world.battleCenter.x
      let dzBc = pos.z - world.battleCenter.z
      let distBc = sqrt(dxBc * dxBc + dzBc * dzBc)
      print("WTO_AI|SEAD_SPAWN|t={now}|army={army}|slot={slot}|eid={uint(eid)}|name={missionName}|cls={cls}|preset={preset}|mods={modsCsv}|idx={pickIdx}/{count}|tree={WTO_SEAD_BEHTREE}|distBc={distBc}|gndY={gndY}|src={src == WTO_AIR_SRC_ENGINE ? "engine" : (src == WTO_AIR_SRC_SYNTH ? "synth" : "home")}|x={pos.x}|y={pos.y}|z={pos.z}\n")
  return created

// Assigns surviving enemy air-defence vehicles (single SPAA, split-SAM FCS & launchers) as
// prioritized mission targets for one SEAD aircraft. Falls back to fire_at_will when wiped out.
def private wto_sead_assign_targets(now : float; army : int; slot : int; seq : int;
                                    eid : EntityId; tu : Unit?;
                                    airdef : WtoAirDefState const&; sam : WtoSplitSamState const&)
  let enemyArmy = army == 1 ? 2 : 1
  let seadName = "wto_sead_{army}_{slot}_{seq}"
  var targetCount = 0
  using() <| $(var blk : DataBlock)
    add(blk, "object", seadName)
    for i in range(airdef.count)
      assume u = airdef.units[i]
      if u.used && u.alive && u.kind == WTO_AIRDEF_SINGLE && u.army == enemyArmy && u.tagSeq > 0
        add(blk, "target", "wto_aa_{enemyArmy}_{u.tagSeq}")
        targetCount++
    for i in range(WTO_SPLIT_SAM_MAX_BATTERIES)
      assume b = sam.batteries[i]
      if !b.used || b.army != enemyArmy
        continue
      if b.fcsAlive && b.fcsTagSeq > 0
        add(blk, "target", "wto_aa_{enemyArmy}_fcs_{b.fcsTagSeq}")
        targetCount++
      for j in range(b.launcherCount)
        if b.launcherAlive[j] && b.launcherTagSeq[j] > 0
          add(blk, "target", "wto_aa_{enemyArmy}_l_{b.launcherTagSeq[j]}")
          targetCount++
    if targetCount > 0
      add(blk, "attack_type", "attack_target")
      add(blk, "keepDeadUnitsInTargetList", false)
      call_mission_action("unitAttackTarget", blk)
  if targetCount == 0 && tu != null
    set_unit_attack_type(tu, "fire_at_will")
  print("WTO_AI|SEAD_TARGET|t={now}|army={army}|slot={slot}|eid={uint(eid)}|name={seadName}|targets={targetCount}|mode={targetCount > 0 ? "aa" : "ground"}\n")

// Per-tick driver, called right after the world snapshot is refreshed (10 Hz).
def public wto_intercept_tick(world : WtoWorldSnap const&; now : float;
                              airdef : WtoAirDefState const&; sam : WtoSplitSamState const&;
                              var st : WtoInterceptorState&)
  if !WTO_INTERCEPT_ENABLED || !world.valid
    return
  if now < st.nextTickAt
    return
  st.nextTickAt = now + WTO_INTERCEPT_TICK_SEC
  if !st.readyLogged
    st.readyLogged = true
    print("WTO_AI|INTERCEPT_READY|t={now}|enabled={WTO_INTERCEPT_ENABLED ? 1 : 0}|tree={WTO_INTERCEPT_BEHTREE}|seadTree={WTO_SEAD_BEHTREE}|rtbTree={WTO_INTERCEPT_BEHTREE_RTB}|open={WTO_INTERCEPT_OPEN_SEC}|seadOpen={WTO_SEAD_OPEN_SEC}|maxActive={WTO_INTERCEPT_MAX_ACTIVE}|seadEnabled={WTO_SEAD_ENABLED ? 1 : 0}|seadMaxActive={WTO_SEAD_MAX_ACTIVE}|reinforce={WTO_INTERCEPT_REINFORCE_SEC}|unlimited=1\n")
    get_respawn_points() <| $(active, resptype, team, p)
      if active
        print("WTO_AI|INTERCEPT_RP|t={now}|team={team}|type={resptype}|x={p.x}|y={p.y}|z={p.z}\n")

  if !st.scheduleInit
    st.scheduleInit = true
    for army in range(1, 3)
      for slot in range(WTO_INTERCEPT_MAX_ACTIVE)
        let idx = (army - 1) * WTO_INTERCEPT_MAX_ACTIVE + slot
        st.nextSpawnAt[idx] = now + WTO_INTERCEPT_OPEN_SEC + (army == 2 ? WTO_INTERCEPT_TEAM2_STAGGER_SEC : 0.0) + float(slot) * WTO_INTERCEPT_SLOT_STAGGER_SEC
    st.seadNextSpawnAt[0] = now + WTO_SEAD_OPEN_SEC
    st.seadNextSpawnAt[1] = now + WTO_SEAD_OPEN_SEC + WTO_SEAD_SLOT_STAGGER_SEC
    st.seadNextSpawnAt[2] = now + WTO_SEAD_OPEN_SEC + WTO_SEAD_TEAM2_STAGGER_SEC
    st.seadNextSpawnAt[3] = now + WTO_SEAD_OPEN_SEC + WTO_SEAD_TEAM2_STAGGER_SEC + WTO_SEAD_SLOT_STAGGER_SEC

  // --- Fighters (unlimited total, 10 concurrent/team, 40 s reinforce) ---
  for army in range(1, 3)
    for slot in range(WTO_INTERCEPT_MAX_ACTIVE)
      let idx = (army - 1) * WTO_INTERCEPT_MAX_ACTIVE + slot
      if idx < 0 || idx >= WTO_INTERCEPT_TOTAL_SLOTS
        continue

      if st.activeEid[idx] != INVALID_ENTITY_ID
        var alive = false
        var ePos = float3(0.0, 0.0, 0.0)
        var eVel = float3(0.0, 0.0, 0.0)
        for i in range(world.unitCount)
          assume u = world.units[i]
          if u.eid == st.activeEid[idx] && u.isAlive && u.isAir && u.army == army
            alive = true
            ePos = u.pos
            eVel = u.vel
            break
        if alive
          var tu = get_unit_by_eid(st.activeEid[idx])
          if !st.activeSeen[idx]
            if tu != null
              set_unit_attack_type(tu, "fire_at_will")
            let boostDir = st.spawnFwd[idx]
            query(st.activeEid[idx]) <| $ [es] (var plane_net_phys : PlaneActor)
              plane_net_phys.phys |> flight_model_setVelocityRough(boostDir * WTO_INTERCEPT_BOOST_SPEED)
          st.activeAlive[idx] = true
          st.activeSeen[idx] = true

          let aam = wto_intercept_trigger_ammo(tu, WTO_TRIG_AAM)
          let spd = sqrt(length_sq(eVel))
          let name = "wto_air_{army}_{slot}_{st.slotSeq[idx]}"
          if st.rtbPhase[idx] == WTO_INTERCEPT_PHASE_COMBAT
            if aam > 0
              st.hadAam[idx] = true
            elif st.hadAam[idx] && (now - st.spawnAt[idx]) >= WTO_INTERCEPT_RTB_MIN_AGE_SEC
              st.rtbPhase[idx] = WTO_INTERCEPT_PHASE_RTB
              wto_intercept_set_tree(name, WTO_INTERCEPT_BEHTREE_RTB)
              let gun = wto_intercept_gun_ammo(tu)
              let cm = wto_intercept_trigger_ammo(tu, WTO_TRIG_COUNTERMEASURES)
              print("WTO_AI|INTERCEPT_RTB|t={now}|army={army}|slot={slot}|eid={uint(st.activeEid[idx])}|name={name}|gun={gun}|cm={cm}\n")
          elif st.rtbPhase[idx] == WTO_INTERCEPT_PHASE_RTB
            if aam > 0
              st.rtbPhase[idx] = WTO_INTERCEPT_PHASE_REARMED
              let gun = wto_intercept_gun_ammo(tu)
              let cm = wto_intercept_trigger_ammo(tu, WTO_TRIG_COUNTERMEASURES)
              print("WTO_AI|INTERCEPT_REARMED|t={now}|army={army}|slot={slot}|eid={uint(st.activeEid[idx])}|name={name}|aam={aam}|gun={gun}|cm={cm}\n")
          elif st.rtbPhase[idx] == WTO_INTERCEPT_PHASE_REARMED
            let agl = wto_intercept_agl(ePos)
            if agl >= WTO_INTERCEPT_RELAUNCH_AGL_M && spd >= WTO_INTERCEPT_RELAUNCH_SPD_MPS
              st.rtbPhase[idx] = WTO_INTERCEPT_PHASE_COMBAT
              wto_intercept_set_tree(name, WTO_INTERCEPT_BEHTREE)
              if tu != null
                set_unit_attack_type(tu, "fire_at_will")
              print("WTO_AI|INTERCEPT_RELAUNCH|t={now}|army={army}|slot={slot}|eid={uint(st.activeEid[idx])}|name={name}|aam={aam}|agl={agl}|spd={spd}\n")

          if now >= st.nextStateAt[idx]
            st.nextStateAt[idx] = now + WTO_INTERCEPT_STATE_LOG_SEC
            let gun = wto_intercept_gun_ammo(tu)
            let cm = wto_intercept_trigger_ammo(tu, WTO_TRIG_COUNTERMEASURES)
            var rpDist = -1.0
            if st.rtbPhase[idx] != WTO_INTERCEPT_PHASE_COMBAT
              rpDist = wto_intercept_nearest_rp_dist(army, ePos.x, ePos.z)
            print("WTO_AI|INTERCEPT_STATE|t={now}|army={army}|slot={slot}|eid={uint(st.activeEid[idx])}|x={ePos.x}|y={ePos.y}|z={ePos.z}|vx={eVel.x}|vy={eVel.y}|vz={eVel.z}|spd={spd}|aam={aam}|gun={gun}|cm={cm}|rtb={st.rtbPhase[idx]}|rpDist={rpDist}\n")
        elif st.activeSeen[idx]
          if st.activeAlive[idx]
            st.activeAlive[idx] = false
            print("WTO_AI|INTERCEPT_DOWN|t={now}|army={army}|slot={slot}|eid={uint(st.activeEid[idx])}|after={now - st.spawnAt[idx]}\n")
          st.activeEid[idx] = INVALID_ENTITY_ID
          st.activeSeen[idx] = false
          st.presentLogged[idx] = false
          st.hadAam[idx] = false
          st.rtbPhase[idx] = WTO_INTERCEPT_PHASE_COMBAT
          st.nextSpawnAt[idx] = now + WTO_INTERCEPT_REINFORCE_SEC
        elif !st.presentLogged[idx]
          let probe = get_unit_by_eid(st.activeEid[idx])
          if probe != null
            st.presentLogged[idx] = true
            print("WTO_AI|INTERCEPT_PRESENT|t={now}|army={army}|slot={slot}|eid={uint(st.activeEid[idx])}|isAir={probe.isFlightModelWrap ? 1 : 0}|isAlive={probe.isAlive ? 1 : 0}|isDelayed={probe.isDelayed ? 1 : 0}|x={probe.pos.x}|y={probe.pos.y}|z={probe.pos.z}\n")
        if !st.activeSeen[idx] && st.activeEid[idx] != INVALID_ENTITY_ID && (now - st.spawnAt[idx]) >= WTO_INTERCEPT_VERIFY_TIMEOUT_SEC
          print("WTO_AI|INTERCEPT_MISSING|t={now}|army={army}|slot={slot}|eid={uint(st.activeEid[idx])}|timeout={WTO_INTERCEPT_VERIFY_TIMEOUT_SEC}\n")
          st.activeEid[idx] = INVALID_ENTITY_ID
          st.presentLogged[idx] = false
          st.hadAam[idx] = false
          st.rtbPhase[idx] = WTO_INTERCEPT_PHASE_COMBAT
          st.nextSpawnAt[idx] = now + WTO_INTERCEPT_REINFORCE_SEC

      if st.activeEid[idx] == INVALID_ENTITY_ID && now >= st.nextSpawnAt[idx]
        st.spawnSeq++
        var spawnFwd = army == 1 ? float3(1.0, 0.0, 0.0) : float3(-1.0, 0.0, 0.0)
        let eid = wto_intercept_create(world, now, army, slot, st.spawnSeq, st.totalSpawned[army], st.emptyWarned[army], spawnFwd)
        if eid != INVALID_ENTITY_ID
          st.totalSpawned[army]++
          st.activeEid[idx] = eid
          st.activeAlive[idx] = false
          st.activeSeen[idx] = false
          st.presentLogged[idx] = false
          st.slotSeq[idx] = st.spawnSeq
          st.hadAam[idx] = false
          st.rtbPhase[idx] = WTO_INTERCEPT_PHASE_COMBAT
          st.spawnFwd[idx] = spawnFwd
          st.spawnAt[idx] = now
          st.nextStateAt[idx] = now
          print("WTO_AI|INTERCEPT_PLAN|t={now}|army={army}|slot={slot}|seq={st.spawnSeq}|teamSpawned={st.totalSpawned[army]}|eid={uint(eid)}\n")
        else
          st.nextSpawnAt[idx] = now + WTO_INTERCEPT_REINFORCE_SEC

  // Attack aircraft (SEAD) are temporarily hidden until unit AI integration is resolved.
  if !WTO_SEAD_ENABLED
    return

  // --- SEAD / ground-attack waves (unlimited total, 2 concurrent/team, 40 s reinforce) ---
  for army in range(1, 3)
    for slot in range(WTO_SEAD_MAX_ACTIVE)
      let idx = (army - 1) * WTO_SEAD_MAX_ACTIVE + slot
      if idx < 0 || idx >= WTO_INTERCEPT_TOTAL_SLOTS
        continue

      if st.seadActiveEid[idx] != INVALID_ENTITY_ID
        var alive = false
        var ePos = float3(0.0, 0.0, 0.0)
        var eVel = float3(0.0, 0.0, 0.0)
        for i in range(world.unitCount)
          assume u = world.units[i]
          if u.eid == st.seadActiveEid[idx] && u.isAlive && u.isAir && u.army == army
            alive = true
            ePos = u.pos
            eVel = u.vel
            break
        if alive
          var tu = get_unit_by_eid(st.seadActiveEid[idx])
          if !st.seadActiveSeen[idx]
            if tu != null
              set_unit_attack_type(tu, "fire_at_will")
            let boostDir = st.seadSpawnFwd[idx]
            query(st.seadActiveEid[idx]) <| $ [es] (var plane_net_phys : PlaneActor)
              plane_net_phys.phys |> flight_model_setVelocityRough(boostDir * WTO_SEAD_BOOST_SPEED)
            st.seadNextTargetAt[idx] = now
          st.seadActiveAlive[idx] = true
          st.seadActiveSeen[idx] = true

          let atgm = wto_intercept_trigger_ammo(tu, WTO_TRIG_ATGM)
          let gbu = wto_intercept_trigger_ammo(tu, WTO_TRIG_GBU)
          let rk = wto_intercept_trigger_ammo(tu, WTO_TRIG_ROCKETS)
          let bmb = wto_intercept_trigger_ammo(tu, WTO_TRIG_BOMBS)
          let strikeTotal = atgm + gbu + rk + bmb
          let spd = sqrt(length_sq(eVel))
          let seadName = "wto_sead_{army}_{slot}_{st.seadSlotSeq[idx]}"

          if st.seadRtbPhase[idx] == WTO_INTERCEPT_PHASE_COMBAT
            if strikeTotal > 0
              st.seadHadStrike[idx] = true
            elif st.seadHadStrike[idx] && (now - st.seadSpawnAt[idx]) >= WTO_SEAD_RTB_MIN_AGE_SEC
              st.seadRtbPhase[idx] = WTO_INTERCEPT_PHASE_RTB
              wto_intercept_set_tree(seadName, WTO_INTERCEPT_BEHTREE_RTB)
              let gun = wto_intercept_gun_ammo(tu)
              let cm = wto_intercept_trigger_ammo(tu, WTO_TRIG_COUNTERMEASURES)
              print("WTO_AI|SEAD_RTB|t={now}|army={army}|slot={slot}|eid={uint(st.seadActiveEid[idx])}|name={seadName}|gun={gun}|cm={cm}\n")
            if st.seadRtbPhase[idx] == WTO_INTERCEPT_PHASE_COMBAT && now >= st.seadNextTargetAt[idx]
              st.seadNextTargetAt[idx] = now + WTO_SEAD_TARGET_REFRESH_SEC
              wto_sead_assign_targets(now, army, slot, st.seadSlotSeq[idx], st.seadActiveEid[idx], tu, airdef, sam)
          elif st.seadRtbPhase[idx] == WTO_INTERCEPT_PHASE_RTB
            if strikeTotal > 0
              st.seadRtbPhase[idx] = WTO_INTERCEPT_PHASE_REARMED
              let gun = wto_intercept_gun_ammo(tu)
              let cm = wto_intercept_trigger_ammo(tu, WTO_TRIG_COUNTERMEASURES)
              print("WTO_AI|SEAD_REARMED|t={now}|army={army}|slot={slot}|eid={uint(st.seadActiveEid[idx])}|name={seadName}|atgm={atgm}|gbu={gbu}|rk={rk}|bmb={bmb}|gun={gun}|cm={cm}\n")
          elif st.seadRtbPhase[idx] == WTO_INTERCEPT_PHASE_REARMED
            let agl = wto_intercept_agl(ePos)
            if agl >= WTO_INTERCEPT_RELAUNCH_AGL_M && spd >= WTO_INTERCEPT_RELAUNCH_SPD_MPS
              st.seadRtbPhase[idx] = WTO_INTERCEPT_PHASE_COMBAT
              wto_intercept_set_tree(seadName, WTO_SEAD_BEHTREE)
              if tu != null
                set_unit_attack_type(tu, "fire_at_will")
              st.seadNextTargetAt[idx] = now
              print("WTO_AI|SEAD_RELAUNCH|t={now}|army={army}|slot={slot}|eid={uint(st.seadActiveEid[idx])}|name={seadName}|atgm={atgm}|gbu={gbu}|rk={rk}|bmb={bmb}|agl={agl}|spd={spd}\n")

          if now >= st.seadNextStateAt[idx]
            st.seadNextStateAt[idx] = now + WTO_INTERCEPT_STATE_LOG_SEC
            let gun = wto_intercept_gun_ammo(tu)
            let cm = wto_intercept_trigger_ammo(tu, WTO_TRIG_COUNTERMEASURES)
            var rpDist = -1.0
            if st.seadRtbPhase[idx] != WTO_INTERCEPT_PHASE_COMBAT
              rpDist = wto_intercept_nearest_rp_dist(army, ePos.x, ePos.z)
            print("WTO_AI|SEAD_STATE|t={now}|army={army}|slot={slot}|eid={uint(st.seadActiveEid[idx])}|x={ePos.x}|y={ePos.y}|z={ePos.z}|vx={eVel.x}|vy={eVel.y}|vz={eVel.z}|spd={spd}|atgm={atgm}|gbu={gbu}|rk={rk}|bmb={bmb}|gun={gun}|cm={cm}|rtb={st.seadRtbPhase[idx]}|rpDist={rpDist}\n")
        elif st.seadActiveSeen[idx]
          if st.seadActiveAlive[idx]
            st.seadActiveAlive[idx] = false
            print("WTO_AI|SEAD_DOWN|t={now}|army={army}|slot={slot}|eid={uint(st.seadActiveEid[idx])}|after={now - st.seadSpawnAt[idx]}\n")
          st.seadActiveEid[idx] = INVALID_ENTITY_ID
          st.seadActiveSeen[idx] = false
          st.seadPresentLogged[idx] = false
          st.seadHadStrike[idx] = false
          st.seadRtbPhase[idx] = WTO_INTERCEPT_PHASE_COMBAT
          st.seadNextSpawnAt[idx] = now + WTO_SEAD_REINFORCE_SEC
        elif !st.seadPresentLogged[idx]
          let probe = get_unit_by_eid(st.seadActiveEid[idx])
          if probe != null
            st.seadPresentLogged[idx] = true
            print("WTO_AI|SEAD_PRESENT|t={now}|army={army}|slot={slot}|eid={uint(st.seadActiveEid[idx])}|isAir={probe.isFlightModelWrap ? 1 : 0}|isAlive={probe.isAlive ? 1 : 0}|isDelayed={probe.isDelayed ? 1 : 0}|x={probe.pos.x}|y={probe.pos.y}|z={probe.pos.z}\n")
        if !st.seadActiveSeen[idx] && st.seadActiveEid[idx] != INVALID_ENTITY_ID && (now - st.seadSpawnAt[idx]) >= WTO_INTERCEPT_VERIFY_TIMEOUT_SEC
          print("WTO_AI|SEAD_MISSING|t={now}|army={army}|slot={slot}|eid={uint(st.seadActiveEid[idx])}|timeout={WTO_INTERCEPT_VERIFY_TIMEOUT_SEC}\n")
          st.seadActiveEid[idx] = INVALID_ENTITY_ID
          st.seadPresentLogged[idx] = false
          st.seadHadStrike[idx] = false
          st.seadRtbPhase[idx] = WTO_INTERCEPT_PHASE_COMBAT
          st.seadNextSpawnAt[idx] = now + WTO_SEAD_REINFORCE_SEC

      if st.seadActiveEid[idx] == INVALID_ENTITY_ID && now >= st.seadNextSpawnAt[idx]
        st.seadSpawnSeq++
        var spawnFwd = army == 1 ? float3(1.0, 0.0, 0.0) : float3(-1.0, 0.0, 0.0)
        let eid = wto_sead_create(world, now, army, slot, st.seadSpawnSeq, st.seadTotalSpawned[army], st.seadEmptyWarned[army], spawnFwd)
        if eid != INVALID_ENTITY_ID
          st.seadTotalSpawned[army]++
          st.seadActiveEid[idx] = eid
          st.seadActiveAlive[idx] = false
          st.seadActiveSeen[idx] = false
          st.seadPresentLogged[idx] = false
          st.seadSlotSeq[idx] = st.seadSpawnSeq
          st.seadHadStrike[idx] = false
          st.seadRtbPhase[idx] = WTO_INTERCEPT_PHASE_COMBAT
          st.seadSpawnFwd[idx] = spawnFwd
          st.seadSpawnAt[idx] = now
          st.seadNextStateAt[idx] = now
          st.seadNextTargetAt[idx] = now
          print("WTO_AI|SEAD_PLAN|t={now}|army={army}|slot={slot}|seq={st.seadSpawnSeq}|teamSpawned={st.seadTotalSpawned[army]}|eid={uint(eid)}\n")
        else
          st.seadNextSpawnAt[idx] = now + WTO_SEAD_REINFORCE_SEC
