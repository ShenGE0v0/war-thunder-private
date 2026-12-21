// Split air-defence battery AI (multi-vehicle SAM systems: radar FCS + deployed slave launchers).
// Driven strictly by unit BLK metadata (supportPlanes[isSlave=yes]), so it applies generically to
// all current and future split SAM systems without touching traditional single-vehicle SPAAs.
//
// Lifecycle:
//   SEEK_SITE  -> Drive the radar FCS to a flat, sky-clear rear site via wto_nav (never caps or
//                 engages ground targets).
//   DEPLOYING  -> Halt, face the battle area, unfold radar, spawn full launcher complement via
//                 createEntity("tank+unit_init_params"), configure moderate-gameplay gun/rearm
//                 limits, and bind the battery through the engine's native set_sam_site().
//   ACTIVE     -> Hold position (no ground retreat), apply reaction delay and relaunch cooldown
//                 without cutting off mid-course datalink of missiles in flight.
//   DEGRADED   -> If all launchers are destroyed, the FCS stays alive in place without fire.
//                 If the FCS is destroyed, surviving launchers are immediately unbound and set to
//                 dont_aim (silenced in place).
options indenting = 2
options no_global_heap = true
module wto_ai_split_sam_common shared

require ecs
require math
require strings
require DagorMath
require Dacoll
require Mission
require Unit
require IGroundModel
require Weapon
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_terrain_common
require %appGame.wtoai.wto_ai_boundary_common
require %appGame.wtoai.wto_ai_weapon_aim_common

let public WTO_SPLIT_SAM_MAX_BATTERIES = 16
let public WTO_SPLIT_SAM_MAX_LAUNCHERS = 4

let public WTO_SSAM_SEEK_SITE = 0
let public WTO_SSAM_DEPLOYING = 1
let public WTO_SSAM_ACTIVE = 2
let public WTO_SSAM_DEGRADED = 3

[safe_when_uninitialized]
struct public WtoSplitSamBattery
  used : bool = false
  fcsAlive : bool = false
  fcsEid : EntityId = INVALID_ENTITY_ID
  army : int = 0
  state : int = WTO_SSAM_SEEK_SITE
  enteredAt : float = -100.0
  deployReadyAt : float = -100.0
  spawnStartedAt : float = -100.0
  sitePicked : bool = false
  sitePos : float3 = float3(0.0, 0.0, 0.0)
  faceDir : float3 = float3(1.0, 0.0, 0.0)
  slaveClass : string = ""
  desiredLaunchers : int = 0
  deploySec : float = 3.0
  spawned : bool = false
  bound : bool = false
  launcherCount : int = 0
  launcherEids : EntityId[4]
  launcherConfigured : bool[4]
  launcherAlive : bool[4]
  airContactSince : float = -100.0
  lastTotalAmmo : int = -1
  lastLaunchAt : float = -100.0
  attackGroupIdx : int = 0

[safe_when_uninitialized]
struct public WtoSplitSamState
  batteries : WtoSplitSamBattery[16]

def private wto_ssam_reset_battery(var b : WtoSplitSamBattery&)
  b.used = false
  b.fcsAlive = false
  b.fcsEid = INVALID_ENTITY_ID
  b.army = 0
  b.state = WTO_SSAM_SEEK_SITE
  b.enteredAt = -100.0
  b.deployReadyAt = -100.0
  b.spawnStartedAt = -100.0
  b.sitePicked = false
  b.sitePos = float3(0.0, 0.0, 0.0)
  b.faceDir = float3(1.0, 0.0, 0.0)
  b.slaveClass = ""
  b.desiredLaunchers = 0
  b.deploySec = 3.0
  b.spawned = false
  b.bound = false
  b.launcherCount = 0
  for i in range(WTO_SPLIT_SAM_MAX_LAUNCHERS)
    b.launcherEids[i] = INVALID_ENTITY_ID
    b.launcherConfigured[i] = false
    b.launcherAlive[i] = false
  b.airContactSince = -100.0
  b.lastTotalAmmo = -1
  b.lastLaunchAt = -100.0
  b.attackGroupIdx = 0

