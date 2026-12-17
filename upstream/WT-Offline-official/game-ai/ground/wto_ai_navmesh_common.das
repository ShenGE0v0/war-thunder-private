// Baked navigation pack of the battle (native/wto-nav through the "wtoNav" mission action).
// The pack is read in the background while the battle loads (prefetch) and taken at the first
// world tick (load_map); whether the battle uses it, falls back to stock road paths or refuses to
// drive is decided by that load and never changes mid-battle. Queued path searches advance once
// per world tick within the per-frame budget (pump).
options indenting = 2
options no_global_heap = true
module wto_ai_navmesh_common shared

require ecs
require math
require DagorDataBlock
require DagorSystem
require Mission
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_navquery_common

let public WTO_NAVMESH_UNDECIDED = 0
let public WTO_NAVMESH_LOADED = 1
let public WTO_NAVMESH_FALLBACK = 2
let public WTO_NAVMESH_FAILED = 3
let public WTO_NAVMESH_OFF = 4

let public WTO_NAVMESH_TIER_STANDARD = 1
let public WTO_NAVMESH_FILTER_TRACKED = 0

[safe_when_uninitialized]
struct public WtoNavmeshBattle
  state : int = 0
  selfTestPhase : int = 0
  selfTestTicket : int[3]
  lastQueries : int = -1
  lastMeshQueries : int = -1

[never_inline]
def private wto_navmesh_add_costs(var blk : DataBlock&)
  add(blk, "t_road", "{WTO_AI_NAVMESH_T_ROAD}")
  add(blk, "t_bridge", "{WTO_AI_NAVMESH_T_BRIDGE}")
  add(blk, "t_ground", "{WTO_AI_NAVMESH_T_GROUND}")
  add(blk, "t_rough", "{WTO_AI_NAVMESH_T_ROUGH}")
  add(blk, "t_forest", "{WTO_AI_NAVMESH_T_FOREST}")
  add(blk, "t_crushable", "{WTO_AI_NAVMESH_T_CRUSHABLE}")
  add(blk, "t_shallowWater", "{WTO_AI_NAVMESH_T_SHALLOW_WATER}")
  add(blk, "t_chokepoint", "{WTO_AI_NAVMESH_T_CHOKEPOINT}")
  add(blk, "w_road", "{WTO_AI_NAVMESH_W_ROAD}")
  add(blk, "w_bridge", "{WTO_AI_NAVMESH_W_BRIDGE}")
  add(blk, "w_ground", "{WTO_AI_NAVMESH_W_GROUND}")
  add(blk, "w_rough", "{WTO_AI_NAVMESH_W_ROUGH}")
  add(blk, "w_forest", "{WTO_AI_NAVMESH_W_FOREST}")
  add(blk, "w_crushable", "{WTO_AI_NAVMESH_W_CRUSHABLE}")
  add(blk, "w_shallowWater", "{WTO_AI_NAVMESH_W_SHALLOW_WATER}")
  add(blk, "w_chokepoint", "{WTO_AI_NAVMESH_W_CHOKEPOINT}")

// Team traffic and corner offset of the battle's searches.
[never_inline]
def private wto_navmesh_add_tuning(var blk : DataBlock&)
  add(blk, "trafficPerPath", "{WTO_AI_NAVMESH_TRAFFIC_PER_PATH}")
  add(blk, "trafficMaxMul", "{WTO_AI_NAVMESH_TRAFFIC_MAX_MUL}")
  add(blk, "trafficHoldSec", "{WTO_AI_NAVMESH_TRAFFIC_HOLD_SEC}")
  add(blk, "cornerOffset", "{WTO_AI_NAVMESH_CORNER_OFFSET_M}")
  add(blk, "boundaryStep", "{WTO_AI_NAV_BOUNDARY_STEP_M}")

// Battle loading: start reading this battle's pack on a background thread.
[never_inline]
def public wto_navmesh_prefetch()
  if !WTO_AI_NAVMESH_ENABLED
    return
  using() <| $(var blk : DataBlock)
    add(blk, "op", "prefetch")
    call_mission_action("wtoNav", blk)
    let answer = datablock_getStr(blk, "state", "")
    let level = datablock_getStr(blk, "level", "")
    let reason = datablock_getStr(blk, "reason", "")
    print("WTO_AI|NAVMESH_PREFETCH|state={answer}|level={level}|reason={reason}\n")

// Asks the native engine for this battle's pack once; returns a WTO_NAVMESH_* state.
[never_inline]
def public wto_navmesh_load() : int
  if !WTO_AI_NAVMESH_ENABLED
    print("WTO_AI|NAVMESH|state=off\n")
    return WTO_NAVMESH_OFF
  var state = WTO_AI_NAVMESH_ALLOW_FALLBACK ? WTO_NAVMESH_FALLBACK : WTO_NAVMESH_FAILED
  using() <| $(var blk : DataBlock)
    add(blk, "op", "load_map")
    add(blk, "allowFallback", WTO_AI_NAVMESH_ALLOW_FALLBACK ? "1" : "0")
    wto_navmesh_add_costs(blk)
    wto_navmesh_add_tuning(blk)
    call_mission_action("wtoNav", blk)
    let answer = datablock_getStr(blk, "state", "")
    if answer == "loaded"
      state = WTO_NAVMESH_LOADED
    elif answer == "fallback"
      state = WTO_NAVMESH_FALLBACK
    elif answer == "failed"
      state = WTO_NAVMESH_FAILED
    let reason = answer == "" ? "native navigation unavailable" : datablock_getStr(blk, "reason", "")
    let level = datablock_getStr(blk, "level", "")
    let fp = datablock_getStr(blk, "fingerprint", "")
    let tiers = datablock_getInt(blk, "tiers", 0)
    let covers = datablock_getInt(blk, "covers", 0)
    print("WTO_AI|NAVMESH|state={state}|answer={answer}|level={level}|fp={fp}|tiers={tiers}|covers={covers}|reason={reason}\n")
  return state

