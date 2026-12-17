// Missile guidance and independent seeker/launch tracking for a trigger group.
options indenting = 2
options no_global_heap = true
module wto_ai_missile_types_common shared

require ecs

let public WTO_GUIDANCE_NONE = 0
let public WTO_GUIDANCE_SACLOS = 1
let public WTO_GUIDANCE_LOCK = 2

[safe_when_uninitialized]
struct public WtoMissileState
  previousCount : int = -1
  lastLaunchAt : float = -100.0
  lockActive : bool = false
  lockCheckAt : float = -100.0
  lockState : int = -1
  lockTarget : EntityId = INVALID_ENTITY_ID
  awaitingRound : bool = false
  lastLaunchWasLock : bool = false
