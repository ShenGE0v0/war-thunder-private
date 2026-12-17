// The simulated battle's world: lines up both teams at their spawns, advances capture zones by
// the vehicles inside them, and fills the AI's world snapshot the way wto_ai_world_refresh_common
// does in the game (zones, bounds and team spawns through wto_ai_world_layout_common).
options indenting = 2
module sim_world shared public

require math
require ecs
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_world_layout_common
require %wtosim.sim_tuning
require %wtosim.sim_level
require %wtosim.sim_vehicle
require %wtosim.sim_scenario

[safe_when_uninitialized]
struct SimCapState
  owner : int
  progress : float          // -100 held by army 1 .. 100 held by army 2

// The scenario's vehicles of one army. A vehicle with its own spawn starts there; the others go one
// to each of the mission's spawn places, facing as the place does (a further row
// SIM_SPAWN_SPACING_M behind when there are more vehicles than places). Map data without the
// places spreads them over the merged spawn points, lined up across the direction to the battle
// (the centre of the capture zones, or the other team's first spawn).
def private spawn_team(sc : SimScenario; var vs : array<SimVehicle>; army : int; points : array<float3>; slots : array<float4>; toward : float3)
  var count = 0
  for d in sc.vehicles
    if d.army == army && !d.hasSpawn
      count++
  let perPoint = (count + length(points) - 1) / length(points)
  var k = 0
  var placed = 0
  for di in range(length(sc.vehicles))
    assume d = sc.vehicles[di]
    if d.army != army
      continue
    let eid = uint(army * 1000 + k + 1)
    k++
    if d.hasSpawn
      var at = float3(d.spawn.x, 0.0, d.spawn.y)
      at.y = sim_ground_y(at.x, at.z, points[0].y + 20.0)
      vs |> push(sim_vehicle_make(eid, di, d, at, d.spawn.z * WTO_DEG_TO_RAD))
      continue
    if length(slots) > 0
      let s = slots[placed % length(slots)]
      let back = float(placed / length(slots)) * SIM_SPAWN_SPACING_M
      var at = float3(s.x - cos(s.w) * back, 0.0, s.z - sin(s.w) * back)
      at.y = sim_ground_y(at.x, at.z, s.y + 20.0)
      placed++
      vs |> push(sim_vehicle_make(eid, di, d, at, s.w))
      continue
    let p = points[placed % length(points)]
    let row = placed / length(points)
    placed++
    let fwd = wto_xz_normalize(toward - p, float3(1.0, 0.0, 0.0))
    let side = float3(-fwd.z, 0.0, fwd.x)
    let offset = (float(row) - 0.5 * float(perPoint - 1)) * SIM_SPAWN_SPACING_M
    var pos = p + side * offset
    pos.y = sim_ground_y(pos.x, pos.z, p.y + 20.0)
    vs |> push(sim_vehicle_make(eid, di, d, pos, atan2(fwd.z, fwd.x)))

def sim_world_spawn(sc : SimScenario; lvl : SimLevel; var vs : array<SimVehicle>; var caps : array<SimCapState>)
  var center = float3(0.0)
  for c in lvl.caps
    center += c.center
  let toward1 = length(lvl.caps) > 0 ? center / float(length(lvl.caps)) : lvl.spawns2[0]
  let toward2 = length(lvl.caps) > 0 ? toward1 : lvl.spawns1[0]
  spawn_team(sc, vs, 1, lvl.spawns1, lvl.slots1, toward1)
  spawn_team(sc, vs, 2, lvl.spawns2, lvl.slots2, toward2)
  for c in lvl.caps
    caps |> push(SimCapState())

// Capture progress: one team alone in a zone moves it toward its side at one rate however many
// vehicles it has inside; both teams inside hold it. Ownership changes at -100, 0 and 100.
def sim_caps_update(lvl : SimLevel; vs : array<SimVehicle>; var caps : array<SimCapState>; dt : float)
  for ci in range(length(caps))
    assume zone = lvl.caps[ci]
    var n1 = 0
    var n2 = 0
    for v in vs
      if v.alive && wto_xz_dist_sq(v.pos, zone.center) <= wto_sq(zone.radius) && abs(v.pos.y - zone.center.y) < 20.0
        if v.army == 1
          n1++
        else
          n2++
    if (n1 > 0) == (n2 > 0)
      continue
    let rate = SIM_CAP_RATE_PER_SEC * dt
    let prog = clamp(caps[ci].progress + (n2 > 0 ? rate : -rate), -100.0, 100.0)
    var owner = caps[ci].owner
    if prog <= -100.0
      owner = 1
    elif prog >= 100.0
      owner = 2
    elif (owner == 1 && prog >= 0.0) || (owner == 2 && prog <= 0.0)
      owner = 0
    if owner != caps[ci].owner
      print("WTO_AI|ZONE_CAP|area={ci}|from={caps[ci].owner}|to={owner}\n")
    caps[ci].owner = owner
    caps[ci].progress = prog

