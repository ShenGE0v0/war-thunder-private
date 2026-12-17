// The simulated battle's main loop, in the order and on the clock of the game's runtime
// (game-ai/ground/wto_ai_runtime.das): per frame the world tick (snapshot, navigation pack,
// crowding, commander, trace), then every bot's pipeline (0.1 s perception, threats and hull
// behaviour; fire control every frame; 0.2 s navigation), then the vehicles' drive. The trace goes
// to standard output in the game's format, with a WTO_AI|CLOCK line per frame for the lines that
// carry no time of their own (the game's log has a clock on every line).
options indenting = 2
module sim_runner shared public

require math
require ecs
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_nav_types_common
require %appGame.wtoai.wto_ai_world_common
require %appGame.wtoai.wto_ai_crowd_common
require %appGame.wtoai.wto_ai_lanes_common
require %appGame.wtoai.wto_ai_lanes_build_common
require %appGame.wtoai.wto_ai_commander_common
require %appGame.wtoai.wto_ai_sense_common
require %appGame.wtoai.wto_ai_tactics_common
require %appGame.wtoai.wto_ai_route_common
require %appGame.wtoai.wto_ai_nav_common
require %appGame.wtoai.wto_ai_navmesh_common
require %appGame.wtoai.wto_ai_drive_axes_common
require %appGame.wtoai.wto_ai_diag_common
require %appGame.wtoai.wto_ai_stats_common
require %appGame.wtoai.wto_ai_slots_common
require %appGame.wtoai.wto_ai_threat_common
require %appGame.wtoai.wto_ai_trace_common
require %appGame.wtoai.wto_ai_fire_budget_common
require %wtosim.sim_tuning
require %wtosim.sim_level
require %wtosim.sim_vehicle
require %wtosim.sim_drive
require %wtosim.sim_fire
require %wtosim.sim_combat
require %wtosim.sim_world
require %wtosim.sim_scenario
require %wtosim.sim_script

var private g_world : WtoWorldSnap
var private g_lanes : WtoTeamLanes
var private g_bots : WtoBotSlot[64]
var private g_navmesh : WtoNavmeshBattle
var private g_stats : WtoBattleStats
var private g_next_cmd_at = 0.0
var private g_cmd_dirty = true
var private g_last_zone_ver = -1
var private g_fire_budget : WtoFireBudget
var private g_next_diag_at = 0.0
var private g_next_trace_at = 0.0
var private g_trace_due = false
var private g_vs : array<SimVehicle>
var private g_caps : array<SimCapState>
var private g_names : array<string>
var private g_sizes : array<float2>

// One line per vehicle with its model and hull size, as the game writes when a unit first appears.
def private print_units(now : float)
  for v in g_vs
    let size = g_sizes[v.defIdx]
    wto_trace_unit(now, v.eid, v.army, g_names[v.defIdx], size.x, size.y, false)

def private world_tick(lvl : SimLevel; now : float)
  wto_slots_drop_stale(g_bots, now)
  if WTO_AI_LAYER_FIRE_CONTROL
    wto_fire_budget_begin_frame(g_bots, now, WTO_AI_FC_MAX_CHECKS_PER_TICK, g_fire_budget)
  if !g_world.valid
    print("WTO_AI|RUNTIME_READY\n")
    print_units(now)
  sim_world_refresh(now, wto_trace_is_due(now, g_next_trace_at), lvl, g_vs, g_caps, g_world)
  if WTO_AI_LAYER_NAVIGATION
    wto_navmesh_battle_tick(g_world, now, g_navmesh)
    g_lanes.navState = g_navmesh.state
  let zoneChanged = g_world.zoneVersion != g_last_zone_ver
  if zoneChanged
    g_last_zone_ver = g_world.zoneVersion
    g_cmd_dirty = true
  if WTO_AI_LAYER_MACRO && (now >= g_next_cmd_at || g_cmd_dirty)
    g_next_cmd_at = now + WTO_AI_CMD_REBALANCE_SEC
    g_cmd_dirty = false
    wto_commander_update_all(g_world, now, zoneChanged, g_lanes, g_bots)
  if WTO_AI_DIAG_TELEMETRY && now >= g_next_diag_at
    g_next_diag_at = now + WTO_AI_DIAG_INTERVAL_SEC
    let emptyCrowd = WtoCrowdSummary()
    wto_diag_log_telemetry(g_world, now, g_bots, emptyCrowd)
    wto_navmesh_log_stats(g_navmesh)
  g_trace_due = wto_trace_tick(g_world, now, g_bots, g_next_trace_at)
  wto_stats_tick(now, g_stats)

