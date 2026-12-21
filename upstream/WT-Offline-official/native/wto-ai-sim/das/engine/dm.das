// Simulator stand-in for the engine's dm (damage model) module: the part list the live weak-point
// scanner iterates. The compile-check stubs carry no parts; the real game owns the data.
options indenting = 2
module dm shared public

require strings

[safe_when_uninitialized]
struct DmData
  partCount : int = 0

[safe_when_uninitialized]
struct DamagePartProps
  enabled : bool = false
  relHpFixed : uint16 = 0

def get_damage_part_props_count(dmData : DmData?) : int
  return 0

def get_damage_part_props(dmData : DmData?; partId : int) : DamagePartProps?
  return null

def get_part_name(dmData : DmData?; partId : int) : string
  return ""

def get_collision_node_id(dmData : DmData?; partId : int) : int
  return -1