[never_inline]
def public wto_split_sam_reset(var st : WtoSplitSamState&)
  for i in range(WTO_SPLIT_SAM_MAX_BATTERIES)
    wto_ssam_reset_battery(st.batteries[i])

def public wto_split_sam_is_managed_launcher(st : WtoSplitSamState const&; eid : EntityId) : bool
  if !eid
    return false
  for i in range(WTO_SPLIT_SAM_MAX_BATTERIES)
    assume b = st.batteries[i]
    if !b.used
      continue
    for j in range(b.launcherCount)
      if b.launcherEids[j] == eid
        return true
  return false

def private wto_ssam_find_by_fcs(st : WtoSplitSamState const&; fcsEid : EntityId) : int
  if !fcsEid
    return -1
  for i in range(WTO_SPLIT_SAM_MAX_BATTERIES)
    if st.batteries[i].used && st.batteries[i].fcsEid == fcsEid
      return i
  return -1

def private wto_ssam_acquire(var st : WtoSplitSamState&; fcsEid : EntityId; army : int; now : float;
                             spec : WtoVehicleSpec const&) : int
  let existing = wto_ssam_find_by_fcs(st, fcsEid)
  if existing >= 0
    return existing
  var freeIdx = -1
  for i in range(WTO_SPLIT_SAM_MAX_BATTERIES)
    if !st.batteries[i].used
      freeIdx = i
      break
  if freeIdx < 0
    // Reclaim a dead-FCS slot whose launchers are all dead.
    for i in range(WTO_SPLIT_SAM_MAX_BATTERIES)
      assume b = st.batteries[i]
      if !b.fcsAlive
        var anyAlive = false
        for j in range(b.launcherCount)
          if b.launcherAlive[j]
            anyAlive = true
        if !anyAlive
          freeIdx = i
          break
  if freeIdx < 0
    return -1
  assume b = st.batteries[freeIdx]
  wto_ssam_reset_battery(b)
  b.used = true
  b.fcsAlive = true
  b.fcsEid = fcsEid
  b.army = army
  b.state = WTO_SSAM_SEEK_SITE
  b.enteredAt = now
  b.slaveClass = spec.splitSamSlaveClass
  b.desiredLaunchers = clamp(spec.splitSamSlaveCount, 1, WTO_SPLIT_SAM_MAX_LAUNCHERS)
  b.deploySec = spec.splitSamDeploySec
  // Share one team-level attack counter across split SAMs so multiple friendly batteries do not
  // exceed maxAttackersPerTarget on the same aircraft.
  b.attackGroupIdx = 100 + clamp(army, 0, 4)
  return freeIdx

def private wto_ssam_basis_from_fwd(fwd : float3; pos : float3) : float3x4
  var tm : float3x4
  let f = wto_xz_normalize(fwd, float3(1.0, 0.0, 0.0))
  let up = float3(0.0, 1.0, 0.0)
  let side = normalize(cross(f, up))
  tm[0] = f
  tm[1] = up
  tm[2] = side
  tm[3] = pos
  return tm

// Checks horizontal clearance around the hull and upward clearance for radar / VLS launch.
[never_inline]
def private wto_ssam_spot_sky_score(pt : float3; horizClearM, upClearM : float) : float
  let base = pt + float3(0.0, 2.5, 0.0)
  // Straight up check (critical for vertical launchers).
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

