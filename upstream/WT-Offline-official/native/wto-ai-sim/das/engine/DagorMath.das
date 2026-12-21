// Simulator stand-in for the engine's DagorMath module: the box type the rendinst queries return.
// It also makes the native simulator module (and its [es] annotation) available to every AI module
// that requires DagorMath, the way the game engine registers its ECS annotations globally.
options indenting = 2
module DagorMath shared public

require wto_sim public

struct BBox3
  boxMin : float3
  boxMax : float3
  center : float3
  width : float3