// Simulator stand-in for the engine's CollRes module: collision-node transforms and bounds of a
// unit's visual. The compile-check stubs treat every resource as empty.
options indenting = 2
module CollRes shared public

require math
require DagorMath

[safe_when_uninitialized]
struct CollisionResource
  nodeCount : int = 0

[safe_when_uninitialized]
struct CollNodeTree
  nodeCount : int = 0

[safe_when_uninitialized]
struct CollNodeBBox
  boxMin : float3 = float3(0.0, 0.0, 0.0)
  boxMax : float3 = float3(0.0, 0.0, 0.0)
  center : float3 = float3(0.0, 0.0, 0.0)
  width : float3 = float3(0.0, 0.0, 0.0)

// Fills nodeTm from the unit transform; the fourth argument is the optional node tree override.
def collres_get_collision_node_tm(collres : CollisionResource const&; nodeId : int; transform : float3x4; nodeTree : CollNodeTree?; var nodeTm : float3x4&) : bool
  nodeTm = transform
  return false

def collres_get_node_bbox(collres : CollisionResource const&; nodeId : int) : CollNodeBBox
  return CollNodeBBox()