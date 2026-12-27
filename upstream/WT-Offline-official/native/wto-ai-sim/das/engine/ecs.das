// Simulator stand-in for the engine's ecs module: only what the ground AI scripts the simulator
// loads use. EntityId is an alias of uint, so uint(eid), == and != work as in the game; !eid needs
// the operator below. Events go to the simulator's world, which reads them with sim_take_events.
options indenting = 2
module ecs shared public

typedef EntityId = uint
typedef EidList = array<EntityId>
typedef IntList = array<int>
typedef StringList = array<string>

let INVALID_ENTITY_ID : EntityId = 0u

struct ComponentsInitializer
  _unused : int = 0

def set(var init : ComponentsInitializer; name : string; val)
  pass

def createEntity(tmpl : string; blk : block<(var init : ComponentsInitializer) : void>) : EntityId
  var init = ComponentsInitializer()
  invoke(blk, init)
  return INVALID_ENTITY_ID

def destroyEntity(eid : EntityId)
  pass

def using(blk : block<(var list : EidList) : void>)
  var list : EidList
  invoke(blk, list)
  delete list

def using(blk : block<(var list : StringList) : void>)
  var list : StringList
  invoke(blk, list)
  delete list

def using(blk : block<(var list : IntList) : void>)
  var list : IntList
  invoke(blk, list)
  delete list

def operator !(eid : EntityId) : bool
  return eid == 0u

def ecs_hash(s : string) : uint
  return uint(hash(s))

var private g_event_eids : array<uint>
var private g_event_names : array<string>

// Records the event's receiver and type name; the world acts on the ones it models.
def sendEvent(eid : EntityId; evt)
  g_event_eids |> push(uint(eid))
  g_event_names |> push(typeinfo typename(evt))

// Hands the events sent since the last call to `blk` and forgets them.
def sim_take_events(blk : block<(eid : uint; name : string) : void>)
  for i in range(length(g_event_eids))
    invoke(blk, g_event_eids[i], g_event_names[i])
  g_event_eids |> clear()
  g_event_names |> clear()
