// Simulator stand-in for the engine's SmokeOccluder module: the simulator has no smoke yet. The
// parameters only keep the engine's signature.
options indenting = 2
module SmokeOccluder shared public

def rayhit_smoke_occluders(p0, p1 : float3) : bool
  return false