// A destroyed vehicle, as the game's death event reaches the AI.
def private on_death(vi : int; now : float)
  assume v = g_vs[vi]
  v.alive = false
  v.diedAt = now
  v.speed = 0.0
  wto_world_record_death(g_world, v.eid, v.army, v.pos, now)
  sim_tickets_on_death(g_world, v.army)
  wto_trace_death(now, v.eid, v.army, v.pos)
  wto_route_report_wreck(g_world, g_navmesh.state, now, v.pos, g_bots)
  if wto_slots_forget(g_bots, v.eid)
    g_cmd_dirty = true

// Perception, threats and hull behaviour on the tactics clock, fire control every frame; returns
// whether the gun fired at the bot's target.
def private bot_think(vi, idx : int; now, dt : float) : bool
  assume slot = g_bots[idx]
  let pos = g_vs[vi].pos
  let fwd3 = g_vs[vi].fwd3
  if now >= slot.nextTacticsAt
    slot.nextTacticsAt = now + WTO_AI_TACTICS_TICK_SEC
    if WTO_AI_LAYER_TACTICS || WTO_AI_LAYER_FIRE_CONTROL
      sim_fire_sample_sight(g_vs[vi], slot.fire)
      wto_sense_update(g_world, now, WTO_AI_TACTICS_TICK_SEC, pos, fwd3, slot)
    wto_tactics_update(g_world, now, WTO_AI_TACTICS_TICK_SEC, pos, fwd3, false, -1.0, slot)
  let fired = sim_fire_update(g_world, g_vs, vi, now, dt, idx, slot, g_fire_budget)
  if WTO_AI_LAYER_FIRE_CONTROL
    wto_fire_budget_release_unused(idx, g_fire_budget)
  if now >= slot.nextNavAt && g_navmesh.state != WTO_NAVMESH_FAILED
    slot.nextNavAt = now + WTO_AI_NAV_TICK_SEC
    let velocity = sim_vehicle_vel(g_vs[vi])
    wto_nav_update(g_world, g_navmesh.state, idx, now, pos, fwd3, velocity, slot)
  wto_stats_bot_frame(g_world, now, dt, g_vs[vi].pos, g_vs[vi].fwd3, slot, g_stats)
  if g_trace_due
    wto_trace_bot(now, slot)
  return fired

def private bot_frame(vi : int; now, dt : float)
  if !g_vs[vi].alive || !g_vs[vi].aiFire
    return
  var created = false
  let idx = wto_slots_acquire(g_bots, g_vs[vi].eid, g_vs[vi].army, now, created)
  g_cmd_dirty = g_cmd_dirty || created
  if idx < 0
    return
  if !g_bots[idx].prepared
    g_bots[idx].prepared = true
    g_bots[idx].spec = g_vs[vi].spec
    g_bots[idx].drive.routeBOwned = true
  if !bot_think(vi, idx, now, dt)
    return
  let target = g_bots[idx].perceive.targetEid
  let killed = sim_combat_shot(g_world, g_bots, g_vs, vi, target, g_bots[idx].trigger.hitProb, now)
  if killed >= 0
    on_death(killed, now)

// The AI driver's axes of the game's physics tick; false when the vehicle has no bot.
def private ai_axes(vi : int; now : float; var thr, str, brk, hand : float&) : bool
  let idx = wto_slots_find(g_bots, g_vs[vi].eid)
  if idx < 0
    return false
  assume slot = g_bots[idx]
  let stale = now > slot.nextNavAt + WTO_AI_NAV_TICK_SEC * 2.0
  if slot.driveCmd.valid && (slot.order.valid || WTO_AI_LAYER_TACTICS) && !stale
    slot.tactics.immobilized = false
    let fwd = wto_xz_normalize(g_vs[vi].fwd3, float3(1.0, 0.0, 0.0))
    let vel = sim_vehicle_vel(g_vs[vi])
    wto_drive_track_motion(now, fwd, vel, slot.drive)
    wto_drive_axes(fwd, vel, slot, thr, str, brk, hand)
    str *= WTO_AI_NAV_STEER_SIGN
  else
    slot.drive.prevThr = 0.0
    slot.drive.prevStr = 0.0
  return true