[never_inline]
def private wto_ssam_pick_site(world : WtoWorldSnap const&; st : WtoSplitSamState const&;
                               myIdx : int; army : int; myPos, hullFwd : float3;
                               var outSite, outFace : float3&)
  let anchor = world.teamSpawnValid[army] ? world.teamSpawnCenter[army] : myPos
  let toBattle = wto_xz_normalize(world.battleCenter - anchor, hullFwd)
  outFace = toBattle
  outSite = myPos

  let minR = WTO_AI_SPLIT_SAM_SITE_MIN_M
  let maxR = max(minR + 20.0, WTO_AI_SPLIT_SAM_SITE_MAX_M)
  let midR = (minR + maxR) * 0.5

  var bestScore = -1.0e9
  var found = false
  // Sample 12 angles across 3 radii around the friendly spawn; favor rear / flank-rear sectors
  // rather than pushing toward the frontline capture zones.
  for ri in range(3)
    let rad = ri == 0 ? minR : (ri == 1 ? midR : maxR)
    for ai in range(12)
      let ang = (float(ai) / 12.0) * (2.0 * WTO_PI) + float(myIdx) * 0.52
      let dir = float3(cos(ang), 0.0, sin(ang))
      var cand = float3(anchor.x + dir.x * rad, anchor.y, anchor.z + dir.z * rad)
      if !wto_terrain_point_valid(army, cand)
        continue
      // Stay well clear of capture zones.
      var capMinSq = 1.0e12
      for c in range(world.capCount)
        let dSq = wto_xz_dist_sq(cand, world.caps[c].center)
        if dSq < capMinSq
          capMinSq = dSq
      if world.capCount > 0 && capMinSq < 160.0 * 160.0
        continue
      // Keep distance from other friendly split SAM batteries.
      var tooCloseBat = false
      for bi in range(WTO_SPLIT_SAM_MAX_BATTERIES)
        if bi == myIdx || !st.batteries[bi].used || st.batteries[bi].army != army || !st.batteries[bi].sitePicked
          continue
        if wto_xz_dist_sq(cand, st.batteries[bi].sitePos) < 85.0 * 85.0
          tooCloseBat = true
          break
      if tooCloseBat
        continue
      let skyScore = wto_ssam_spot_sky_score(cand, 10.0, 20.0)
      if skyScore < 0.0
        continue
      // Prefer sectors slightly behind or beside spawn (dot <= 0.35 with toBattle) and shorter drive.
      let fwdAlign = dot(dir, toBattle)
      let rearBonus = fwdAlign <= 0.35 ? (1.2 - max(0.0, fwdAlign)) * 4.0 : -fwdAlign * 4.0
      let drivePen = sqrt(wto_xz_dist_sq(myPos, cand)) * 0.008
      let capBonus = world.capCount > 0 ? min(sqrt(capMinSq), 600.0) * 0.004 : 0.0
      let score = skyScore * 2.0 + rearBonus + capBonus - drivePen
      if score > bestScore
        bestScore = score
        outSite = cand
        found = true

  if !found
    // Compact-map fallback: search a closer ring around the current spawn position.
    for ai in range(12)
      let ang = (float(ai) / 12.0) * (2.0 * WTO_PI)
      var cand = float3(myPos.x + cos(ang) * 45.0, myPos.y, myPos.z + sin(ang) * 45.0)
      if !wto_terrain_point_valid(army, cand)
        continue
      if wto_ssam_spot_sky_score(cand, 8.0, 20.0) >= 0.0
        outSite = cand
        break

