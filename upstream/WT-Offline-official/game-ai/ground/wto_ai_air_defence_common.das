// Air defence fielded by the ground AI itself (Ground Realistic Battles).
//
// Bots are human vehicles without a human: the engine never runs a player slot's sensors or AI
// fire control, so a SPAA bot can neither radiate nor launch. The server therefore hands its
// air-defence candidates to the game (customBots wtoAirDef*, through the native wtoAirDefPlan
// mission action) and bots get no SPAA; this module fields them as mission AI instead, the way
// stock sam_sites.das fields its own tracker radars and launchers.
//
//   opening  -> each team deploys its planned units on a dispersed line behind its own side:
//               split batteries (radar vehicle, launchers flanking it) in the rear and the
//               middle, single SPAA further forward, every post clear of the other posts, of the
//               capture zones and of both spawn points;
//   holding  -> nothing moves. Posts are probed against the real map geometry and a vehicle is
//               set back on its post if the engine put it down somewhere else;
//   losses   -> a destroyed unit is replaced once, at a fresh post, after a delay, up to
//               WTO_AIRDEF_REINFORCE_MAX times per team. A team never fields more units than it
//               opened with, so the late battle keeps the opening density instead of piling up.
//
// Telemetry: WTO_AI|AIRDEF_OPEN, AIRDEF_PLAN, AIRDEF_DEPLOY per unit, AIRDEF per team.
options indenting = 2
options no_global_heap = true
module wto_ai_air_defence_common shared

require ecs
require app
require math
require strings
require DagorMath
require DagorDataBlock
require Mission
require Unit
require IGroundModel
require Weapon
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_specs_common
require %appGame.wtoai.wto_ai_spawn_common
require %appGame.wtoai.wto_ai_split_sam_common

let public WTO_AIRDEF_ENABLED : bool = true
let public WTO_AIRDEF_SINGLE = 0
let public WTO_AIRDEF_BATTERY = 1
let private WTO_AIRDEF_MAX_UNITS = 16
// Batteries take at most half of a team's units and never more than two: 3 units -> 1 battery
// + 2 singles, 4 units -> 2 batteries + 2 singles (or 1 battery + 3 singles when only one
// battery candidate exists). A shortage of one kind is made up with the other.
let private WTO_AIRDEF_MAX_BATTERIES = 2
let private WTO_AIRDEF_MAX_CANDIDATES = 24
let private WTO_AIRDEF_REINFORCE_MAX = 2
let private WTO_AIRDEF_REINFORCE_DELAY_SEC = 45.0
let private WTO_AIRDEF_OPEN_AT_SEC = 6.0
let private WTO_AIRDEF_OPEN_TIMEOUT_SEC = 60.0
let private WTO_AIRDEF_TICK_SEC = 1.0
let private WTO_AIRDEF_VERIFY_TIMEOUT_SEC = 12.0
let private WTO_AIRDEF_DIAG_SEC = 5.0
let private WTO_AIRDEF_BATTERY_GAP_M = 250.0
let private WTO_AIRDEF_BATTERY_SINGLE_GAP_M = 120.0
let private WTO_AIRDEF_SINGLE_GAP_M = 150.0
// Single SPAA is fielded on the rear perimeter around its own spawn instead of a forward-depth
// fraction: on a small map the old 400 m minimum put it well in front of the spawn before a
// ground push, where it was overrun without ever firing. Batteries keep their own rear line.
let private WTO_AIRDEF_SINGLE_REAR_RINGS = 4
let private WTO_AIRDEF_SINGLE_REAR_ANGLES = 24
// Last-resort ring search around the battery's own spawn when the normal forward post has no
// legal candidate. Six rings with 24 angles give the fallback enough room to clear buildings,
// terrain and the other posts while still keeping 160 m to the own spawn.
let private WTO_AIRDEF_FALLBACK_RINGS = 6
let private WTO_AIRDEF_FALLBACK_ANGLES = 24
let private WTO_AIRDEF_SPAWN_CLEAR_M = 160.0
let private WTO_AIRDEF_BATTERY_CAP_CLEAR_M = 200.0
let private WTO_AIRDEF_SINGLE_CAP_CLEAR_M = 80.0
let private WTO_AIRDEF_BATTERY_ENEMY_CLEAR_M = 1200.0
let private WTO_AIRDEF_SINGLE_ENEMY_CLEAR_M = 700.0

