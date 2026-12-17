// The simulator's engagement model (plan 3.1): a fired shell hits with the hit probability the
// AI's trigger computed for it, and a hit destroys the target with a chance by the target's class,
// scaled by the loaded shell's penetration (and lower per round for automatic guns). Hits reach the AI as the game's damage event does
// (wto_slots_on_damage) and are written to the trace like the game's.
options indenting = 2
module sim_combat shared public

require math
require daslib/random
require ecs
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_slots_common
require %appGame.wtoai.wto_ai_trace_common
require %wtosim.sim_tuning
require %wtosim.sim_vehicle

var private g_seed : int4

def sim_combat_seed(seed : int)
  g_seed = random_seed(seed)

def sim_random() : float
  return random_float(g_seed)

def sim_find_vehicle(vs : array<SimVehicle>; eid : uint) : int
  for i in range(length(vs))
    if vs[i].eid == eid
      return i
  return -1

// Resolves a shot of vehicle `shooter` at `target`; returns the index of the vehicle it destroyed,
// or -1. A hit is written as WTO_AI|HIT and handed to the victim's bot as damage.
def sim_combat_shot(world : WtoWorldSnap; var bots : WtoBotSlot[64]; vs : array<SimVehicle>; shooter : int;
                    target : EntityId; hitProb, now : float) : int
  let vi = sim_find_vehicle(vs, uint(target))
  if vi < 0 || !vs[vi].alive || sim_random() >= hitProb
    return -1
  assume victim = vs[vi]
  let hitPos = victim.pos + float3(0.0, 1.2, 0.0)
  let offender = vs[shooter].eid
  wto_trace_hit(now, victim.eid, offender, hitPos, 1.0, 0, true)
  wto_slots_on_damage(world, bots, victim.eid, offender, victim.army, victim.pos, victim.fwd3, hitPos, true, now)
  assume gun = vs[shooter]
  let pen = gun.spec.shellCount > 0 ? gun.spec.shells[gun.shellIdx].penMm : SIM_PEN_REF_MM
  var killP = SIM_CLS_KILL_PROB[victim.role] * clamp(pen / SIM_PEN_REF_MM, SIM_PEN_MUL_MIN, SIM_PEN_MUL_MAX)
  if gun.isAutocannon
    killP *= SIM_AUTOCANNON_KILL_MUL
  return sim_random() < killP ? vi : -1
