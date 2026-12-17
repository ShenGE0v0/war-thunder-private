// Simulator stand-in for the engine's stock pathfinder: the simulated battle has only the baked
// navigation pack, so the stock mesh is never loaded and the scripts' fallback finds no path. The
// parameters only keep the engine's signatures.
options indenting = 2
module pathfinder shared public

def pathfinder_is_loaded_ex(index : int) : bool
  return false

def project_to_nearest_navmesh_point_no_obstacles_ex(index : int; var pt : float3&; extents : float3) : bool
  return false

def find_path_ex(index : int; start, goal, extents : float3; stepSize, stepHeight : float; filter : void?;
                 blk : block<(path : array<float3>#) : void>) : bool
  return false
