// Per-barrel pre-fire checks: muzzle clearance, the drag-integrated trajectory and friendlies.
// Free of engine objects, so the simulator checks its shots with it as well.
options indenting = 2
options no_global_heap = true
module wto_ai_fire_checks_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_sight_common
require %appGame.wtoai.wto_ai_estimate_common
require %appGame.wtoai.wto_ai_trigger_common
require %appGame.wtoai.wto_ai_world_common
require %appGame.wtoai.wto_ai_missile_types_common

[safe_when_uninitialized]
struct private WtoShotWindow
  center : float3 = float3(0.0, 0.0, 0.0)
  velocity : float3 = float3(0.0, 0.0, 0.0)
  along : float3 = float3(1.0, 0.0, 0.0)
  halfWidth : float = 0.0
  halfHeight : float = 0.0

def private wto_shot_hits_window(window : WtoShotWindow const&; at : float3; time : float) : bool
  let miss = at - (window.center + window.velocity * time)
  let across = float3(-window.along.z, 0.0, window.along.x)
  return abs(dot(miss, across)) <= window.halfWidth && abs(miss.y) <= window.halfHeight

[never_inline]
def public wto_gate_friendly_segment_clear(world : WtoWorldSnap const&; selfEid : EntityId;
                                            army : int; p0, p1 : float3; tMid : float) : bool
  let delta = p1 - p0
  let segLen = length(delta)
  if segLen < 0.2
    return true
  let dir = delta / segLen
  for i in range(world.unitCount)
    assume u = world.units[i]
    if !u.isAlive || !u.isGround || u.army != army || u.eid == selfEid
      continue
    let predPos = u.pos + u.vel * tMid + float3(0.0, 1.3, 0.0)
    let along = clamp(dot(predPos - p0, dir), 0.0, segLen)
    let clearR = WTO_AI_FC_FRIENDLY_CORRIDOR_M + u.halfWid
    if length_sq(predPos - (p0 + dir * along)) < clearR * clearR
      return false
  return true

[never_inline]
def private wto_gate_check_ballistic_arc(world : WtoWorldSnap const&; selfEid, targetEid : EntityId; army : int;
                                         muzzlePos, liveDir, carrierVel : float3; gravY : float;
                                         shell : WtoShellProfile const&; window : WtoShotWindow const&;
                                         checkMiss : bool; var outBlock : int&) : int
  let dragK = gravY == 0.0 ? 0.0 : wto_shot_drag(shell.dragCx, shell.massKg, shell.caliberM)
  var cur = muzzlePos
  var vel = liveDir * shell.speedMps + carrierVel
  var t = 0.0
  for step in range(64)
    let spd = length(vel)
    let remaining = dot(window.center + window.velocity * t - cur, window.along)
    if spd < 20.0 || remaining <= 0.0
      return WTO_DENY_AIM_ERR
    let segWant = min(WTO_AI_FC_BALLISTIC_STEP_M, remaining)
    let dt = clamp(segWant / spd, 0.004, 0.14)
    let accel = float3(0.0, gravY, 0.0) - vel * (dragK * spd)
    var next = cur + vel * dt + accel * (0.5 * dt * dt)
    let nextRemaining = dot(window.center + window.velocity * (t + dt) - next, window.along)
    let ends = nextRemaining <= 0.0
    var segmentTime = dt
    if ends
      let fraction = clamp(remaining / max(1.0e-5, remaining - nextRemaining), 0.0, 1.0)
      next = lerp(cur, next, fraction)
      segmentTime *= fraction
    let trimS = step == 0 ? 0.35 : 0.0
    let trimE = ends ? 0.65 : 0.0
    let blk = wto_sight_hard_segment_blocked(world, selfEid, targetEid, cur, next, WTO_AI_FC_BALLISTIC_SWEEP_R_M, trimS, trimE)
    if blk != WTO_BLOCK_NONE
      outBlock = blk
      return WTO_DENY_ARC_HARD
    if !wto_gate_friendly_segment_clear(world, selfEid, army, cur, next, t + segmentTime * 0.5)
      return WTO_DENY_FRIENDLY
    t += segmentTime
    if ends
      return (!checkMiss || wto_shot_hits_window(window, next, t)) ? WTO_DENY_OK : WTO_DENY_AIM_ERR
    cur = next
    vel = vel + accel * dt
  return WTO_DENY_AIM_ERR

