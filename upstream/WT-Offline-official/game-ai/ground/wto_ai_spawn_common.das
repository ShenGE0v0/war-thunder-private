// Mission AI that the ground AI spawns itself: the air-defence vehicles it fields (single SPAA,
// a battery's radar vehicle and launchers), created the way stock sam_sites.das creates its own
// units. A player-slot bot cannot radiate or launch, so air defence only works as mission AI.
//
// Every spawn point is probed against the map's real collision geometry before anything is
// created: a downward ray gives the true ground height and slope, the hull footprint is probed
// at its corners, and clearance rays reject anything enclosed by walls or roofed over. The
// engine's own ground placement then sets the vehicle down on that point.
options indenting = 2
options no_global_heap = true
module wto_ai_spawn_common shared

require ecs
require math
require strings
require DagorMath
require Dacoll
require Mission
require Unit
require IGroundModel
require Weapon
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_world_types_common
require %appGame.wtoai.wto_ai_terrain_common
require %appGame.wtoai.wto_ai_specs_common

let public WTO_SPAWN_RING_NEAR_M = 14.0
let public WTO_SPAWN_RING_FAR_M = 22.0
// Largest height difference allowed between the centre of a hull footprint and any of its
// probes: above it a hull would hang over an edge or rest on a step.
let private WTO_SPAWN_FOOTPRINT_STEP_M = 0.6

def public wto_spawn_bare_class(className : string) : string
  return starts_with(className, "tankModels/") ? slice(className, 11) : className

// Open-sky score of a point: -1 when something solid is closer than the clearances asked for.
[never_inline]
def public wto_spawn_sky_score(pt : float3; horizClearM, upClearM : float) : float
  let base = pt + float3(0.0, 2.5, 0.0)
  // Straight up check (critical for radar dishes and vertical launchers).
  if upClearM > 0.0
    if wto_terrain_hard_ray(base, float3(0.0, 1.0, 0.0), upClearM) < upClearM - 0.5
      return -1.0
  var score = 0.0
  // 4 cardinal horizontal + 45-degree sky rays.
  for k in range(4)
    let ang = float(k) * (WTO_PI * 0.5)
    let hDir = float3(cos(ang), 0.0, sin(ang))
    let hHit = wto_terrain_hard_ray(base, hDir, horizClearM)
    if hHit < horizClearM * 0.75
      return -1.0
    score += hHit / horizClearM
    let skyDir = normalize(float3(hDir.x * 0.7071, 0.7071, hDir.z * 0.7071))
    let skyHit = wto_terrain_hard_ray(base, skyDir, 24.0)
    score += skyHit / 24.0
  return score

// True ground height under a point: flat enough for a hull, and nothing but ground above it.
def private wto_spawn_probe_ground(pt : float3; var outY : float&) : bool
  var drop = 6.0
  var norm = float3(0.0, 1.0, 0.0)
  if !tracedown_normalized(float3(pt.x, pt.y + 4.0, pt.z), drop, norm, ETF_LMESH | ETF_HEIGHTMAP | ETF_STRUCTURES | ETF_FRT)
    return false
  if norm.y < 0.88
    return false
  outY = pt.y + 4.0 - drop
  return true

// The point is on valid, dry, not too steep ground inside this army's area, and the whole hull
// footprint rests on it: a square of the hull's size is probed at its centre, corners and edge
// centres, and no probe may differ from the centre by more than WTO_SPAWN_FOOTPRINT_STEP_M.
// `pt` receives the ground height of its centre; `halfLen`/`halfWid` are the hull's half sizes.
[never_inline]
def public wto_spawn_ground_ok(army : int; var pt : float3&; halfLen, halfWid : float) : bool
  if !wto_terrain_point_valid(army, pt)
    return false
  // Probed as a square of the longer half dimension: the hull's heading is not known here.
  let h = clamp(max(halfLen, halfWid), 2.0, 6.5)
  var probeY = 0.0
  if !wto_spawn_probe_ground(float3(pt.x, pt.y, pt.z), probeY) || abs(probeY - pt.y) > WTO_SPAWN_FOOTPRINT_STEP_M
    return false
  for c in range(8)
    let corner = c < 4
    let ox = corner ? ((c & 1) == 0 ? h : -h) : (c == 4 ? h : (c == 5 ? -h : 0.0))
    let oz = corner ? ((c & 2) == 0 ? h : -h) : (c == 6 ? h : (c == 7 ? -h : 0.0))
    if !wto_spawn_probe_ground(float3(pt.x + ox, pt.y, pt.z + oz), probeY)
      return false
    if abs(probeY - pt.y) > WTO_SPAWN_FOOTPRINT_STEP_M
      return false
  return true

