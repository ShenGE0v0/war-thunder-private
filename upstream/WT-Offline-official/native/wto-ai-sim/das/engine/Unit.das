// Simulator stand-in for the engine's Unit module: what the live runtime compiler check reads of
// a unit. The simulator's own battle uses its own vehicle model instead (sim/sim_vehicle.das).
options indenting = 2
module Unit shared public

require ecs
require math
require strings
require DagorMath
require Weapon
require CollRes
require dm

// Stowage lists the runtime's ammo-sample handler declares (AmmoStowage addresses them).
typedef UInt32List = array<uint>
typedef IPoint2List = array<int2>
typedef IPoint4List = array<int4>

[safe_when_uninitialized]
struct UnitVisual
  collisionResource : CollisionResource?
  collNodeTree : CollNodeTree?

[safe_when_uninitialized]
struct Unit
  weap : WeaponSystem?
  pos : float3 = float3(0.0, 0.0, 0.0)
  vel : float3 = float3(0.0, 0.0, 0.0)
  unitTm : float3x4
  army : int = 0
  isAlive : bool = false
  isDelayed : bool = false
  isHumanPlayer : bool = false
  isBurn : bool = false
  isFlightModelWrap : bool = false
  boundingBox : BBox3
  visual : UnitVisual?
  dmData : DmData?

[safe_when_uninitialized]
struct UnitRef
  unit : Unit?

// Entity queries of the live ECS glue. The compile-check stubs have no entities to visit.
def query(eid : EntityId; blk)
  pass

def query(blk)
  pass

def has(eid : EntityId; tag : string) : bool
  return false

def get_unit_by_eid(eid : EntityId) : Unit?
  return null

def set_unit_attack_type(unit : Unit?; attackType : string)
  pass

def changeSensorPowerModeByCond(var unit : Unit&; powerOff : bool)
  pass

// Stock unit_spawn_and_route.das puts a freshly created unit on its spawn point with it.
def teleportToPos(var unit : Unit&; snap : bool; pos : float3)
  pass

def unit_single_shot(unit : Unit?; group : int)
  pass
