// Scene visibility, foliage transparency, smoke, and strict hard-occlusion queries.
// Completely separate from driving's soft-obstacle avoidance in wto_ai_terrain_common.
options indenting = 2
options no_global_heap = true
module wto_ai_sight_common shared

require ecs
require math
require strings
require DagorMath
require Dacoll
require RendInst
require PhysMat
require SmokeOccluder
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common

[never_inline]
def private wto_seg_hits_box_xz(p0, segDir : float3; segLen : float;
                                boxPos : float3; halfLen, halfWid, heightM : float) : bool
  let rad = max(halfLen, halfWid) * 0.88
  let center = boxPos + float3(0.0, heightM * 0.5, 0.0)
  let rel = center - p0
  let along = dot(rel, segDir)
  if along < 0.25 || along > segLen - 0.25
    return false
  let closest = p0 + segDir * along
  let dy = abs(closest.y - center.y)
  if dy > heightM * 0.55 + 0.35
    return false
  let dx = closest.x - center.x
  let dz = closest.z - center.z
  return (dx * dx + dz * dz) <= rad * rad

[never_inline]
def public wto_sight_units_block_segment(world : WtoWorldSnap const&;
                                         selfEid, targetEid : EntityId;
                                         p0, segDir : float3; segLen : float) : int
  for w in range(world.wreckCount)
    assume wr = world.wrecks[w]
    if wr.eid != selfEid && wr.eid != targetEid
      if wto_seg_hits_box_xz(p0, segDir, segLen, wr.pos, wr.halfLen, wr.halfWid, 2.2)
        return WTO_BLOCK_WRECK
  for i in range(world.unitCount)
    assume u = world.units[i]
    if !u.isAlive || !u.isGround || u.eid == selfEid || u.eid == targetEid
      continue
    if wto_seg_hits_box_xz(p0, segDir, segLen, u.pos, u.halfLen, u.halfWid, 2.3)
      return WTO_BLOCK_VEHICLE
  return WTO_BLOCK_NONE

[never_inline]
def private wto_sight_is_penetrable_prop(name : string) : bool
  if empty(name)
    return false
  if (find(name, "house") >= 0 || find(name, "building") >= 0 || find(name, "bunker") >= 0 ||
      find(name, "rock") >= 0 || find(name, "cliff") >= 0 || find(name, "bridge") >= 0)
    return false
  return (find(name, "lamp") >= 0 || find(name, "lantern") >= 0 || find(name, "pole") >= 0 ||
    find(name, "fence") >= 0 || find(name, "railing") >= 0 || find(name, "sign_") >= 0 ||
    find(name, "bench") >= 0 || find(name, "hay") >= 0 || find(name, "bush") >= 0 ||
    find(name, "tree") >= 0)

[never_inline]
def private wto_sight_ri_blocks_shot(desc : RendInstDesc const&) : bool
  if !desc.isValid
    return false
  if desc.isRiExtra && desc.riExtraHandle != RIEX_HANDLE_NULL
    let handle = desc.riExtraHandle
    let poolId = uint(handle_to_ri_type(handle))
    if rendinst_isRIExtraGenPosInst(poolId)
      return false
    if riex_isImmortal(poolId) || riex_isInvincible(handle)
      return true
    if wto_sight_is_penetrable_prop(riex_getRIGenExtraName(poolId))
      return false
    let maxCrushHp = max(WTO_AI_NAVBAKE_CRUSH_MAX_HP * 4.0, 120.0)
    if riex_getInitialHP(handle) <= maxCrushHp && riex_getBsphRad(poolId) < 2.8
      return false
    return true
  if rendinst_isRIGenPosInst(desc) || rendinst_isRIGenDestr(desc)
    return false
  return !wto_sight_is_penetrable_prop(getRIGenResName(desc))

[never_inline]
def private wto_sight_ri_ray_blocked(p0, dir : float3; traceLen : float; bulletMat : int) : bool
  var traveled = 0.0
  for _hop in range(12)
    var hitD = traceLen - traveled
    if hitD <= 0.02
      break
    var mat = PHYSMAT_INVALID
    var norm = float3(0.0, 1.0, 0.0)
    var desc = RendInstDesc()
    var origin = p0 + dir * traveled
    if !traceray_normalized(origin, dir, hitD, mat, norm, ETF_RI | ETF_RI_PHYS, desc, bulletMat)
      return false
    if wto_sight_ri_blocks_shot(desc)
      return true
    traveled += max(0.0, hitD) + 0.10
  return false

[never_inline]
def private wto_sight_single_ray_blocked(origin, dir : float3; traceLen : float; bulletMat : int) : int
  var p0 = origin
  if rayhit_normalized(p0, dir, traceLen, ETF_LMESH | ETF_HEIGHTMAP, PHYSMAT_INVALID)
    return WTO_BLOCK_TERRAIN
  if rayhit_normalized(p0, dir, traceLen, ETF_STRUCTURES | ETF_FRT, bulletMat)
    return WTO_BLOCK_OBJECT
  if wto_sight_ri_ray_blocked(p0, dir, traceLen, bulletMat)
    return WTO_BLOCK_OBJECT
  return WTO_BLOCK_NONE