// Free spot on open, level ground around `pos`: two rings, clear of the `avoid` points and of
// every live ground unit, preferring a place beside the hull (perpendicular to `fwd`) over one in
// front of it. `halfLen`/`halfWid` is the hull every candidate has to support.
[never_inline]
def public wto_spawn_pick_spot(world : WtoWorldSnap const&; army : int; pos, fwd : float3;
                               halfLen, halfWid : float; avoid : float3[4]; avoidCount : int;
                               seed : int; var outPos : float3&) : bool
  let side = float3(-fwd.z, 0.0, fwd.x)
  var bestScore = -1.0e9
  var found = false
  for ri in range(2)
    let rad = ri == 0 ? WTO_SPAWN_RING_NEAR_M : WTO_SPAWN_RING_FAR_M
    for ai in range(16)
      let ang = (float(ai) / 16.0) * (2.0 * WTO_PI) + float(seed & 1) * 0.196
      let dir = float3(cos(ang), 0.0, sin(ang))
      var cand = float3(pos.x + dir.x * rad, pos.y, pos.z + dir.z * rad)
      if !wto_spawn_ground_ok(army, cand, halfLen, halfWid)
        continue
      if abs(cand.y - pos.y) > 3.5
        continue
      var conflict = false
      for p in range(avoidCount)
        if wto_xz_dist_sq(cand, avoid[p]) < 10.0 * 10.0
          conflict = true
          break
      if !conflict
        for ui in range(world.unitCount)
          if world.units[ui].isAlive && !world.units[ui].isAir && wto_xz_dist_sq(cand, world.units[ui].pos) < 8.0 * 8.0
            conflict = true
            break
      if conflict
        continue
      let skyScore = wto_spawn_sky_score(cand, 8.0, 24.0)
      if skyScore < 0.0
        continue
      let score = skyScore + abs(dot(dir, side)) - float(ri) * 0.5
      if score > bestScore
        bestScore = score
        outPos = cand
        found = true
  return found

// Creates the vehicle as a stock AI unit at a probed point, facing `fwd`, air targets only:
// nothing spawned here fights ground units. A positive ticket cost goes through the stock
// on-death ticket rule of mission units; 0 leaves the team's tickets alone.
[never_inline]
def private wto_spawn_apply_arm(var init : ComponentsInitializer; className : string)
  using() <| $(var names : StringList)
    using() <| $(var counts : IntList)
      if wto_specs_hybrid_arming(className, names, counts)
        init |> set("setting__bullets", names)
        init |> set("setting__bulletsCount", counts)

// Stock nuclear_escalation airfield SPAAs pass these two universal mods so the normal tank
// repair system has a toolkit (field repair of radar/weapons/fire control) and an extinguisher
// (fire stops repair until put out). Without them a static SPAA can only fix no-toolkit walking
// parts and sits crippled on its post for the rest of the battle.
[never_inline]
def private wto_spawn_apply_mods(var init : ComponentsInitializer)
  using() <| $(var mods : StringList)
    mods |> push("tank_tool_kit")
    mods |> push("manual_extinguisher")
    init |> set("unit_params__modList", mods)

[never_inline]
def public wto_spawn_unit(className : string; army : int; pos, fwd : float3; ticketCost : int;
                          missionName : string = "") : EntityId
  var tm : float3x4
  let f = wto_xz_normalize(fwd, float3(1.0, 0.0, 0.0))
  let up = float3(0.0, 1.0, 0.0)
  tm[0] = f
  tm[1] = up
  tm[2] = normalize(cross(f, up))
  tm[3] = pos
  let bare = wto_spawn_bare_class(className)
  if ticketCost <= 0
    return createEntity("tank+unit_init_params") <| $(init)
      init |> set("unit__className", bare)
      if !empty(missionName)
        init |> set("unit__missionName", missionName)
      init |> set("transform", tm)
      init |> set("team", army)
      init |> set("unit__ownsUnitId", true)
      init |> set("setting__toGround", true)
      init |> set("setting__dontCreateChar", true)
      init |> set("setting__targetAir", true)
      init |> set("setting__targetGnd", false)
      init |> set("setting__targetAAA", false)
      wto_spawn_apply_arm(init, bare)
      wto_spawn_apply_mods(init)
  return createEntity("tank+unit_death_substract_team_tickets+unit_init_params") <| $(init)
    init |> set("unit__className", bare)
    if !empty(missionName)
      init |> set("unit__missionName", missionName)
    init |> set("transform", tm)
    init |> set("team", army)
    init |> set("unit__ownsUnitId", true)
    init |> set("setting__toGround", true)
    init |> set("setting__dontCreateChar", true)
    init |> set("setting__targetAir", true)
    init |> set("setting__targetGnd", false)
    init |> set("setting__targetAAA", false)
    wto_spawn_apply_arm(init, bare)
    wto_spawn_apply_mods(init)
    init |> set("on_death_substract_team_tickets_num", ticketCost)

// Rounds left in the primary and the special (missile) trigger groups of a unit.
def public wto_spawn_ammo(unit : Unit const?) : int
  if unit == null || unit.weap == null
    return 0
  var total = 0
  get_weapons_by_trigger_group(unit.weap.Weapons, WeaponTriggerGroups.TRIGGER_GROUP_PRIMARY) <| $(weapons : array<Weapon const? const> const#)
    for w in weapons
      if w != null && !w.isDummyGun
        let gun = as_gun(w)
        total += gun != null ? max(max(gun.currentBulletSet.bulletsCount, w.countBullets), int(gun.currentLoadedAmmoCount)) : max(0, w.countBullets)
  get_weapons_by_trigger_group(unit.weap.Weapons, WeaponTriggerGroups.TRIGGER_GROUP_SPECIAL_GUN) <| $(weapons : array<Weapon const? const> const#)
    for w in weapons
      if w != null && !w.isDummyGun
        let gun = as_gun(w)
        total += gun != null ? max(max(gun.currentBulletSet.bulletsCount, w.countBullets), int(gun.currentLoadedAmmoCount)) : max(0, w.countBullets)
  return total