def sim_tickets_init(var snap : WtoWorldSnap)
  snap.teamTickets[0] = 0.0
  snap.teamMaxTickets[0] = 0.0
  snap.teamTickets[1] = 1000.0
  snap.teamMaxTickets[1] = 1000.0
  snap.teamTickets[2] = 1000.0
  snap.teamMaxTickets[2] = 1000.0
  snap.ticketsValid = true

def sim_tickets_on_death(var snap : WtoWorldSnap; army : int)
  if snap.ticketsValid && (army == 1 || army == 2)
    snap.teamTickets[army] = max(0.0, snap.teamTickets[army] - 40.0)

def sim_tickets_bleed(caps : array<SimCapState>; var snap : WtoWorldSnap; dt : float)
  if !snap.ticketsValid || length(caps) == 0
    return
  var owned1 = 0
  var owned2 = 0
  for c in caps
    if c.owner == 1
      owned1++
    elif c.owner == 2
      owned2++
  if snap.battleMode == WTO_MODE_BTTL
    if owned1 == length(caps)
      snap.teamTickets[2] = max(0.0, snap.teamTickets[2] - 3.5 * dt)
    elif owned2 == length(caps)
      snap.teamTickets[1] = max(0.0, snap.teamTickets[1] - 3.5 * dt)
  elif owned1 > owned2
    snap.teamTickets[2] = max(0.0, snap.teamTickets[2] - 3.5 * dt)
  elif owned2 > owned1
    snap.teamTickets[1] = max(0.0, snap.teamTickets[1] - 3.5 * dt)

def private fill_unit(var su : WtoUnitSnap; v : SimVehicle; now : float; sampleGun : bool)
  su.eid = v.eid
  su.army = v.army
  su.pos = v.pos
  su.vel = sim_vehicle_vel(v)
  su.hullFwd = wto_xz_normalize(v.fwd3, float3(1.0, 0.0, 0.0))
  su.hullFwd3 = v.fwd3
  su.hullLeft = v.left3
  su.hasGun = sampleGun && v.hasGun
  su.gunDir = sim_vehicle_gun_dir(v)
  su.halfLen = v.spec.halfLen
  su.halfWid = v.spec.halfWid
  su.engineRpm = clamp(abs(v.speed) / max(1.0, v.spec.vMaxFwd), 0.0, 1.0)
  su.isAlive = true
  su.isGround = true
  su.isAir = false
  su.isLightTag = v.role == WTO_ROLE_LIGHT
  su.isShooting = now - v.lastShotAt < SIM_SHOOTING_SEC
  su.isBurn = false
  su.isHuman = false

def private fill_layout(lvl : SimLevel; caps : array<SimCapState>; var snap : WtoWorldSnap)
  var ids : int[8]
  var centers : float3[8]
  var radii : float[8]
  var owners : int[8]
  var progress : float[8]
  let count = min(length(caps), WTO_MAX_CAPS)
  for i in range(count)
    ids[i] = i
    centers[i] = lvl.caps[i].center
    radii[i] = lvl.caps[i].radius
    owners[i] = caps[i].owner
    progress[i] = caps[i].progress
  wto_layout_set_caps(snap, count, ids, centers, radii, owners, progress, lvl.modeHint)
  wto_layout_battle_bounds(snap)
  if wto_layout_needs_spawns(snap)
    var sumPos : float3[3]
    var spCnt : int[3]
    for p in lvl.spawns1
      sumPos[1] += p
      spCnt[1]++
    for p in lvl.spawns2
      sumPos[2] += p
      spCnt[2]++
    wto_layout_team_spawns(snap, sumPos, spCnt)
    wto_layout_battle_bounds(snap)

// The AI's world snapshot of this frame; guns are read on trace frames, as in the game.
def sim_world_refresh(now : float; sampleGuns : bool; lvl : SimLevel; vs : array<SimVehicle>;
                      caps : array<SimCapState>; var snap : WtoWorldSnap)
  snap.time = now
  if snap.matchStartAt < -50.0
    snap.matchStartAt = now
  let doGuns = sampleGuns || now >= snap.nextGunSampleAt
  if doGuns
    snap.nextGunSampleAt = now + 0.1
  snap.unitCount = 0
  snap.wreckCount = 0
  for v in vs
    if !v.alive
      if snap.wreckCount < WTO_MAX_WRECKS
        assume w = snap.wrecks[snap.wreckCount]
        w.eid = v.eid
        w.pos = v.pos
        w.hullFwd = sim_vehicle_fwd(v)
        w.halfLen = v.spec.halfLen
        w.halfWid = v.spec.halfWid
        snap.wreckCount++
    elif snap.unitCount < WTO_MAX_UNITS
      fill_unit(snap.units[snap.unitCount], v, now, true)
      snap.unitCount++
  if now >= snap.nextCapRefreshAt
    snap.nextCapRefreshAt = now + 0.5
    fill_layout(lvl, caps, snap)
  snap.valid = true