[never_inline]
def public wto_sight_hard_segment_blocked(world : WtoWorldSnap const&;
                                          selfEid, targetEid : EntityId;
                                          fromPos, toPos : float3;
                                          sweepRadius : float; trimStartM, trimEndM : float) : int
  let delta = toPos - fromPos
  let fullLen = length(delta)
  if fullLen <= trimStartM + trimEndM + 0.2
    return WTO_BLOCK_NONE
  let dir = delta / fullLen
  let p0 = fromPos + dir * trimStartM
  let traceLen = fullLen - trimStartM - trimEndM
  var bulletMat = get_material_id("bulletRay")
  if bulletMat < 0
    bulletMat = get_material_id("aimRay")
  let centerBlk = wto_sight_single_ray_blocked(p0, dir, traceLen, bulletMat)
  if centerBlk != WTO_BLOCK_NONE
    return centerBlk
  if sweepRadius > 0.02
    let upRef = abs(dir.y) > 0.9 ? float3(1.0, 0.0, 0.0) : float3(0.0, 1.0, 0.0)
    let side = normalize(cross(dir, upRef))
    let up = cross(side, dir)
    for k in range(4)
      let off = (k == 0 ? side : (k == 1 ? -side : (k == 2 ? up : -up))) * sweepRadius
      let rimBlk = wto_sight_single_ray_blocked(p0 + off, dir, traceLen, bulletMat)
      if rimBlk != WTO_BLOCK_NONE
        return rimBlk
  return wto_sight_units_block_segment(world, selfEid, targetEid, p0, dir, traceLen)

[never_inline]
def public wto_sight_visual_clear(world : WtoWorldSnap const&;
                                  selfEid, targetEid : EntityId;
                                  eyePos, targetPt : float3) : int
  let delta = targetPt - eyePos
  let dist = length(delta)
  if dist <= 1.2
    return WTO_BLOCK_NONE
  let dir = delta / dist
  let traceLen = max(0.4, dist - 1.1)
  var p0 = eyePos
  var p1 = targetPt
  if rayhit_smoke_occluders(p0, p1)
    return WTO_BLOCK_SMOKE
  let aimMat = get_material_id("aimRay")
  if rayhit_normalized(p0, dir, traceLen, ETF_ALL, aimMat)
    return WTO_BLOCK_TERRAIN
  if traceTransparencyRayRIGenNormalized(p0, dir, traceLen, WTO_AI_PERC_FOLIAGE_TRANS)
    return WTO_BLOCK_FOLIAGE
  return wto_sight_units_block_segment(world, selfEid, targetEid, p0, dir, traceLen)

[never_inline]
def private wto_sight_build_obb_samples(eyePos : float3; tgt : WtoUnitSnap const&; var pts : float3[8]&)
  let fwd = wto_xz_normalize(tgt.hullFwd, float3(1.0, 0.0, 0.0))
  let left = float3(-fwd.z, 0.0, fwd.x)
  let los = wto_xz_normalize(tgt.pos - eyePos, fwd)
  let perp = float3(-los.z, 0.0, los.x)
  let fExt = max(0.9, tgt.halfLen * 0.89)
  let wExt = max(0.65, tgt.halfWid * 0.89)
  let sFwd = dot(fwd, perp) >= 0.0 ? 1.0 : -1.0
  let sLeft = dot(left, perp) >= 0.0 ? 1.0 : -1.0
  let base = tgt.pos + float3(0.0, 1.02, 0.0)
  pts[0] = tgt.pos + float3(0.0, 1.10, 0.0)
  pts[1] = tgt.pos + float3(0.0, 1.92, 0.0)
  pts[2] = base + fwd * (sFwd * fExt) + left * (sLeft * wExt)
  pts[3] = base - fwd * (sFwd * fExt) - left * (sLeft * wExt)
  pts[4] = base + fwd * fExt
  pts[5] = base - fwd * fExt
  pts[6] = base + fwd * (sFwd * fExt) - left * (sLeft * wExt)
  pts[7] = base - fwd * (sFwd * fExt) + left * (sLeft * wExt)

[never_inline]
def public wto_sight_check_target_samples(world : WtoWorldSnap const&;
                                          selfEid : EntityId; eyePos : float3;
                                          tgt : WtoUnitSnap const&; maxSamples : int;
                                          var outBestPt : float3&;
                                          var outVisPts : float3[6]&;
                                          var outVisCount : int&) : int
  outVisCount = 0
  if tgt.isAir
    outBestPt = tgt.pos
    if wto_sight_visual_clear(world, selfEid, tgt.eid, eyePos, tgt.pos) != WTO_BLOCK_NONE
      return 0
    outVisPts[0] = tgt.pos
    outVisCount = 1
    return 2
  var pts : float3[8]
  var visMask : bool[8]
  for i in range(8)
    pts[i] = tgt.pos
    visMask[i] = false
  wto_sight_build_obb_samples(eyePos, tgt, pts)
  let count = clamp(maxSamples, 1, 8)
  var vis = 0
  var sum = float3(0.0, 0.0, 0.0)
  for s in range(count)
    if wto_sight_visual_clear(world, selfEid, tgt.eid, eyePos, pts[s]) == WTO_BLOCK_NONE
      visMask[s] = true
      if outVisCount < WTO_MAX_VIS_SAMPLES
        outVisPts[outVisCount] = pts[s]
        outVisCount++
      sum += pts[s]
      vis++
  if vis > 0
    outBestPt = sum / float(vis)
    if vis > 1 && wto_sight_visual_clear(world, selfEid, tgt.eid, eyePos, outBestPt) != WTO_BLOCK_NONE
      let center = outBestPt
      var bestDist = 1.0e9
      for s in range(count)
        if visMask[s]
          let d = length_sq(pts[s] - center)
          if d < bestDist
            bestDist = d
            outBestPt = pts[s]
  return vis