// One deployed unit. A battery's vehicles are the split module's (index `battery`); a single is
// the one vehicle `eid`. `ord` is which candidate of its kind the unit fields, so a replacement
// is the same vehicle class again.
[safe_when_uninitialized]
struct public WtoAirDefUnit
  used : bool = false
  army : int = 0
  kind : int = WTO_AIRDEF_SINGLE
  ord : int = 0
  battery : int = -1
  eid : EntityId = INVALID_ENTITY_ID
  tagSeq : int = 0
  pos : float3 = float3(0.0, 0.0, 0.0)
  alive : bool = false
  verified : bool = false
  replaced : bool = false
  spawnAt : float = -100.0
  deadAt : float = -100.0

[safe_when_uninitialized]
struct public WtoAirDefTeam
  planned : int = 0
  batteries : int = 0
  reinforceLeft : int = 0
  reinforcements : int = 0
  reinforceAt : float = -100.0
  diagNextAt : float = -100.0

[safe_when_uninitialized]
struct public WtoAirDefState
  ready : bool = false
  ticketCost : int = 0
  count : int = 0
  nextTagSeq : int = 0
  nextTickAt : float = -100.0
  teams : WtoAirDefTeam[3]
  units : WtoAirDefUnit[16]

// True for a single SPAA this module spawned: mission AI that never enters the bot pipeline.
// The vehicles of a battery are covered by wto_split_sam_is_managed_launcher.
def public wto_airdef_is_managed(st : WtoAirDefState const&; eid : EntityId) : bool
  if !eid
    return false
  for i in range(st.count)
    assume u = st.units[i]
    if u.used && u.kind == WTO_AIRDEF_SINGLE && u.eid == eid
      return true
  return false

// The server's air-defence plan of one team, as the native wtoAirDefPlan action hands it over:
// candidate vehicle names (';'-separated, pool order), how many units open the battle, and the
// team tickets a lost vehicle costs. Names are only passed on, never stored: strings do not keep
// in this module's state, so every user asks for the plan again.
def private wto_airdef_with_plan(army : int; cb : block<(names : string; count, ticketCost : int) : void>)
  using() <| $(var blk : DataBlock)
    call_mission_action("wtoAirDefPlan", blk)
    invoke(cb, datablock_getStr(blk, army == 1 ? "namesA" : "namesB", ""),
      datablock_getInt(blk, army == 1 ? "countA" : "countB", 0), datablock_getInt(blk, "ticketCost", 0))

// Invokes cb with candidate `index` of the ';'-separated list, if there is one.
def private wto_airdef_name_at(names : string; index : int; cb : block<(name : string) : void>)
  var from = 0
  var cur = 0
  while cur <= index
    let sep = find(names, ";", from)
    let piece = sep < 0 ? slice(names, from) : slice(names, from, sep)
    if !empty(piece)
      if cur == index
        invoke(cb, piece)
        return
      cur++
    if sep < 0
      return
    from = sep + 1

// Slave launchers a split master fields (its unit blk's supportPlanes with isSlave) and its
// radar deploy time. False for a single-vehicle SPAA, which declares no slaves.
def private wto_airdef_battery_info(className : string; var launchers : int&; var deploySec : float&) : bool
  var count = 0
  datablock_load_cached("gameData/units/tankModels/{wto_spawn_bare_class(className)}.blk", DataBlockReadFlag.ROBUST) <| $(mBlk)
    deploySec = mBlk |> datablock_getReal("radarDeployTime", 3.0)
    let supportBlk = mBlk |> datablock_get_block_by_name("supportPlanes")
    if supportBlk != null
      datablock_for_each_block(*supportBlk, "plane") <| $(planeBlk)
        if !datablock_getBool(planeBlk, "isSlave", false)
          return
        let slave = datablock_getStr(planeBlk, "class", "")
        if starts_with(slave, "tankModels/")
          count += max(1, datablock_getInt(planeBlk, "count", 1))
  if count <= 0
    return false
  launchers = count
  return true

// Invokes cb with candidate `ord` of one kind (battery or single) in the list, if there is one.
def private wto_airdef_class_of_kind(names : string; kind, ord : int; cb : block<(cls : string) : void>)
  var seen = 0
  var launchers = 0
  var deploySec = 3.0
  for k in range(WTO_AIRDEF_MAX_CANDIDATES)
    var found = false
    var done = false
    wto_airdef_name_at(names, k) <| $(name)
      found = true
      if wto_airdef_battery_info(name, launchers, deploySec) == (kind == WTO_AIRDEF_BATTERY)
        if seen == ord
          invoke(cb, name)
          done = true
        seen++
    if !found || done
      return

