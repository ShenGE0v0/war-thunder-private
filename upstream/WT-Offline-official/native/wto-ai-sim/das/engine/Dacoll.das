// Simulator stand-in for the engine's Dacoll module: the engine's ray, ground and water traces over
// the simulated level geometry (module wto_sim). Trace flags map onto geometry groups: land mesh
// and heightmap are the terrain, static structures are bridge decks and platforms, rendinst rays
// see every placed object. Physical materials do not exist in the simulator; the material
// parameters only keep the engine's signatures.
options indenting = 2
module Dacoll shared public

require math
require RendInst
require wto_sim

let ETF_LMESH = 1
let ETF_HEIGHTMAP = 2
let ETF_STRUCTURES = 4
let ETF_FRT = 8
let ETF_RI = 16
let ETF_RI_PHYS = 32
let ETF_ALL = 63

struct ShapeQueryOutput
  t : float
  norm : float3
  res : float3

def sim_trace_mask(flags : int; rayMat : int = -1) : int
  var mask = 0
  if (flags & (ETF_LMESH | ETF_HEIGHTMAP)) != 0
    mask |= WTO_SIM_RAY_TERRAIN
  if (flags & (ETF_STRUCTURES | ETF_FRT)) != 0
    mask |= WTO_SIM_RAY_BRIDGE | WTO_SIM_RAY_PLATFORM
  if (flags & (ETF_RI | ETF_RI_PHYS)) != 0
    if rayMat >= 0
      mask |= WTO_SIM_RAY_HARD | WTO_SIM_RAY_BRIDGE | WTO_SIM_RAY_PLATFORM
    else
      mask |= WTO_SIM_RAY_ALL & ~WTO_SIM_RAY_TERRAIN
  return mask

// True when something in `flags` lies within `len` of `p` along `dir`. The engine takes both
// points by reference (Point3 const&), so a temporary float3 does not compile in the game either.
def rayhit_normalized(p, dir : float3&; len : float; flags, rayMat : int) : bool
  var kind = 0
  var norm = float3(0.0)
  return wto_sim_geo_ray(p, dir, len, sim_trace_mask(flags, rayMat), kind, norm) >= 0.0

// First hit within `t`: shortens `t` to it and reports its normal and object.
def traceray_normalized(p, dir : float3; var t : float&; var mat : int&; var norm : float3&; flags : int;
                        var desc : RendInstDesc&; rayMat : int) : bool
  var kind = 0
  let d = wto_sim_geo_ray(p, dir, t, sim_trace_mask(flags, rayMat), kind, norm)
  if d < 0.0
    return false
  t = d
  mat = 0
  desc = sim_rendinst_desc(kind)
  return true

// Straight down from `p` within `t` (the live world-zone sampler uses this shorter form).
def tracedown_normalized(p : float3; var t : float&; flags : int) : bool
  var norm = float3(0.0, 1.0, 0.0)
  return tracedown_normalized(p, t, norm, flags)

// Straight down from `p` within `t`.
def tracedown_normalized(p : float3; var t : float&; var norm : float3&; flags : int) : bool
  var kind = 0
  let d = wto_sim_geo_ray(p, float3(0.0, -1.0, 0.0), t, sim_trace_mask(flags), kind, norm)
  if d < 0.0
    return false
  t = d
  return true

// The level's water surface is one plane; levels without water have none.
def traceht_water(p : float3; var y : float&) : bool
  let level = wto_sim_geo_water()
  if level < -1.0e5 || p.y < level - 1.0e5
    return false
  y = level
  return true

// A sphere swept from p0 to p1, approximated by its centre ray and four rays at its rim.
def sphere_cast(p0, p1 : float3; radius : float; var out : ShapeQueryOutput&) : bool
  let delta = p1 - p0
  let len = length(delta)
  if len < 1.0e-3
    return false
  let dir = delta / len
  let side = normalize(cross(dir, abs(dir.y) > 0.9 ? float3(1.0, 0.0, 0.0) : float3(0.0, 1.0, 0.0)))
  let up = cross(side, dir)
  let mask = WTO_SIM_RAY_HARD | WTO_SIM_RAY_BRIDGE | WTO_SIM_RAY_PLATFORM
  var kind = 0
  var norm = float3(0.0)
  var best = -1.0
  for k in range(5)
    let offset = k == 0 ? float3(0.0) : (k == 1 ? side : (k == 2 ? -side : (k == 3 ? up : -up))) * radius
    let d = wto_sim_geo_ray(p0 + offset, dir, len, mask, kind, norm)
    if d >= 0.0 && (best < 0.0 || d < best)
      best = d
      out.norm = norm
  if best < 0.0
    return false
  out.t = best
  out.res = p0 + dir * best
  return true