[never_inline]
def private wto_navmesh_unload()
  using() <| $(var blk : DataBlock)
    add(blk, "op", "unload_map")
    call_mission_action("wtoNav", blk)

// Advances queued path searches within the per-frame budget and expires dynamic costs.
[never_inline]
def private wto_navmesh_pump(now : float)
  using() <| $(var blk : DataBlock)
    add(blk, "op", "pump")
    add(blk, "now", "{now}")
    add(blk, "budgetUs", "{WTO_AI_NAVMESH_PATH_BUDGET_US}")
    call_mission_action("wtoNav", blk)

// One path per team from its spawn to the first capture zone through the queued search.
[never_inline]
def private wto_navmesh_self_test(world : WtoWorldSnap const&; var nm : WtoNavmeshBattle&)
  if nm.selfTestPhase == 0
    if world.capCount <= 0 || !world.teamSpawnValid[1] || !world.teamSpawnValid[2]
      return
    for army in range(1, 3)
      nm.selfTestTicket[army] = wto_navq_path_request(WTO_NAVQ_SELFTEST_SLOT0 + army - 1, WTO_NAVMESH_TIER_STANDARD,
                                                      WTO_NAVMESH_FILTER_TRACKED, army, world.teamSpawnCenter[army], world.caps[0].center)
    nm.selfTestPhase = 1
    return
  if nm.selfTestPhase != 1
    return
  var pts : float3[96]
  var finished = 0
  for army in range(1, 3)
    var count = 0
    var lenM = 0.0
    var truncated = false
    let status = wto_navq_path_result(WTO_NAVQ_SELFTEST_SLOT0 + army - 1, nm.selfTestTicket[army], pts, count, lenM, truncated)
    if status == WTO_PATH_PENDING
      continue
    finished++
    if nm.selfTestTicket[army] == 0
      continue
    let last = count > 0 ? pts[count - 1] : float3(0.0, 0.0, 0.0)
    print("WTO_AI|NAVMESH_SELFTEST|army={army}|status={status}|corners={count}|lenM={lenM}|from={world.teamSpawnCenter[army]}|to={world.caps[0].center}|end={last}\n")
    nm.selfTestTicket[army] = 0
  if finished == 2
    nm.selfTestPhase = 2

// Per world tick: decide the battle's navigation once, then pump searches and run the self test.
[never_inline]
def public wto_navmesh_battle_tick(world : WtoWorldSnap const&; now : float; var nm : WtoNavmeshBattle&)
  if nm.state == WTO_NAVMESH_UNDECIDED
    nm.state = wto_navmesh_load()
  if nm.state != WTO_NAVMESH_LOADED
    return
  wto_navmesh_pump(now)
  wto_navmesh_self_test(world, nm)

// Battle end: release the pack and forget the decision.
[never_inline]
def public wto_navmesh_battle_reset(var nm : WtoNavmeshBattle&)
  if nm.state != WTO_NAVMESH_UNDECIDED && nm.state != WTO_NAVMESH_OFF
    wto_navmesh_unload()
  nm = WtoNavmeshBattle()

// Engine statistics, printed only when they changed since the last print.
[never_inline]
def public wto_navmesh_log_stats(var nm : WtoNavmeshBattle&)
  if nm.state != WTO_NAVMESH_LOADED
    return
  using() <| $(var blk : DataBlock)
    add(blk, "op", "get_stats")
    call_mission_action("wtoNav", blk)
    let queries = datablock_getInt(blk, "queries", 0)
    let meshQueries = datablock_getInt(blk, "meshQueries", 0)
    if queries == nm.lastQueries && meshQueries == nm.lastMeshQueries
      return
    nm.lastQueries = queries
    nm.lastMeshQueries = meshQueries
    let failures = datablock_getInt(blk, "failures", 0)
    let avgUs = datablock_getInt(blk, "avgUs", 0)
    let maxUs = datablock_getInt(blk, "maxUs", 0)
    let maxFrames = datablock_getInt(blk, "maxFrames", 0)
    let pumpMaxUs = datablock_getInt(blk, "pumpMaxUs", 0)
    let pending = datablock_getInt(blk, "pending", 0)
    let dynCount = datablock_getInt(blk, "dynamic", 0)
    let traffic = datablock_getInt(blk, "traffic", 0)
    let moved = datablock_getInt(blk, "cornersMoved", 0)
    print("WTO_AI|NAVMESH_STATS|paths={queries}|failures={failures}|avgUs={avgUs}|maxUs={maxUs}|maxFrames={maxFrames}|pumpMaxUs={pumpMaxUs}|pending={pending}|dynamic={dynCount}|meshQueries={meshQueries}|traffic={traffic}|cornersMoved={moved}\n")