// How the planned units split between batteries and single SPAA: split batteries first, as
// many as half the team count and WTO_AIRDEF_MAX_BATTERIES allow, then the remaining slots as
// singles; a shortage of one kind is made up with the other (never more than two batteries).
// The candidate names arrive in a per-battle, per-country shuffled order from the server, so
// the k-th battery/single drawn is a random candidate of that kind (several split systems of
// one country appear in random order).
def private wto_airdef_composition(names : string; count : int; var batteries, singles : int&)
  var haveB = 0
  var haveS = 0
  var launchers = 0
  var deploySec = 3.0
  for k in range(WTO_AIRDEF_MAX_CANDIDATES)
    var found = false
    wto_airdef_name_at(names, k) <| $(name)
      found = true
      if wto_airdef_battery_info(name, launchers, deploySec)
        haveB++
      else
        haveS++
    if !found
      break
  batteries = min(min(count / 2, WTO_AIRDEF_MAX_BATTERIES), haveB)
  singles = min(count - batteries, haveS)
  if batteries + singles < count
    batteries = min(batteries + (count - batteries - singles), min(haveB, WTO_AIRDEF_MAX_BATTERIES))
    singles = min(singles + (count - batteries - singles), haveS)

// Nominal post on the team's defence line: a depth along its axis from its own spawn toward the
// enemy, and a lateral offset to one side. Both scale with the distance between the spawns
// (clamped), so the line fits small and large maps alike. `place` shifts a replacement off
// the post that was lost.
def private wto_airdef_nominal(world : WtoWorldSnap const&; army, kind, ord, place : int;
                               var outPos, outFace : float3&) : bool
  if army < 1 || army > 2 || !world.teamSpawnValid[army]
    return false
  let own = world.teamSpawnCenter[army]
  let enemy = army == 1 ? 2 : 1
  var ref = world.battleCenter
  if world.teamSpawnValid[enemy]
    ref = world.teamSpawnCenter[enemy]
  var toEnemy = float3(ref.x - own.x, 0.0, ref.z - own.z)
  if length_sq(toEnemy) < 250.0 * 250.0
    return false
  let dist = sqrt(length_sq(toEnemy))
  let fwd = toEnemy / dist
  let lat = float3(-fwd.z, 0.0, fwd.x)
  var depthFrac = 0.10
  var latFrac = 0.10
  var side = -1.0
  let battery = kind == WTO_AIRDEF_BATTERY
  if battery
    if ord >= 1
      depthFrac = 0.22
      latFrac = 0.14
      side = 1.0
  else
    depthFrac = ord == 0 ? 0.34 : (ord == 1 ? 0.26 : 0.40)
    latFrac = ord == 1 ? 0.20 : 0.16
    side = ord == 1 ? -1.0 : 1.0
  let shift = float(place) * 0.06
  depthFrac += (place & 1) == 0 ? shift : 0.0 - shift
  side = (place & 1) == 0 ? side : 0.0 - side
  let depth = clamp(dist * depthFrac, battery ? 150.0 : 400.0, battery ? 900.0 : 1600.0)
  let offset = clamp(dist * latFrac, 100.0, 600.0)
  outPos = own + fwd * depth + lat * (side * offset)
  outFace = fwd
  return true

// Rings of the single-SPAA rear perimeter (metres from the own spawn centre).
def private wto_airdef_rear_radius(ri : int) : float
  return ri == 0 ? 180.0 : (ri == 1 ? 260.0 : (ri == 2 ? 360.0 : 500.0))

// A candidate post has to be on ground a hull rests on, clear of the capture zones, of both
// spawn points and of every live post, and not too close to the enemy. `cand` gets its ground
// height here.
def private wto_airdef_post_allowed(world : WtoWorldSnap const&; army, kind : int;
                                    var cand : float3&; st : WtoAirDefState const&) : bool
  if !wto_spawn_ground_ok(army, cand, 3.4, 2.0)
    return false
  let battery = kind == WTO_AIRDEF_BATTERY
  for c in range(world.capCount)
    if wto_xz_dist_sq(cand, world.caps[c].center) < wto_sq(battery ? WTO_AIRDEF_BATTERY_CAP_CLEAR_M : WTO_AIRDEF_SINGLE_CAP_CLEAR_M)
      return false
  if wto_xz_dist_sq(cand, world.teamSpawnCenter[army]) < wto_sq(WTO_AIRDEF_SPAWN_CLEAR_M)
    return false
  let enemy = army == 1 ? 2 : 1
  if world.teamSpawnValid[enemy]
    if wto_xz_dist_sq(cand, world.teamSpawnCenter[enemy]) < wto_sq(battery ? WTO_AIRDEF_BATTERY_ENEMY_CLEAR_M : WTO_AIRDEF_SINGLE_ENEMY_CLEAR_M)
      return false
  for i in range(st.count)
    assume u = st.units[i]
    if !u.used || !u.alive
      continue
    var gap = WTO_AIRDEF_SINGLE_GAP_M
    if battery && u.kind == WTO_AIRDEF_BATTERY
      gap = WTO_AIRDEF_BATTERY_GAP_M
    elif battery || u.kind == WTO_AIRDEF_BATTERY
      gap = WTO_AIRDEF_BATTERY_SINGLE_GAP_M
    if wto_xz_dist_sq(cand, u.pos) < wto_sq(gap)
      return false
  for ui in range(world.unitCount)
    assume wu = world.units[ui]
    if wu.isAlive && !wu.isAir && wto_xz_dist_sq(cand, wu.pos) < 12.0 * 12.0
      return false
  return true