[never_inline]
def public wto_fire_check_barrel(world : WtoWorldSnap const&; unitPos, unitVel : float3;
                                  slot : WtoBotSlot const&; muzzlePos, liveDir, aimPt : float3;
                                  shell : WtoShellProfile const&; checkMiss : bool;
                                  var outBlock : int&) : int
  let guided = shell.guidance != WTO_GUIDANCE_NONE || wto_is_guided_missile_shot(slot.spec, shell.dragCx)
  return wto_fire_check_shot(world, unitPos, unitVel, slot, muzzlePos, liveDir, aimPt, shell, checkMiss, guided, outBlock)

// A guided missile from a separate launcher: a straight line to the target without drop.
def public wto_fire_check_guided_line(world : WtoWorldSnap const&; unitPos : float3; slot : WtoBotSlot const&;
                                      muzzlePos, liveDir, aimPt : float3; shell : WtoShellProfile const&;
                                      var outBlock : int&) : int
  let still = float3(0.0, 0.0, 0.0)
  return wto_fire_check_shot(world, unitPos, still, slot, muzzlePos, liveDir, aimPt, shell, false, true, outBlock)

[never_inline]
def private wto_fire_check_shot(world : WtoWorldSnap const&; unitPos, unitVel : float3;
                                slot : WtoBotSlot const&; muzzlePos, liveDir, aimPt : float3;
                                shell : WtoShellProfile const&; checkMiss, guided : bool;
                                var outBlock : int&) : int
  let carrier = guided ? float3(0.0, 0.0, 0.0) : unitVel
  let rawDist = length(aimPt - muzzlePos)
  let vEff = wto_shell_eff_speed(slot.spec, shell.speedMps, shell.dragCx, shell.massKg, shell.caliberM, rawDist)
  let tofApprox = clamp(rawDist / max(120.0, vEff), 0.0, 3.5)
  let worldAimPt = aimPt + carrier * tofApprox
  let straightBlk = wto_sight_hard_segment_blocked(world, slot.eid, slot.perceive.targetEid, muzzlePos, worldAimPt, 0.05, 0.35, 0.65)
  if straightBlk != WTO_BLOCK_NONE
    outBlock = straightBlk
    return WTO_DENY_MUZZLE_HARD
  let idx = wto_world_find_unit(world, slot.perceive.targetEid)
  if idx < 0
    return WTO_DENY_NO_TARGET
  assume target = world.units[idx]
  var window = WtoShotWindow()
  window.center = slot.perceive.visibleAimPt
  window.velocity = wto_est_target_vel(slot.perceive)
  window.along = wto_xz_normalize(window.center - muzzlePos, liveDir)
  let dist = sqrt(wto_xz_dist_sq(unitPos, target.pos))
  wto_trig_target_half(unitPos, target, dist, slot.perceive.visiblePointCount, window.halfWidth, window.halfHeight)
  let across = float3(-window.along.z, 0.0, window.along.x)
  for k in range(slot.perceive.visSampleCount)
    let rel = slot.perceive.visSamples[k] - window.center
    window.halfWidth = max(window.halfWidth, abs(dot(rel, across)) + 0.25)
    window.halfHeight = max(window.halfHeight, abs(rel.y) + 0.25)
  return wto_gate_check_ballistic_arc(world, slot.eid, slot.perceive.targetEid, slot.army,
    muzzlePos, liveDir, carrier, guided ? 0.0 : -9.81, shell, window, checkMiss, outBlock)
