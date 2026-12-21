// Simulator stand-in for the engine's Mission module: mission actions (only "wtoNav", answered by
// the simulator's navigation engine) and the battle area, a rectangle the simulated mission sets.
options indenting = 2
module Mission shared public

require math
require strings
require ecs
require DagorDataBlock
require wto_sim

var private g_area_min = float2(-1.0e6)
var private g_area_max = float2(1.0e6)

def sim_mission_set_battle_area(areaMin, areaMax : float2)
  g_area_min = areaMin
  g_area_max = areaMax

// Simulated ground battles use a rectangle for both teams and have no separate kill or detection areas.
def das_is_in_battle_area(pt : float3; ground : bool; army : int; margin : float; killArea, detectionArea : bool) : bool
  if !ground || army < 0 || killArea || detectionArea
    return false
  return pt.x >= g_area_min.x - margin && pt.x <= g_area_max.x + margin && pt.z >= g_area_min.y - margin && pt.z <= g_area_max.y + margin

// Path searches advance within a time budget per frame in the game. The simulator lifts the budget
// so every queued search finishes in the frame it is pumped: a run then does not depend on how
// fast the machine is, and the same scenario and seed give the same battle.
let private SIM_NAV_PUMP_BUDGET_US = "100000000"

def call_mission_action(name : string; var blk : DataBlock)
  if name == "wtoNav"
    let op = datablock_getStr(blk, "op", "")
    if op == "pump"
      sim_datablock_set(blk, "budgetUs", SIM_NAV_PUMP_BUDGET_US)
    elif op == "load_map"
      add(blk, "simBoundaryMinX", "{g_area_min.x}")
      add(blk, "simBoundaryMinZ", "{g_area_min.y}")
      add(blk, "simBoundaryMaxX", "{g_area_max.x}")
      add(blk, "simBoundaryMaxZ", "{g_area_max.y}")
    let reply = wto_sim_nav_request(sim_datablock_text(blk))
    sim_datablock_read(blk, reply)
// Live world-zone reads (wto_ai_world_zones_common). The compile-check stubs report no zones,
// areas or spawn points; the types keep the scripts' block signatures.
[safe_when_uninitialized]
struct CaptureZone
  id : int = 0
  isEnabled : bool = false
  captureProgressVal : int = 0

def for_each_capture_zone(blk : block<(zone : CaptureZone) : void>)
  pass

def get_area_id(name : string) : int
  return -1

def get_area_limits_xz(areaId : int) : float4
  return float4(0.0, 0.0, 0.0, 0.0)

def get_mp_team_tickets(team : int) : int
  return 0

def get_respawn_points(blk : block<(active : bool; resptype : string; team : int; pos : float3) : void>)
  pass

def register_attack_counter(groupIdx : int)
  pass

def set_sam_site(launchers, trackers, detectors : EidList; missileChannelsMax, targetChannelsMax : int; shouldClearDetectors : bool)
  pass