// The most rearward legal post for a single SPAA around its own spawn. The search starts with
// the direction pointing directly away from the enemy and covers every ring angle, so terrain,
// the boundary or an existing post only move it to the next most rearward feasible spot.
// Replacements rotate the start yaw and avoid the lost post so they do not return to an overrun
// spot. Open sky only breaks equal-depth ties; depth itself dominates the score.
[never_inline]
def private wto_airdef_find_rear_post(world : WtoWorldSnap const&; army, place : int;
                                      st : WtoAirDefState const&; avoidPos : float3; avoidM : float;
                                      var outPos : float3&) : bool
  if army < 1 || army > 2 || !world.teamSpawnValid[army]
    return false
  let own = world.teamSpawnCenter[army]
  let enemy = army == 1 ? 2 : 1
  var ref = world.battleCenter
  if world.teamSpawnValid[enemy]
    ref = world.teamSpawnCenter[enemy]
  var toEnemy = float3(ref.x - own.x, 0.0, ref.z - own.z)
  if length_sq(toEnemy) < 250.0 * 250.0
    return false
  let dist = sqrt(length_sq(toEnemy))
  let fwd = toEnemy / dist
  let baseYaw = atan2(-fwd.z, -fwd.x) + float(place & 3) * (WTO_PI / 12.0)
  var bestScore = -1.0e9
  var found = false
  for ri in range(WTO_AIRDEF_SINGLE_REAR_RINGS)
    let rad = wto_airdef_rear_radius(ri)
    for ai in range(WTO_AIRDEF_SINGLE_REAR_ANGLES)
      let ang = baseYaw + (float(ai) / float(WTO_AIRDEF_SINGLE_REAR_ANGLES)) * (2.0 * WTO_PI)
      var cand = float3(own.x + cos(ang) * rad, own.y, own.z + sin(ang) * rad)
      if avoidM > 0.0 && wto_xz_dist_sq(cand, avoidPos) < wto_sq(avoidM)
        continue
      if !wto_airdef_post_allowed(world, army, WTO_AIRDEF_SINGLE, cand, st)
        continue
      let skyScore = wto_spawn_sky_score(cand, 8.0, 24.0)
      if skyScore < 0.0
        continue
      let depth = (cand.x - own.x) * fwd.x + (cand.z - own.z) * fwd.z
      // Depth dominates; for equal depth prefer the nearer ring, then open sky.
      let score = -depth * 100.0 - rad * 0.1 + skyScore
      if score > bestScore
        bestScore = score
        outPos = cand
        found = true
  return found

def private wto_airdef_fallback_radius(ri : int) : float
  if ri <= 0
    return 180.0
  if ri == 1
    return 260.0
  if ri == 2
    return 360.0
  if ri == 3
    return 500.0
  if ri == 4
    return 680.0
  return 880.0