[never_inline]
def private wto_ssam_pick_launcher_spot(world : WtoWorldSnap const&; army : int; fcsPos, faceDir : float3;
                                        placed : float3[4]; placedCount : int; slotSeed : int;
                                        var outPos : float3&) : bool
  let rMin = WTO_AI_SPLIT_SAM_LAUNCHER_MIN_M
  let rMax = max(rMin + 4.0, WTO_AI_SPLIT_SAM_LAUNCHER_MAX_M)
  let rMid = (rMin + rMax) * 0.5
  let side = float3(-faceDir.z, 0.0, faceDir.x)
  let preferSide = (slotSeed % 2 == 0) ? 1.0 : -1.0

  var bestScore = -1.0e9
  var found = false
  for ri in range(3)
    let rad = ri == 0 ? rMid : (ri == 1 ? rMin : rMax)
    for ai in range(16)
      let ang = (float(ai) / 16.0) * (2.0 * WTO_PI)
      let dir = float3(cos(ang), 0.0, sin(ang))
      var cand = float3(fcsPos.x + dir.x * rad, fcsPos.y, fcsPos.z + dir.z * rad)
      if !wto_terrain_point_valid(army, cand)
        continue
      if abs(cand.y - fcsPos.y) > 4.5
        continue
      // Confirm flat ground under the launcher so VLS / outriggers sit cleanly.
      var drop = 12.0
      var norm = float3(0.0, 1.0, 0.0)
      if !tracedown_normalized(float3(cand.x, cand.y + 4.0, cand.z), drop, norm, ETF_LMESH | ETF_HEIGHTMAP | ETF_STRUCTURES | ETF_FRT) || norm.y < 0.88
        continue
      // Separation from previously placed launchers.
      var conflict = false
      for p in range(placedCount)
        if wto_xz_dist_sq(cand, placed[p]) < 12.0 * 12.0
          conflict = true
          break
      if conflict
        continue
      // Separation from live ground units in the world snapshot.
      for ui in range(world.unitCount)
        if world.units[ui].isAlive && !world.units[ui].isAir
          if wto_xz_dist_sq(cand, world.units[ui].pos) < 10.0 * 10.0
            conflict = true
            break
      if conflict
        continue
      let skyScore = wto_ssam_spot_sky_score(cand, 7.5, 40.0)
      if skyScore < 0.0
        continue
      // Prefer placing launchers flanking/slightly behind the radar vehicle.
      let sideAlign = dot(dir, side) * preferSide
      let backBias = -dot(dir, faceDir)
      let score = skyScore * 2.0 + sideAlign * 1.6 + backBias * 0.8 + norm.y * 2.0
      if score > bestScore
        bestScore = score
        outPos = cand
        found = true

  if !found
    // Relaxed fallback: skip the strict 40 m vertical check if under canopy/tight map.
    for ai in range(16)
      let ang = (float(ai) / 16.0) * (2.0 * WTO_PI)
      var cand = float3(fcsPos.x + cos(ang) * rMin, fcsPos.y, fcsPos.z + sin(ang) * rMin)
      if !wto_terrain_point_valid(army, cand) || abs(cand.y - fcsPos.y) > 5.0
        continue
      var conflict = false
      for p in range(placedCount)
        if wto_xz_dist_sq(cand, placed[p]) < 10.0 * 10.0
          conflict = true
          break
      if !conflict
        outPos = cand
        return true
  return found

[never_inline]
def private wto_ssam_spawn_launchers(world : WtoWorldSnap const&; now : float; fcsPos : float3;
                                     var bat : WtoSplitSamBattery&)
  var placed : float3[4]
  for i in range(4)
    placed[i] = float3(0.0, 0.0, 0.0)
  var placedCount = 0
  bat.launcherCount = 0
  bat.spawned = true
  bat.spawnStartedAt = now
  if empty(bat.slaveClass)
    return
  for i in range(bat.desiredLaunchers)
    var spot = fcsPos
    if !wto_ssam_pick_launcher_spot(world, bat.army, fcsPos, bat.faceDir, placed, placedCount, i, spot)
      continue
    let tm = wto_ssam_basis_from_fwd(bat.faceDir, spot)
    let lEid = createEntity("tank+unit_init_params") <| $(init)
      init |> set("unit__className", bat.slaveClass)
      init |> set("transform", tm)
      init |> set("team", bat.army)
      init |> set("unit__ownsUnitId", true)
      init |> set("setting__toGround", true)
      init |> set("setting__dontCreateChar", true)
    if !!lEid
      let idx = bat.launcherCount
      bat.launcherEids[idx] = lEid
      bat.launcherConfigured[idx] = false
      bat.launcherAlive[idx] = true
      bat.launcherCount++
      placed[placedCount++] = spot

