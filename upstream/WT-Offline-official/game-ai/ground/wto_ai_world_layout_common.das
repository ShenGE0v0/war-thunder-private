// Battle layout in the world snapshot: capture zones, battle mode, battle centre and radius, and
// each team's spawn centre, from zone and spawn data the host collects (the game's capture zone
// entities and respawn points in wto_ai_world_zones_common, the map's points in the simulator).
options indenting = 2
options no_global_heap = true
module wto_ai_world_layout_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_types_common

// Battle mode from the zone names when they tell it, else from the initial zone owners.
[never_inline]
def private wto_detect_battle_mode(var snap : WtoWorldSnap&; nameHint : int)
  if snap.battleMode != WTO_MODE_UNKNOWN || snap.capCount <= 0
    return
  var own0 = 0
  var own1 = 0
  var own2 = 0
  for i in range(snap.capCount)
    let o = snap.caps[i].ownerArmy
    if o == 1
      own1++
    elif o == 2
      own2++
    else
      own0++
  if nameHint != WTO_MODE_UNKNOWN
    snap.battleMode = nameHint
  elif own1 >= 1 && own2 >= 1
    snap.battleMode = WTO_MODE_BTTL
  elif snap.capCount == 1
    snap.battleMode = WTO_MODE_CONQ
  else
    snap.battleMode = WTO_MODE_DOM
  print("WTO_AI|MODE|mode={snap.battleMode}|caps={snap.capCount}|own={own0}/{own1}/{own2}\n")

// The enabled capture zones, in the host's order (ids, centres on the ground, radii, owning team
// 0..2 and capture progress -100..100). A change of the zone set or of an owner bumps zoneVersion.
[never_inline]
def public wto_layout_set_caps(var snap : WtoWorldSnap&; count : int; ids : int[8]; centers : float3[8];
                               radii : float[8]; owners : int[8]; progress : float[8]; nameHint : int)
  let prevCount = snap.capCount
  var changed = count != prevCount
  for i in range(min(count, WTO_MAX_CAPS))
    let own = owners[i]
    let prog = progress[i]
    changed = changed || (i < prevCount && snap.caps[i].ownerArmy != own)
    snap.caps[i].zoneId = ids[i]
    snap.caps[i].center = centers[i]
    snap.caps[i].radius = radii[i]
    snap.caps[i].ownerArmy = own
    snap.caps[i].progress = prog
    snap.caps[i].contested = (own == 1 && prog > -99.0) || (own == 2 && prog < 99.0) || (own == 0 && abs(prog) > 1.0)
  snap.capCount = min(count, WTO_MAX_CAPS)
  wto_detect_battle_mode(snap, nameHint)
  if changed
    snap.zoneVersion++

// Battle centre and radius from the capture zones; without zones, around the teams' spawns, so the
// host calls it again after the team spawn centres change.
[never_inline]
def public wto_layout_battle_bounds(var snap : WtoWorldSnap&)
  if snap.capCount > 0
    var sum = float3(0.0, 0.0, 0.0)
    for i in range(snap.capCount)
      sum += snap.caps[i].center
    snap.battleCenter = sum / float(snap.capCount)
    var maxDSq = 0.0
    for i in range(snap.capCount)
      maxDSq = max(maxDSq, wto_xz_dist_sq(snap.caps[i].center, snap.battleCenter))
    snap.battleRadius = clamp(sqrt(maxDSq) + 650.0, 850.0, 2400.0)
    return
  var fallbackSum = float3(0.0, 0.0, 0.0)
  var fallbackCnt = 0
  for a in range(1, 3)
    if snap.teamSpawnValid[a]
      fallbackSum += snap.teamSpawnCenter[a]
      fallbackCnt++
  if fallbackCnt > 0
    snap.battleCenter = fallbackSum / float(fallbackCnt)
    snap.battleRadius = 1200.0

// Spawn points within this distance of the battle centre count for the team spawn centre.
def public wto_layout_spawn_reach_sq(snap : WtoWorldSnap const&) : float
  return wto_sq(max(snap.battleRadius * 2.2, 2200.0))

// True while a team's spawn centre still has to come from spawn points.
def public wto_layout_needs_spawns(snap : WtoWorldSnap const&) : bool
  return !snap.teamSpawnFromPoints[1] || !snap.teamSpawnFromPoints[2]

// Team spawn centres from the summed ground spawn points of each team (index = army); a team
// without points falls back once to the centre of its live ground units.
[never_inline]
def public wto_layout_team_spawns(var snap : WtoWorldSnap&; sumPos : float3[3]; spCnt : int[3])
  for a in range(1, 3)
    if spCnt[a] > 0
      snap.teamSpawnCenter[a] = sumPos[a] / float(spCnt[a])
      snap.teamSpawnValid[a] = true
      snap.teamSpawnFromPoints[a] = true
    elif !snap.teamSpawnValid[a]
      var uSum = float3(0.0, 0.0, 0.0)
      var uCnt = 0
      for i in range(snap.unitCount)
        assume u = snap.units[i]
        if u.isAlive && u.isGround && u.army == a
          uSum += u.pos
          uCnt++
      if uCnt > 0
        snap.teamSpawnCenter[a] = uSum / float(uCnt)
        snap.teamSpawnValid[a] = true