// Last-resort post for a split battery: normal candidate selection can reject every point on a
// compact map (the 1200 m enemy-spawn clearance dominates), so field the battery around its own
// spawn instead. The enemy-spawn rule is intentionally omitted here. Pass 0 keeps capture
// clearance, post/live-unit spacing and the open-sky check; pass 1 keeps only dry level ground
// and own-spawn clearance so the planned battery is still created when terrain refuses pass 0.
[never_inline]
def private wto_airdef_find_spawn_post(world : WtoWorldSnap const&; army, kind : int;
                                       st : WtoAirDefState const&; faceDir : float3; place : int;
                                       avoidPos : float3; avoidM : float;
                                       var outPos : float3&) : bool
  if army < 1 || army > 2 || !world.teamSpawnValid[army]
    return false
  let own = world.teamSpawnCenter[army]
  let baseYaw = atan2(-faceDir.z, -faceDir.x) + float(place & 3) * (WTO_PI / 12.0)
  for relax in range(2)
    for ri in range(WTO_AIRDEF_FALLBACK_RINGS)
      let rad = wto_airdef_fallback_radius(ri)
      for ai in range(WTO_AIRDEF_FALLBACK_ANGLES)
        let ang = baseYaw + (float(ai) / float(WTO_AIRDEF_FALLBACK_ANGLES)) * (2.0 * WTO_PI)
        var cand = float3(own.x + cos(ang) * rad, own.y, own.z + sin(ang) * rad)
        if avoidM > 0.0 && wto_xz_dist_sq(cand, avoidPos) < wto_sq(avoidM)
          continue
        if !wto_spawn_ground_ok(army, cand, 3.4, 2.0)
          continue
        if wto_xz_dist_sq(cand, own) < wto_sq(WTO_AIRDEF_SPAWN_CLEAR_M)
          continue
        if relax == 0
          var blocked = false
          for c in range(world.capCount)
            if wto_xz_dist_sq(cand, world.caps[c].center) < wto_sq(kind == WTO_AIRDEF_BATTERY ? WTO_AIRDEF_BATTERY_CAP_CLEAR_M : WTO_AIRDEF_SINGLE_CAP_CLEAR_M)
              blocked = true
          for i in range(st.count)
            assume u = st.units[i]
            if !u.used || !u.alive
              continue
            var gap = WTO_AIRDEF_SINGLE_GAP_M
            if kind == WTO_AIRDEF_BATTERY && u.kind == WTO_AIRDEF_BATTERY
              gap = WTO_AIRDEF_BATTERY_GAP_M
            elif kind == WTO_AIRDEF_BATTERY || u.kind == WTO_AIRDEF_BATTERY
              gap = WTO_AIRDEF_BATTERY_SINGLE_GAP_M
            if wto_xz_dist_sq(cand, u.pos) < wto_sq(gap)
              blocked = true
          for ui in range(world.unitCount)
            assume wu = world.units[ui]
            if wu.isAlive && !wu.isAir && wto_xz_dist_sq(cand, wu.pos) < 12.0 * 12.0
              blocked = true
          if blocked
            continue
          let skyScore = kind == WTO_AIRDEF_BATTERY ? wto_spawn_sky_score(cand, 12.0, 45.0) : wto_spawn_sky_score(cand, 8.0, 24.0)
          if skyScore < 0.0
            continue
        outPos = cand
        return true
  return false

// Free post around the nominal one (the point itself, then two rings), best open sky first.
[never_inline]
def private wto_airdef_find_post(world : WtoWorldSnap const&; army, kind : int; nominal : float3;
                                 st : WtoAirDefState const&; place : int; avoidPos : float3; avoidM : float;
                                 var outPos : float3&) : bool
  if kind == WTO_AIRDEF_SINGLE
    if wto_airdef_find_rear_post(world, army, place, st, avoidPos, avoidM, outPos)
      return true
  var bestScore = -1.0e9
  var found = false
  for ri in range(3)
    let rad = ri == 0 ? 0.0 : (ri == 1 ? 40.0 : 90.0)
    let steps = ri == 0 ? 1 : 12
    for ai in range(steps)
      let ang = (float(ai) / float(steps)) * (2.0 * WTO_PI)
      var cand = float3(nominal.x + cos(ang) * rad, nominal.y, nominal.z + sin(ang) * rad)
      if avoidM > 0.0 && wto_xz_dist_sq(cand, avoidPos) < wto_sq(avoidM)
        continue
      if !wto_airdef_post_allowed(world, army, kind, cand, st)
        continue
      let skyScore = kind == WTO_AIRDEF_BATTERY ? wto_spawn_sky_score(cand, 12.0, 45.0) : wto_spawn_sky_score(cand, 8.0, 24.0)
      if skyScore < 0.0
        continue
      let score = skyScore - float(ri) * 1.5
      if score > bestScore
        bestScore = score
        outPos = cand
        found = true
  return found

def private wto_airdef_free_slot(st : WtoAirDefState const&) : int
  for i in range(WTO_AIRDEF_MAX_UNITS)
    if !st.units[i].used
      return i
  // Full: a lost unit that was already replaced is no longer needed.
  for i in range(WTO_AIRDEF_MAX_UNITS)
    assume u = st.units[i]
    if !u.alive && u.replaced
      return i
  return -1