[never_inline]
def private wto_ssam_configure_launcher(var unit : Unit?; bat : WtoSplitSamBattery const&) : bool
  var gm = as_gm(unit)
  if unit == null || gm == null
    return false
  *gm |> set_check_visibility_target(true)
  *gm |> set_ignore_stop_for_fire(true)
  gm.mayTargetAAA = false
  gm.maxNumAttackersPerTargetGroupIdx = bat.attackGroupIdx
  gm.maxNumAttackersPerTarget = WTO_AI_SPLIT_SAM_MAX_ATTACKERS
  if bat.attackGroupIdx >= 0 && WTO_AI_SPLIT_SAM_MAX_ATTACKERS > 0
    register_attack_counter(bat.attackGroupIdx)
  let maxR = WTO_AI_SPLIT_SAM_MAX_RANGE_M
  *gm |> set_gun_properties_from_mission(int(WeaponTriggerGroups.TRIGGER_GROUP_PRIMARY), false, maxR, -1.0, maxR, -1.0, -1.0)
  *gm |> set_gun_properties_from_mission(int(WeaponTriggerGroups.TRIGGER_GROUP_SPECIAL_GUN), false, maxR, -1.0, maxR, -1.0, -1.0)
  gm.rearmOnField.rearmTime = WTO_AI_SPLIT_SAM_REARM_SEC
  gm.rearmOnField.isRearmAllowedByMission = true
  if gm.moveSys != null
    gm.moveSys.inactive = true
  set_unit_attack_type(unit, "dont_aim")
  return true

[never_inline]
def private wto_ssam_bind_site(var fcsUnit : Unit?; now : float; var bat : WtoSplitSamBattery&) : bool
  var configuredCount = 0
  for i in range(bat.launcherCount)
    if bat.launcherConfigured[i]
      configuredCount++
      continue
    var lu = get_unit_by_eid(bat.launcherEids[i])
    if lu != null && wto_ssam_configure_launcher(lu, bat)
      bat.launcherConfigured[i] = true
      configuredCount++
  let timedOut = (now - bat.spawnStartedAt) >= 6.0
  if configuredCount < bat.launcherCount && !timedOut
    return false
  if configuredCount == 0
    return timedOut
  var fcsGm = as_gm(fcsUnit)
  if fcsGm != null
    fcsGm.useSearchRadar = true
    *fcsGm |> set_check_visibility_target(true)
    *fcsGm |> set_ignore_stop_for_fire(true)
    if fcsGm.moveSys != null
      fcsGm.moveSys.inactive = true
  *fcsUnit |> changeSensorPowerModeByCond(false)
  set_unit_attack_type(fcsUnit, "attack_target")
  using() <| $(var launchers : EidList)
    for i in range(bat.launcherCount)
      if bat.launcherConfigured[i] && !!bat.launcherEids[i]
        launchers |> push(bat.launcherEids[i])
    using() <| $(var trackers : EidList)
      trackers |> push(bat.fcsEid)
      using() <| $(var detectors : EidList)
        detectors |> push(bat.fcsEid)
        set_sam_site(launchers, trackers, detectors,
          WTO_AI_SPLIT_SAM_MISSILE_CHANNELS, WTO_AI_SPLIT_SAM_TARGET_CHANNELS, false)
  bat.bound = true
  if WTO_AI_DIAG_TELEMETRY
    print("WTO_AI|SPLIT_SAM_DEPLOY|t={now}|fcs={uint(bat.fcsEid)}|army={bat.army}|slave={bat.slaveClass}|launchers={configuredCount}\n")
  return true

def private wto_ssam_launcher_ammo(unit : Unit const?) : int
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

[never_inline]
def private wto_ssam_unbind_and_silence(var bat : WtoSplitSamBattery&)
  using() <| $(var launchers : EidList)
    for i in range(bat.launcherCount)
      let lEid = bat.launcherEids[i]
      if !lEid
        continue
      launchers |> push(lEid)
      var lu = get_unit_by_eid(lEid)
      if lu != null
        set_unit_attack_type(lu, "dont_aim")
        *lu |> changeSensorPowerModeByCond(true)
        var gm = as_gm(lu)
        if gm != null
          gm.useSearchRadar = false
    if length(launchers) > 0
      using() <| $(var emptyTrackers : EidList)
        using() <| $(var emptyDetectors : EidList)
          set_sam_site(launchers, emptyTrackers, emptyDetectors, 0, 0, true)
  bat.bound = false

