// Simulator stand-in for the engine's DagorMath module: the box type the rendinst queries return.
options indenting = 2
module DagorMath shared public

struct BBox3
  boxMin : float3
  boxMax : float3
