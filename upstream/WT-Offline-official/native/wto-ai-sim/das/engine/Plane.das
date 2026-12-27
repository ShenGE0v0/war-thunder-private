// Simulator stand-in for the engine's Plane module: only the actor the compile check reads.
options indenting = 2
module Plane shared public

require FlightModelWrap

[safe_when_uninitialized]
struct PlaneActor
  phys : FlightModelState = FlightModelState()