[never_inline]
def public wto_split_sam_on_unit_dead(eid : EntityId; var st : WtoSplitSamState&)
  if !eid
    return
  for i in range(WTO_SPLIT_SAM_MAX_BATTERIES)
    assume b = st.batteries[i]
    if !b.used
      continue
    if b.fcsEid == eid
      b.fcsAlive = false
      b.state = WTO_SSAM_DEGRADED
      wto_ssam_unbind_and_silence(b)
      if WTO_AI_DIAG_TELEMETRY
        print("WTO_AI|SPLIT_SAM_FCS_DEAD|fcs={uint(eid)}|launchers_silenced={b.launcherCount}\n")
      return
    for j in range(b.launcherCount)
      if b.launcherEids[j] == eid
        b.launcherAlive[j] = false
        return

[never_inline]
def private wto_ssam_tick_active(world : WtoWorldSnap const&; var fcsUnit : Unit?; now : float;
                                 var bat : WtoSplitSamBattery&)
  var aliveCount = 0
  var totalAmmo = 0
  for i in range(bat.launcherCount)
    if !bat.launcherConfigured[i] || !bat.launcherAlive[i]
      continue
    let lu = get_unit_by_eid(bat.launcherEids[i])
    if lu == null || !lu.isAlive
      bat.launcherAlive[i] = false
      continue
    aliveCount++
    totalAmmo += wto_ssam_launcher_ammo(lu)

  if aliveCount == 0
    // All launchers destroyed: keep the radar FCS alive in place with no firepower.
    bat.state = WTO_SSAM_DEGRADED
    bat.bound = false
    set_unit_attack_type(fcsUnit, "dont_aim")
    if WTO_AI_DIAG_TELEMETRY
      print("WTO_AI|SPLIT_SAM_DEPLETED|t={now}|fcs={uint(bat.fcsEid)}\n")
    return

  if bat.lastTotalAmmo >= 0 && totalAmmo < bat.lastTotalAmmo
    bat.lastLaunchAt = now
  bat.lastTotalAmmo = totalAmmo

  // Check whether any alive enemy aircraft/helicopter/drone is within our moderate engagement range.
  let maxRangeSq = WTO_AI_SPLIT_SAM_MAX_RANGE_M * WTO_AI_SPLIT_SAM_MAX_RANGE_M
  var airInRange = false
  for ui in range(world.unitCount)
    assume u = world.units[ui]
    if u.isAlive && u.isAir && u.army != bat.army
      if length_sq(u.pos - fcsUnit.pos) <= maxRangeSq
        airInRange = true
        break

  if airInRange
    if bat.airContactSince < 0.0
      bat.airContactSince = now
  else
    bat.airContactSince = -100.0

  let reacted = airInRange && (now - bat.airContactSince) >= WTO_AI_SPLIT_SAM_REACTION_SEC
  let cooled = (now - bat.lastLaunchAt) >= WTO_AI_SPLIT_SAM_RELAUNCH_CD_SEC
  let allowNewShot = reacted && cooled

  for i in range(bat.launcherCount)
    if !bat.launcherConfigured[i] || !bat.launcherAlive[i]
      continue
    var lu = get_unit_by_eid(bat.launcherEids[i])
    if lu == null || !lu.isAlive
      continue
    let gm = as_gm(lu)
    let guiding = gm != null && gm.hasMissilesInFlight
    // Never switch a launcher with a missile in flight to dont_aim (preserves mid-course datalink).
    set_unit_attack_type(lu, (allowNewShot || guiding) ? "attack_target" : "dont_aim")

