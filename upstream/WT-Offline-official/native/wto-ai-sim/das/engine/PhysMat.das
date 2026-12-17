// Simulator stand-in for the engine's PhysMat module. The simulated geometry has no physical
// materials, so every ray treats all materials alike.
options indenting = 2
module PhysMat shared public

let PHYSMAT_INVALID = -1

def get_material_id(name : string) : int
  return empty(name) ? PHYSMAT_INVALID : 0