// The drive step: the AI driver's axes, or the scenario's (a held vehicle stands, a route vehicle
// follows its route), move the simulated vehicle.
def private bot_drive(sc : SimScenario; vi : int; now, dt : float)
  if !g_vs[vi].alive || !WTO_AI_LAYER_NAVIGATION || g_navmesh.state == WTO_NAVMESH_FAILED
    return
  var thr = 0.0
  var str = 0.0
  var brk = 1.0
  var hand = 1.0
  if g_vs[vi].control == SIM_CONTROL_ROUTE
    hand = 0.0
    sim_route_axes(g_vs[vi], sc.vehicles[g_vs[vi].defIdx], thr, str, brk)
  elif g_vs[vi].control == SIM_CONTROL_AI && !ai_axes(vi, now, thr, str, brk, hand)
    return
  let hit = sim_drive_step(g_vs, vi, thr, str, brk, hand, dt)
  if hit != -1 && now - g_vs[vi].blockLogAt >= 5.0
    g_vs[vi].blockLogAt = now
    let by = hit == -2 ? "hard" : "{g_vs[hit].eid}{g_vs[hit].alive ? "" : " wreck"}"
    print("WTO_SIM|BLOCK|t={now}|eid={g_vs[vi].eid}|by={by}|thr={thr}|str={str}|pos={g_vs[vi].pos}|yaw={g_vs[vi].yaw}\n")

def private alive_count(army : int) : int
  var n = 0
  for v in g_vs
    if v.alive && v.army == army
      n++
  return n

def private reset_battle()
  wto_world_reset(g_world)
  g_fire_budget = WtoFireBudget()
  sim_tickets_init(g_world)
  wto_lanes_reset(g_lanes)
  wto_slots_reset_all(g_bots)
  wto_navmesh_battle_reset(g_navmesh)
  g_cmd_dirty = true
  g_last_zone_ver = -1

// Runs the scenario's battle on its loaded level until a team is destroyed or the time limit;
// returns the winning army (0 for a draw).
def sim_run_battle(sc : SimScenario; lvl : SimLevel) : int
  reset_battle()
  sim_combat_seed(sc.seed)
  for d in sc.vehicles
    g_names |> push(d.name)
    g_sizes |> push(float2(d.halfLen, d.halfWid))
  sim_world_spawn(sc, lvl, g_vs, g_caps)
  let timeLimit = sc.timeLimit > 0.0 ? sc.timeLimit : SIM_TIME_LIMIT_SEC
  wto_navmesh_prefetch()
  var now = 0.0
  let dt = SIM_DT
  while now < timeLimit
    print("WTO_AI|CLOCK|t={now}\n")
    world_tick(lvl, now)
    for vi in range(length(g_vs))
      bot_frame(vi, now, dt)
    for vi in range(length(g_vs))
      bot_drive(sc, vi, now, dt)
    sim_caps_update(lvl, g_vs, g_caps, dt)
    sim_tickets_bleed(g_caps, g_world, dt)
    sim_take_events() <| $(eid, name)
      pass
    if alive_count(1) == 0 || alive_count(2) == 0
      break
    if g_world.ticketsValid && (g_world.teamTickets[1] <= 0.0 || g_world.teamTickets[2] <= 0.0)
      break
    now += dt
  wto_stats_battle_end(now, g_stats)
  let a1 = alive_count(1)
  let a2 = alive_count(2)
  let t1 = g_world.teamTickets[1]
  let t2 = g_world.teamTickets[2]
  var winner = a1 > 0 && a2 == 0 ? 1 : (a2 > 0 && a1 == 0 ? 2 : 0)
  if winner == 0 && g_world.ticketsValid
    winner = t1 > 0.0 && t2 <= 0.0 ? 1 : (t2 > 0.0 && t1 <= 0.0 ? 2 : 0)
  print("WTO_SIM|END|t={now}|alive1={a1}|alive2={a2}|winner={winner}\n")
  return winner