// Main per-tactics-tick entry for a split SAM radar FCS bot. Returns true when handled.
[never_inline]
def public wto_split_sam_tick(world : WtoWorldSnap const&; var unit : Unit?; now : float;
                              slotIndex : int; var slot : WtoBotSlot&; var st : WtoSplitSamState&) : bool
  if !WTO_AI_SPLIT_SAM_ENABLED || !slot.spec.isSplitSam || unit == null
    return false
  let bIdx = wto_ssam_acquire(st, slot.eid, slot.army, now, slot.spec)
  if bIdx < 0
    return false
  assume bat = st.batteries[bIdx]
  bat.fcsAlive = true
  wto_release_weapon_aim(slotIndex, slot)
  slot.tactics.faceFromThreat = false
  slot.order.valid = false

  if bat.state == WTO_SSAM_SEEK_SITE
    var gm = as_gm(unit)
    if gm != null
      gm.useSearchRadar = false
    *unit |> changeSensorPowerModeByCond(true)
    set_unit_attack_type(unit, "dont_aim")
    if !bat.sitePicked
      wto_ssam_pick_site(world, st, bIdx, slot.army, unit.pos, unit.unitTm[0], bat.sitePos, bat.faceDir)
      bat.sitePicked = true
      if WTO_AI_DIAG_TELEMETRY
        let d = sqrt(wto_xz_dist_sq(unit.pos, bat.sitePos))
        print("WTO_AI|SPLIT_SAM_SITE|t={now}|fcs={uint(slot.eid)}|army={slot.army}|dist={d}|slave={bat.slaveClass}|cnt={bat.desiredLaunchers}\n")
    let distSq = wto_xz_dist_sq(unit.pos, bat.sitePos)
    let timedOut = (now - bat.enteredAt) >= WTO_AI_SPLIT_SAM_TRAVEL_TIMEOUT_SEC
    if distSq <= 14.0 * 14.0 || timedOut
      bat.state = WTO_SSAM_DEPLOYING
      bat.enteredAt = now
      bat.deployReadyAt = now + bat.deploySec
      bat.sitePos = unit.pos
      slot.tactics.state = WTO_STATE_MARCH
      slot.tactics.moveGoal = unit.pos
      slot.tactics.desiredSpeedMps = 0.0
      slot.tactics.faceThreatDir = bat.faceDir
    else
      slot.tactics.state = WTO_STATE_MARCH
      slot.tactics.moveGoal = bat.sitePos
      slot.tactics.desiredSpeedMps = slot.spec.vMaxFwd * 0.85
      slot.tactics.faceThreatDir = bat.faceDir
    return true

  // Deployed / deploying / degraded: pure stationary site, never retreats or moves.
  slot.tactics.state = WTO_STATE_MARCH
  slot.tactics.moveGoal = unit.pos
  slot.tactics.desiredSpeedMps = 0.0
  slot.tactics.faceThreatDir = bat.faceDir

  if bat.state == WTO_SSAM_DEPLOYING
    let speedSq = length_sq(unit.vel)
    let halted = speedSq <= 0.36 || (now - bat.enteredAt) >= 2.5
    if halted
      // Unfold and power on the search radar as soon as the FCS stops at the site.
      var gm = as_gm(unit)
      if gm != null
        gm.useSearchRadar = true
      *unit |> changeSensorPowerModeByCond(false)
    if !bat.spawned
      set_unit_attack_type(unit, "dont_aim")
      if halted && now >= bat.deployReadyAt
        wto_ssam_spawn_launchers(world, now, unit.pos, bat)
      return true
    if !bat.bound
      if wto_ssam_bind_site(unit, now, bat)
        bat.state = bat.bound ? WTO_SSAM_ACTIVE : WTO_SSAM_DEGRADED
        bat.enteredAt = now
    return true

  if bat.state == WTO_SSAM_ACTIVE
    var gm = as_gm(unit)
    if gm != null
      gm.useSearchRadar = true
    *unit |> changeSensorPowerModeByCond(false)
    wto_ssam_tick_active(world, unit, now, bat)
    return true

  // WTO_SSAM_DEGRADED: stay alive in place with no weapons.
  set_unit_attack_type(unit, "dont_aim")
  return true

def public wto_split_sam_wants_parked(st : WtoSplitSamState const&; fcsEid : EntityId) : bool
  let idx = wto_ssam_find_by_fcs(st, fcsEid)
  return idx >= 0 && st.batteries[idx].state != WTO_SSAM_SEEK_SITE