def private wto_airdef_record(var st : WtoAirDefState&; slot, army, kind, ord, battery : int;
                              eid : EntityId; pos : float3; now : float)
  assume u = st.units[slot]
  u.used = true
  u.army = army
  u.kind = kind
  u.ord = ord
  u.battery = battery
  u.eid = eid
  u.tagSeq = 0
  u.pos = pos
  u.alive = true
  u.verified = false
  u.replaced = false
  u.spawnAt = now
  u.deadAt = -100.0
  if slot >= st.count
    st.count = slot + 1

// Deploys one unit of a team, candidate `ord` of its kind, on a fresh post of the defence line.
// True once its vehicles were created; they are configured and checked on the following ticks.
[never_inline]
def private wto_airdef_deploy(world : WtoWorldSnap const&; now : float; army, kind, ord, place : int;
                              avoidPos : float3; avoidM : float;
                              var st : WtoAirDefState&; var sam : WtoSplitSamState&) : bool
  let slot = wto_airdef_free_slot(st)
  if slot < 0
    return false
  var deployed = false
  wto_airdef_with_plan(army) <| $(names, count, ticketCost)
    wto_airdef_class_of_kind(names, kind, ord) <| $(cls)
      var nominal = float3(0.0, 0.0, 0.0)
      var faceDir = float3(1.0, 0.0, 0.0)
      if !wto_airdef_nominal(world, army, kind, ord, place, nominal, faceDir)
        return
      var pos = nominal
      if !wto_airdef_find_post(world, army, kind, nominal, st, place, avoidPos, avoidM, pos)
        var fallbackPlaced = false
        if kind == WTO_AIRDEF_BATTERY
          fallbackPlaced = wto_airdef_find_spawn_post(world, army, kind, st, faceDir, place, avoidPos, avoidM, pos)
          if fallbackPlaced && WTO_AI_DIAG_TELEMETRY
            print("WTO_AI|AIRDEF_FALLBACK|t={now}|army={army}|cls={cls}|ord={ord}|x={pos.x}|y={pos.y}|z={pos.z}\n")
        if !fallbackPlaced
          if WTO_AI_DIAG_TELEMETRY
            print("WTO_AI|AIRDEF_NO_POST|t={now}|army={army}|kind={kind}|cls={cls}|ord={ord}\n")
          return
      if kind == WTO_AIRDEF_BATTERY
        var launchers = 2
        var deploySec = 3.0
        if !wto_airdef_battery_info(cls, launchers, deploySec)
          return
        let bIdx = wto_split_sam_deploy_site(world, now, army, cls, pos, faceDir, launchers, deploySec, ticketCost, sam)
        if bIdx < 0
          if WTO_AI_DIAG_TELEMETRY
            print("WTO_AI|AIRDEF_DEPLOY_FAIL|t={now}|army={army}|kind={kind}|cls={cls}|reason=create_failed\n")
          return
        wto_airdef_record(st, slot, army, kind, ord, bIdx, sam.batteries[bIdx].fcsEid, pos, now)
      else
        st.nextTagSeq++
        let seq = st.nextTagSeq
        let eid = wto_spawn_unit(cls, army, pos, faceDir, ticketCost, "wto_aa_{army}_{seq}")
        if !eid
          if WTO_AI_DIAG_TELEMETRY
            print("WTO_AI|AIRDEF_DEPLOY_FAIL|t={now}|army={army}|kind={kind}|cls={cls}|reason=create_failed\n")
          return
        wto_airdef_record(st, slot, army, kind, ord, -1, eid, pos, now)
        st.units[slot].tagSeq = seq
      deployed = true
      if WTO_AI_DIAG_TELEMETRY
        print("WTO_AI|AIRDEF_DEPLOY|t={now}|army={army}|kind={kind}|cls={cls}|ord={ord}|eid={uint(st.units[slot].eid)}|x={pos.x}|y={pos.y}|z={pos.z}\n")
  return deployed

// The fire-control preparation a SPAA bot gets from wto_fire_prepare_spaa, and fire_at_will:
// search radar on, no radar-visibility gate on the target, missile ranges lowered to a usable
// minimum. Stock AI does the tracking and the launching.
[never_inline]
def private wto_airdef_apply_single(var unit : Unit?; spec : WtoVehicleSpec const&)
  if unit == null
    return
  var gm = as_gm(unit)
  if gm == null
    return
  *gm |> set_search_radar_enabled(true)
  *gm |> set_check_visibility_target(false)
  *gm |> set_ignore_stop_for_fire(true)
  if length_sq(unit.vel) <= 2.25
    *unit |> changeSensorPowerModeByCond(false)
  if spec.hasAtgm || spec.isPureLauncher
    let maxR = max(spec.maxWeaponRangeM, WTO_AI_SPLIT_SAM_MAX_RANGE_M)
    *gm |> set_gun_properties_from_mission(int(WeaponTriggerGroups.TRIGGER_GROUP_SPECIAL_GUN), false, maxR, 400.0, maxR, -1.0, -1.0)
    if spec.isPureLauncher || !spec.isAutocannon
      *gm |> set_gun_properties_from_mission(int(WeaponTriggerGroups.TRIGGER_GROUP_PRIMARY), false, maxR, 400.0, maxR, -1.0, -1.0)
  if gm.moveSys != null
    gm.moveSys.inactive = true
  set_unit_attack_type(unit, "fire_at_will")

