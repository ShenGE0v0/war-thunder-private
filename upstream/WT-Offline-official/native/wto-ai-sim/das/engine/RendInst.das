// Simulator stand-in for the engine's RendInst module. A ray that hits a simulated object reports it
// as a riExtra instance whose handle is the object group (WTO_SIM_RAY_HARD...), so the scripts'
// "is it hard" checks see buildings, rocks and thick trunks as immortal, and crushables as weak.
options indenting = 2
module RendInst shared public

require DagorMath
require wto_sim

let RIEX_HANDLE_NULL = 0xFFFFFFFFFFFFFFFFul

struct RendInstDesc
  isValid : bool
  isRiExtra : bool
  riExtraHandle : uint64

// The desc a ray hit of `kind` (0 terrain, else an object group) produces.
def sim_rendinst_desc(kind : int) : RendInstDesc
  var desc : RendInstDesc
  desc.isValid = kind > 0
  desc.isRiExtra = kind > 0
  desc.riExtraHandle = kind > 0 ? uint64(kind) : RIEX_HANDLE_NULL
  return desc

def handle_to_ri_type(handle : uint64) : int
  return int(handle)

def rendinst_isRIExtraGenPosInst(poolId : uint) : bool
  return poolId == 0u

def private sim_group_is_hard(group : uint) : bool
  return group == uint(WTO_SIM_RAY_HARD) || group == uint(WTO_SIM_RAY_TREE)

def riex_getInitialHP(handle : uint64) : float
  let group = uint(handle)
  if group == uint(WTO_SIM_RAY_CRUSHABLE)
    return 10.0
  return sim_group_is_hard(group) ? 1000.0 : 300.0

def riex_isWalls(poolId : uint) : bool
  return poolId == uint(WTO_SIM_RAY_HARD)

def riex_isImmortal(poolId : uint) : bool
  return sim_group_is_hard(poolId)

def riex_isInvincible(handle : uint64) : bool
  return sim_group_is_hard(uint(handle))

def riex_getRIGenExtraName(poolId : uint) : string
  return poolId == uint(WTO_SIM_RAY_CRUSHABLE) ? "sim_crushable_fence" : "sim_object"

def riex_getBsphRad(poolId : uint) : float
  return poolId == uint(WTO_SIM_RAY_CRUSHABLE) ? 1.0 : 4.0

// Plain rendinst (riGen) hits do not exist in the simulator; crushables report destructible fence metadata.
def rendinst_isRIGenPosInst(desc : RendInstDesc) : bool
  return desc.isValid && !desc.isRiExtra

def rendinst_isRIGenDestr(desc : RendInstDesc) : bool
  return desc.isValid && (!desc.isRiExtra || uint(desc.riExtraHandle) == uint(WTO_SIM_RAY_CRUSHABLE))

def getRIGenResName(desc : RendInstDesc) : string
  if !desc.isValid
    return ""
  return uint(desc.riExtraHandle) == uint(WTO_SIM_RAY_CRUSHABLE) ? "sim_crushable_fence" : "sim_object"

def getRIGenBBox(desc : RendInstDesc) : BBox3
  var box : BBox3
  if desc.isValid
    box.boxMax = float3(1.0)
  return box

// Foliage is not in the simulated geometry, so nothing is seen through leaves (the parameters only
// keep the engine's signature).
def traceTransparencyRayRIGenNormalized(p, dir : float3; len, threshold : float) : bool
  return false
