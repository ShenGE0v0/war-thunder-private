// One perception tick of a bot (every tactics.tickSec, before the hull channel), the same in the
// game and the simulator: exposure of every enemy -> threat table -> focus -> engaged target, or
// on losing it the watch, memory and cues -> belief directions -> observation direction for the
// next tick.
options indenting = 2
options no_global_heap = true
module wto_ai_sense_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_perceive_common
require %appGame.wtoai.wto_ai_threat_common
require %appGame.wtoai.wto_ai_focus_common
require %appGame.wtoai.wto_ai_observe_common
require %appGame.wtoai.wto_ai_aim_pick_common

[never_inline]
def public wto_sense_update(var world : WtoWorldSnap&; now, dt : float; myPos, hullFwd : float3; var slot : WtoBotSlot&)
  wto_perceive_update(world, now, dt, myPos, slot)
  wto_threat_update(world, now, myPos, slot)
  wto_focus_update(now, slot)
  wto_perceive_bind(world, now, myPos, slot)
  wto_aim_pick_update(world, slot)
  wto_belief_update(world, now, myPos, slot)
  wto_observe_update(now, hullFwd, slot)