// Once the vehicle is there: its spec from the unit blk, then the preparation above.
[never_inline]
def private wto_airdef_configure_single(var u : WtoAirDefUnit&; var tu : Unit?)
  wto_airdef_with_plan(u.army) <| $(names, count, ticketCost)
    wto_airdef_class_of_kind(names, u.kind, u.ord) <| $(cls)
      var spec = WtoVehicleSpec()
      wto_specs_load(u.eid, "tankModels/{wto_spawn_bare_class(cls)}", tu, as_gm(tu), spec)
      wto_airdef_apply_single(tu, spec)

// Per tick of a single SPAA: search radar stays powered and it keeps firing at will. The radar
// is never powered down (see wto_split_sam_common on the parking trap of AI radar BLKs).
[never_inline]
def private wto_airdef_keep_active(var unit : Unit?)
  if unit == null
    return
  var gm = as_gm(unit)
  if gm != null
    *gm |> set_search_radar_enabled(true)
  if length_sq(unit.vel) <= 2.25
    *unit |> changeSensorPowerModeByCond(false)
  set_unit_attack_type(unit, "fire_at_will")

def private wto_airdef_lost(now : float; var u : WtoAirDefUnit&; var team : WtoAirDefTeam&; why : string)
  u.alive = false
  u.deadAt = now
  if team.reinforceLeft > 0
    team.reinforceAt = now + WTO_AIRDEF_REINFORCE_DELAY_SEC
  if WTO_AI_DIAG_TELEMETRY
    print("WTO_AI|AIRDEF_LOST|t={now}|army={u.army}|kind={u.kind}|eid={uint(u.eid)}|why={why}\n")

// Opens the battle for both teams: the plan decides how many units of each kind, and they are
// put on their posts at once.
[never_inline]
def private wto_airdef_open(world : WtoWorldSnap const&; now : float; var st : WtoAirDefState&; var sam : WtoSplitSamState&)
  if WTO_AI_DIAG_TELEMETRY
    print("WTO_AI|AIRDEF_OPEN|t={now}\n")
  for army in range(1, 3)
    wto_airdef_with_plan(army) <| $(names, count, ticketCost)
      assume team = st.teams[army]
      team.planned = 0
      team.batteries = 0
      team.reinforceLeft = 0
      st.ticketCost = ticketCost
      if !empty(names) && count > 0
        var batteries = 0
        var singles = 0
        wto_airdef_composition(names, count, batteries, singles)
        team.batteries = batteries
        team.reinforceLeft = WTO_AIRDEF_REINFORCE_MAX
        for k in range(batteries)
          if wto_airdef_deploy(world, now, army, WTO_AIRDEF_BATTERY, k, 0, float3(0.0, 0.0, 0.0), 0.0, st, sam)
            team.planned++
        for k in range(singles)
          if wto_airdef_deploy(world, now, army, WTO_AIRDEF_SINGLE, k, 0, float3(0.0, 0.0, 0.0), 0.0, st, sam)
            team.planned++
        if WTO_AI_DIAG_TELEMETRY
          print("WTO_AI|AIRDEF_PLAN|t={now}|army={army}|count={count}|batteries={batteries}|singles={singles}|deployed={team.planned}|names={names}\n")

