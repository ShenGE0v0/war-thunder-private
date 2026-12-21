// Simulator stand-in for the game's %appGame.wt_events module: the WT unit damage event the AI
// runtime's handler reads. The compile-check stubs never raise it.
options indenting = 2
module wt_events shared public

require ecs
require math

[safe_when_uninitialized]
struct EventDamageSource
  eid : EntityId = INVALID_ENTITY_ID

[safe_when_uninitialized]
struct EventUnitDamage
  offender : EventDamageSource
  hpFixed : int = 0
  prevHpFixed : int = 0
  pos : float3 = float3(0.0, 0.0, 0.0)
  damage : float = 0.0
  damageTypeId : int = 0