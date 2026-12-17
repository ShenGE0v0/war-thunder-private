// Shared hull projections for route traffic, speed caps, and forward and rear clearance.
options indenting = 2
options no_global_heap = true
module wto_ai_traffic_geometry_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_types_common

// A vehicle or wreck seen from the bot: how far ahead (along) and to the left (lat) its centre is,
// and the half extents of its hull along and across the bot's heading.
[safe_when_uninitialized]
struct public WtoTrafficBody
  idx : int = -1
  isWreck : bool = false
  pos : float3 = float3(0.0, 0.0, 0.0)
  vel : float3 = float3(0.0, 0.0, 0.0)
  along : float = 0.0
  lat : float = 0.0
  extAlong : float = 0.0
  extLat : float = 0.0

[never_inline]
def public wto_traffic_frame(myPos, dir, pos, vel, fwd : float3; halfLen, halfWid : float; var body : WtoTrafficBody&)
  let left = float3(-dir.z, 0.0, dir.x)
  let rel = float3(pos.x - myPos.x, 0.0, pos.z - myPos.z)
  let fd = abs(dot(fwd, dir))
  let fl = abs(dot(fwd, left))
  body.pos = pos
  body.vel = vel
  body.along = dot(rel, dir)
  body.lat = dot(rel, left)
  body.extAlong = halfLen * fd + halfWid * fl
  body.extLat = halfLen * fl + halfWid * fd

// Free distance from the bot's front to the body's near end; negative once they overlap.
[never_inline]
def public wto_traffic_gap(body : WtoTrafficBody const&; spec : WtoVehicleSpec const&) : float
  return body.along - spec.halfLen - body.extAlong

// Sideways distance between the centres that lets the hulls pass with passMarginM between them.
[never_inline]
def public wto_traffic_need(body : WtoTrafficBody const&; spec : WtoVehicleSpec const&) : float
  return spec.halfWid + body.extLat + WTO_AI_PF_PASS_MARGIN_M

[never_inline]
def public wto_traffic_in_lane(body : WtoTrafficBody const&; spec : WtoVehicleSpec const&; maxGap : float) : bool
  return body.along > 0.0 && abs(body.lat) < wto_traffic_need(body, spec) && wto_traffic_gap(body, spec) < maxGap

[safe_when_uninitialized]
struct public WtoTrafficClearance
  frontM : float = 99.0
  rearM : float = 99.0
  frontSpeed : float = 0.0
  rearSpeed : float = 0.0

def private wto_traffic_clip(body : WtoTrafficBody const&; spec : WtoVehicleSpec const&;
                             hullDir : float3; var clearance : WtoTrafficClearance&)
  if abs(body.lat) >= wto_traffic_need(body, spec)
    return
  let edge = max(0.0, abs(body.along) - body.extAlong)
  if body.along >= 0.0 && edge < clearance.frontM
    clearance.frontM = edge
    clearance.frontSpeed = dot(body.vel, hullDir)
  elif body.along < 0.0 && edge < clearance.rearM
    clearance.rearM = edge
    clearance.rearSpeed = -dot(body.vel, hullDir)

// Project both ends of the current hull against living vehicles of either team and wrecks.
[never_inline]
def public wto_traffic_clearance(world : WtoWorldSnap const&; myPos, hullDir : float3;
                                 slot : WtoBotSlot const&; var clear : WtoTrafficClearance&)
  var body = WtoTrafficBody()
  for i in range(world.unitCount)
    assume u = world.units[i]
    if u.eid == slot.eid || !u.isGround || !u.isAlive
      continue
    wto_traffic_frame(myPos, hullDir, u.pos, u.vel, u.hullFwd, u.halfLen, u.halfWid, body)
    wto_traffic_clip(body, slot.spec, hullDir, clear)
  let still = float3(0.0, 0.0, 0.0)
  for i in range(world.wreckCount)
    assume w = world.wrecks[i]
    if w.eid == slot.eid
      continue
    wto_traffic_frame(myPos, hullDir, w.pos, still, w.hullFwd, w.halfLen, w.halfWid, body)
    wto_traffic_clip(body, slot.spec, hullDir, clear)

def public wto_traffic_brake_speed(edgeM, neighborSpeed, currentSpeed, halfLen : float) : float
  if edgeM >= 99.0
    return 99.0
  let room = edgeM - halfLen - WTO_AI_PF_BUMPER_STOP_M
  if room <= 0.0
    return 0.0
  let closing = max(0.0, currentSpeed - neighborSpeed)
  let remaining = max(0.0, room - closing * WTO_AI_NAV_TICK_SEC)
  return max(0.0, neighborSpeed + sqrt(2.0 * WTO_AI_PF_BRAKE_DECEL * remaining))