// Watches every deployed unit: a new single is configured and set back on its post if the engine
// put it down elsewhere, and a lost unit schedules its replacement.
[never_inline]
def private wto_airdef_update_units(world : WtoWorldSnap const&; now : float; var st : WtoAirDefState&; var sam : WtoSplitSamState&)
  for i in range(st.count)
    assume u = st.units[i]
    if !u.used || !u.alive
      continue
    assume team = st.teams[u.army]
    if u.kind == WTO_AIRDEF_BATTERY
      if wto_split_sam_site_dead(sam, u.battery)
        wto_airdef_lost(now, u, team, "battery")
      continue
    var tu = get_unit_by_eid(u.eid)
    if u.verified
      if tu == null || !tu.isAlive
        wto_airdef_lost(now, u, team, "destroyed")
        continue
      wto_airdef_keep_active(tu)
      continue
    if tu != null && as_gm(tu) != null
      wto_airdef_configure_single(u, tu)
      u.verified = true
      if length_sq(tu.pos - u.pos) > 8.0 * 8.0
        if WTO_AI_DIAG_TELEMETRY
          print("WTO_AI|AIRDEF_FIX|t={now}|army={u.army}|eid={uint(u.eid)}|fromX={tu.pos.x}|fromY={tu.pos.y}|fromZ={tu.pos.z}|toX={u.pos.x}|toY={u.pos.y}|toZ={u.pos.z}\n")
        *tu |> teleportToPos(false, u.pos)
    elif (now - u.spawnAt) >= WTO_AIRDEF_VERIFY_TIMEOUT_SEC
      wto_airdef_lost(now, u, team, "never_appeared")

// Replaces the first lost unit of a team once its delay is over, up to the team's limit.
[never_inline]
def private wto_airdef_team_tick(world : WtoWorldSnap const&; now : float; army : int;
                                 var st : WtoAirDefState&; var sam : WtoSplitSamState&)
  assume team = st.teams[army]
  var alive = 0
  var firstLost = -1
  for i in range(st.count)
    assume u = st.units[i]
    if !u.used || u.army != army
      continue
    if u.alive
      alive++
    elif firstLost < 0 && !u.replaced
      firstLost = i
  if team.reinforceLeft > 0 && firstLost >= 0 && alive < team.planned && now >= team.reinforceAt
    assume lost = st.units[firstLost]
    let avoidM = lost.kind == WTO_AIRDEF_BATTERY ? WTO_AIRDEF_BATTERY_GAP_M : WTO_AIRDEF_SINGLE_GAP_M
    if wto_airdef_deploy(world, now, army, lost.kind, lost.ord, team.reinforcements + 1, lost.pos, avoidM, st, sam)
      team.reinforceLeft--
      team.reinforcements++
      lost.replaced = true
    else
      team.reinforceAt = now + 10.0
  if WTO_AI_DIAG_TELEMETRY && now >= team.diagNextAt
    team.diagNextAt = now + WTO_AIRDEF_DIAG_SEC
    print("WTO_AI|AIRDEF|t={now}|army={army}|planned={team.planned}|alive={alive}|batteries={team.batteries}|reinforceLeft={team.reinforceLeft}|reinforceIn={team.reinforceLeft > 0 && firstLost >= 0 ? max(0.0, team.reinforceAt - now) : -1.0}\n")
    for i in range(st.count)
      assume u = st.units[i]
      if !u.used || u.army != army || !u.alive || u.kind != WTO_AIRDEF_SINGLE
        continue
      var su = get_unit_by_eid(u.eid)
      if su == null
        continue
      var gm = as_gm(su)
      var bestAirSq = 1.0e12
      for ui in range(world.unitCount)
        assume wu = world.units[ui]
        if wu.isAlive && wu.isAir && wu.army != army
          let dSq = length_sq(wu.pos - su.pos)
          if dSq < bestAirSq
            bestAirSq = dSq
      print("WTO_AI|AIRDEF_UNIT|t={now}|army={army}|eid={uint(u.eid)}|alive={su.isAlive ? 1 : 0}|search={gm != null && gm.useSearchRadar ? 1 : 0}|missiles={gm != null && gm.hasMissilesInFlight ? 1 : 0}|ammo={wto_spawn_ammo(su)}|airDist={bestAirSq < 1.0e11 ? sqrt(bestAirSq) : -1.0}\n")

// Once a second from the world tick: opens the air defence when the battle has begun, then
// watches the units and replaces losses.
[never_inline]
def public wto_airdef_tick(world : WtoWorldSnap const&; now : float; var st : WtoAirDefState&; var sam : WtoSplitSamState&)
  if !WTO_AIRDEF_ENABLED || now < st.nextTickAt
    return
  st.nextTickAt = now + WTO_AIRDEF_TICK_SEC
  if !st.ready
    if world.matchStartAt < 0.0
      return
    let waited = now - world.matchStartAt
    if (waited < WTO_AIRDEF_OPEN_AT_SEC || !world.teamSpawnValid[1] || !world.teamSpawnValid[2]) && waited < WTO_AIRDEF_OPEN_TIMEOUT_SEC
      return
    st.ready = true
    wto_airdef_open(world, now, st, sam)
    return
  wto_airdef_update_units(world, now, st, sam)
  for army in range(1, 3)
    wto_airdef_team_tick(world, now, army, st, sam)
