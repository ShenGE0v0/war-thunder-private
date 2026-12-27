// Split air-defence battery AI (multi-vehicle SAM systems: radar FCS + deployed slave launchers).
// Driven strictly by unit BLK metadata (supportPlanes[isSlave=yes]), so it applies generically to
// all current and future split SAM systems without touching traditional single-vehicle SPAAs.
//
// Two ways a battery comes to be:
//   - a bot drives the radar vehicle (SEEK_SITE below). Its launchers then only fire while a
//     radiating tracker is bound to them, and a player-slot radar vehicle cannot radiate, so such
//     a battery stays silent;
//   - wto_split_sam_deploy_site(): the ground AI creates the radar vehicle as mission AI on a
//     probed post (wto_ai_air_defence_common), launchers are spawned beside it and the battery is
//     bound at once. Mission AI runs its sensors and fire control, so this battery engages.
//
// Lifecycle:
//   SEEK_SITE  -> Drive the radar FCS to a flat, sky-clear rear site via wto_nav (never caps or
//                 engages ground targets), keeping search radar enabled from spawn so AI radar
//                 FSMs never enter the irreversible antennaParking soft-lock.
//   DEPLOYING  -> Halt, face the battle area, keep radar enabled, spawn full launcher complement
//                 via createEntity("tank+unit_init_params"), configure moderate-gameplay gun/rearm
//                 limits, and bind the battery through the engine's native set_sam_site().
//   ACTIVE     -> Hold position (no ground retreat). Launchers stay fire_at_will so the stock
//                 air-target fire control can also engage incoming missiles and bombs
//                 (targetMsl/targetPriority); never cut off mid-course datalink of missiles.
//   DEGRADED   -> If all launchers are destroyed, the FCS stays alive in place without fire.
//                 If the FCS is destroyed, surviving launchers are immediately unbound and set to
//                 dont_aim (silenced in place).
options indenting = 2
options no_global_heap = true
module wto_ai_split_sam_common shared

require ecs
require app
require math
require strings
require DagorMath
require DagorDataBlock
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
require %appGame.wtoai.wto_ai_spawn_common

let public WTO_SPLIT_SAM_MAX_BATTERIES = 16
let public WTO_SPLIT_SAM_MAX_LAUNCHERS = 4
let private WTO_SPLIT_SAM_DIAG_INTERVAL_SEC = 2.0

let public WTO_SSAM_SEEK_SITE = 0
let public WTO_SSAM_DEPLOYING = 1
let public WTO_SSAM_ACTIVE = 2
let public WTO_SSAM_DEGRADED = 3

[safe_when_uninitialized]
struct public WtoSplitSamBattery
  used : bool = false
  fcsAlive : bool = false
  // The radar vehicle: a bot's, or the mission AI of a deployed site.
  fcsEid : EntityId = INVALID_ENTITY_ID
  fcsTagSeq : int = 0
  // True for a battery created by wto_split_sam_deploy_site (ticked by wto_split_sam_tick_sites).
  site : bool = false
  army : int = 0
  state : int = WTO_SSAM_SEEK_SITE
  enteredAt : float = -100.0
  haltedSince : float = -100.0
  deployReadyAt : float = -100.0
  spawnStartedAt : float = -100.0
  sitePicked : bool = false
  sitePos : float3 = float3(0.0, 0.0, 0.0)
  faceDir : float3 = float3(1.0, 0.0, 0.0)
  desiredLaunchers : int = 0
  deploySec : float = 3.0
  spawned : bool = false
  bound : bool = false
  launcherCount : int = 0
  launcherEids : EntityId[4]
  launcherTagSeq : int[4]
  launcherConfigured : bool[4]
  launcherAlive : bool[4]
  airContactSince : float = -100.0
  lastTotalAmmo : int = -1
  lastLaunchAt : float = -100.0
  attackGroupIdx : int = 0
  diagNextAt : float = -100.0

[safe_when_uninitialized]
struct public WtoSplitSamState
  nextTagSeq : int = 0
  batteries : WtoSplitSamBattery[16]

def private wto_ssam_reset_battery(var b : WtoSplitSamBattery&)
  b.used = false
  b.fcsAlive = false
  b.fcsEid = INVALID_ENTITY_ID
  b.fcsTagSeq = 0
  b.site = false
  b.army = 0
  b.state = WTO_SSAM_SEEK_SITE
  b.enteredAt = -100.0
  b.haltedSince = -100.0
  b.deployReadyAt = -100.0
  b.spawnStartedAt = -100.0
  b.sitePicked = false
  b.sitePos = float3(0.0, 0.0, 0.0)
  b.faceDir = float3(1.0, 0.0, 0.0)
  b.desiredLaunchers = 0
  b.deploySec = 3.0
  b.spawned = false
  b.bound = false
  b.launcherCount = 0
  for i in range(WTO_SPLIT_SAM_MAX_LAUNCHERS)
    b.launcherEids[i] = INVALID_ENTITY_ID
    b.launcherTagSeq[i] = 0
    b.launcherConfigured[i] = false
    b.launcherAlive[i] = false
  b.airContactSince = -100.0
  b.lastTotalAmmo = -1
  b.lastLaunchAt = -100.0
  b.attackGroupIdx = 0
  b.diagNextAt = -100.0

[never_inline]
def public wto_split_sam_reset(var st : WtoSplitSamState&)
  for i in range(WTO_SPLIT_SAM_MAX_BATTERIES)
    wto_ssam_reset_battery(st.batteries[i])

// True for a unit this module created: a launcher, or the radar vehicle of a deployed site. Such
// units are mission AI and never enter the bot pipeline. A bot's radar vehicle is not managed.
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
    if b.site && b.fcsEid == eid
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
  b.desiredLaunchers = clamp(spec.splitSamSlaveCount, 1, WTO_SPLIT_SAM_MAX_LAUNCHERS)
  b.deploySec = spec.splitSamDeploySec
  // Share one team-level attack counter across split SAMs so multiple friendly batteries do not
  // exceed maxAttackersPerTarget on the same aircraft.
  b.attackGroupIdx = 100 + clamp(army, 0, 4)
  return freeIdx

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
      let skyScore = wto_spawn_sky_score(cand, 10.0, 20.0)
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
      if wto_spawn_sky_score(cand, 8.0, 20.0) >= 0.0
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
      let skyScore = wto_spawn_sky_score(cand, 7.5, 40.0)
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

def private wto_ssam_with_slave_class(fcsClassName : string; blk : block<(slaveClass : string) : void>)
  let bare = starts_with(fcsClassName, "tankModels/") ? slice(fcsClassName, 11) : fcsClassName
  if empty(bare)
    invoke(blk, "")
    return
  var resolved = false
  datablock_load_cached("gameData/units/tankModels/{bare}.blk", DataBlockReadFlag.ROBUST) <| $(mBlk)
    let supportBlk = mBlk |> datablock_get_block_by_name("supportPlanes")
    if supportBlk != null
      datablock_for_each_block(*supportBlk, "plane") <| $(planeBlk)
        if resolved || !datablock_getBool(planeBlk, "isSlave", false)
          return
        let cls = datablock_getStr(planeBlk, "class", "")
        if starts_with(cls, "tankModels/")
          let slaveBare = slice(cls, 11)
          if !empty(slaveBare)
            resolved = true
            invoke(blk, slaveBare)
  if !resolved
    invoke(blk, "")

[never_inline]
def private wto_ssam_spawn_launchers(world : WtoWorldSnap const&; now : float; fcsPos : float3;
                                     fcsClassName : string; var bat : WtoSplitSamBattery&;
                                     var tagCounter : int&)
  var placed : float3[4]
  for i in range(4)
    placed[i] = float3(0.0, 0.0, 0.0)
  var placedCount = 0
  bat.launcherCount = 0
  bat.spawned = true
  bat.spawnStartedAt = now
  wto_ssam_with_slave_class(fcsClassName) <| $(slaveClass)
    if WTO_AI_DIAG_TELEMETRY
      print("WTO_AI|SPLIT_SAM_SPAWN_BEGIN|t={now}|fcs={uint(bat.fcsEid)}|army={bat.army}|slave={slaveClass}|desired={bat.desiredLaunchers}\n")
    if empty(slaveClass)
      if WTO_AI_DIAG_TELEMETRY
        print("WTO_AI|SPLIT_SAM_SPAWN_SKIP|t={now}|fcs={uint(bat.fcsEid)}|army={bat.army}|reason=empty_slave|desired={bat.desiredLaunchers}\n")
      return
    for i in range(bat.desiredLaunchers)
      var spot = fcsPos
      if !wto_ssam_pick_launcher_spot(world, bat.army, fcsPos, bat.faceDir, placed, placedCount, i, spot)
        if WTO_AI_DIAG_TELEMETRY
          print("WTO_AI|SPLIT_SAM_SPAWN_SPOT_SKIP|t={now}|fcs={uint(bat.fcsEid)}|army={bat.army}|idx={i}\n")
        continue
      tagCounter++
      let lSeq = tagCounter
      let lEid = wto_spawn_unit(slaveClass, bat.army, spot, bat.faceDir, 0, "wto_aa_{bat.army}_l_{lSeq}")
      if !!lEid
        let idx = bat.launcherCount
        bat.launcherEids[idx] = lEid
        bat.launcherTagSeq[idx] = lSeq
        bat.launcherConfigured[idx] = false
        bat.launcherAlive[idx] = true
        bat.launcherCount++
        placed[placedCount++] = spot
        if WTO_AI_DIAG_TELEMETRY
          print("WTO_AI|SPLIT_SAM_SPAWN_UNIT|t={now}|fcs={uint(bat.fcsEid)}|idx={idx}|eid={uint(lEid)}|name=wto_aa_{bat.army}_l_{lSeq}|x={spot.x}|y={spot.y}|z={spot.z}\n")
      elif WTO_AI_DIAG_TELEMETRY
        print("WTO_AI|SPLIT_SAM_SPAWN_FAIL|t={now}|fcs={uint(bat.fcsEid)}|army={bat.army}|idx={i}|slave={slaveClass}|reason=create_failed\n")
  if WTO_AI_DIAG_TELEMETRY
    print("WTO_AI|SPLIT_SAM_SPAWN_DONE|t={now}|fcs={uint(bat.fcsEid)}|army={bat.army}|created={bat.launcherCount}|desired={bat.desiredLaunchers}\n")

[never_inline]
def private wto_ssam_configure_launcher(var unit : Unit?; bat : WtoSplitSamBattery const&) : bool
  var gm = as_gm(unit)
  if unit == null || gm == null
    return false
  // Bypass the per-tick radar detection bitmask gate in findBestAirTargetB_filter (which rejects
  // valid air targets across doppler-notch, clutter, and 1 s sweep gaps). Live FCS radar presence
  // is still enforced by SamSiteData::getBestSignalStrength in check_sam_channels and by
  // wto_split_sam_on_unit_dead silencing all launchers if the FCS is destroyed.
  *gm |> set_check_visibility_target(false)
  *gm |> set_ignore_stop_for_fire(true)
  gm.mayTargetAAA = false
  // Match stock sam_site_sampt / sam_site_buk_m3 / sam_site_s300 (sam_site__max_attackers_per_target = 0):
  // setting maxNumAttackersPerTarget > 0 triggers a conservative target-rejection fallback in
  // findBestAirTargetB_filter whenever UnitManager::maxUnits mismatches the attack-counter table.
  // Fire rate is governed by set_sam_site channel limits and native weapon reload.
  gm.maxNumAttackersPerTargetGroupIdx = -1
  gm.maxNumAttackersPerTarget = 0
  let maxR = WTO_AI_SPLIT_SAM_MAX_RANGE_M
  let minR = 400.0
  *gm |> set_gun_properties_from_mission(int(WeaponTriggerGroups.TRIGGER_GROUP_PRIMARY), false, maxR, minR, maxR, -1.0, -1.0)
  *gm |> set_gun_properties_from_mission(int(WeaponTriggerGroups.TRIGGER_GROUP_SPECIAL_GUN), false, maxR, minR, maxR, -1.0, -1.0)
  gm.rearmOnField.rearmTime = WTO_AI_SPLIT_SAM_REARM_SEC
  gm.rearmOnField.isRearmAllowedByMission = true
  if gm.moveSys != null
    gm.moveSys.inactive = true
  set_unit_attack_type(unit, "dont_aim")
  return true

// Keeps a split SAM FCS radar powered ON once stationary.
// GroundModel::set_search_radar_enabled(true) checks URF_LOCAL_CONTROL (unit+0x58 & 0x04), which
// is 0 on LocalMP player-slot bots (ROLE_REMOTELY_CONTROLLED_AUTHORITY = 0x02), so it only sets
// gm.useSearchRadar = true without touching SensorArray. Calling changeSensorPowerModeByCond(false)
// has no bit-4 gate: it invokes SensorArray::changePowerModeByCond -> setPowerMode(1) + network
// notify (which checks URF_AUTHORITY = 0x02) and starts RadarDeployController unfolding the dish.
// Never call changeSensorPowerModeByCond(true) (power OFF): split SAM AI radar BLKs transition
// search -> antennaParking on event:"disable" and ignore event:"enable" until command:"switch".
def private wto_ssam_enable_fcs_radar(var unit : Unit?)
  if unit == null
    return
  var gm = as_gm(unit)
  if gm != null
    *gm |> set_search_radar_enabled(true)
  *unit |> changeSensorPowerModeByCond(false)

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
  if WTO_AI_DIAG_TELEMETRY && now >= bat.diagNextAt
    bat.diagNextAt = now + WTO_SPLIT_SAM_DIAG_INTERVAL_SEC
    if timedOut && configuredCount == 0
      print("WTO_AI|SPLIT_SAM_BIND_FAIL|t={now}|fcs={uint(bat.fcsEid)}|army={bat.army}|launcherCount={bat.launcherCount}|configured=0|timedOut=1\n")
    else
      print("WTO_AI|SPLIT_SAM_BIND_WAIT|t={now}|fcs={uint(bat.fcsEid)}|army={bat.army}|launcherCount={bat.launcherCount}|configured={configuredCount}|timedOut={timedOut ? 1 : 0}\n")
  if configuredCount < bat.launcherCount && !timedOut
    return false
  if configuredCount == 0
    return timedOut
  var fcsGm = as_gm(fcsUnit)
  if fcsGm != null
    *fcsGm |> set_check_visibility_target(false)
    *fcsGm |> set_ignore_stop_for_fire(true)
    if fcsGm.moveSys != null
      fcsGm.moveSys.inactive = true
  wto_ssam_enable_fcs_radar(fcsUnit)
  set_unit_attack_type(fcsUnit, "fire_at_will")
  using() <| $(var launchers : EidList)
    for i in range(bat.launcherCount)
      if bat.launcherConfigured[i] && !!bat.launcherEids[i]
        launchers |> push(bat.launcherEids[i])
    using() <| $(var trackers : EidList)
      trackers |> push(bat.fcsEid)
      // Combined FCS radars must only be in trackers, not detectors (matching stock
      // sam_site_sampt/sam_site_buk_m3): SamSiteData::canUseSearchRadar forces a tracker's
      // search radar OFF whenever any alive unit exists in detectors.
      using() <| $(var detectors : EidList)
        set_sam_site(launchers, trackers, detectors,
          WTO_AI_SPLIT_SAM_MISSILE_CHANNELS, WTO_AI_SPLIT_SAM_TARGET_CHANNELS, false)
  bat.bound = true
  if WTO_AI_DIAG_TELEMETRY
    print("WTO_AI|SPLIT_SAM_DEPLOY|t={now}|fcs={uint(bat.fcsEid)}|army={bat.army}|launchers={configuredCount}|launcherCount={bat.launcherCount}|tracker={uint(bat.fcsEid)}|missileChannels={WTO_AI_SPLIT_SAM_MISSILE_CHANNELS}|targetChannels={WTO_AI_SPLIT_SAM_TARGET_CHANNELS}\n")
  return true

def private wto_ssam_launcher_ammo(unit : Unit const?) : int
  return wto_spawn_ammo(unit)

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
        var gm = as_gm(lu)
        if gm != null
          *gm |> set_search_radar_enabled(false)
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
  var nearestAirDistSq = 1.0e12
  for ui in range(world.unitCount)
    assume u = world.units[ui]
    if u.isAlive && u.isAir && u.army != bat.army
      let dSq = length_sq(u.pos - fcsUnit.pos)
      if dSq < nearestAirDistSq
        nearestAirDistSq = dSq
      if dSq <= maxRangeSq
        airInRange = true

  if airInRange
    if bat.airContactSince < 0.0
      bat.airContactSince = now
  else
    bat.airContactSince = -100.0

  // These two stay diagnostic only: launchers must not be held at dont_aim waiting for a
  // script-visible aircraft, or incoming missiles/bombs (which are not Units in world.units)
  // can never be engaged by the stock fire control.
  let reacted = airInRange && (now - bat.airContactSince) >= WTO_AI_SPLIT_SAM_REACTION_SEC
  let cooled = (now - bat.lastLaunchAt) >= WTO_AI_SPLIT_SAM_RELAUNCH_CD_SEC
  let allowNewShot = true

  if WTO_AI_DIAG_TELEMETRY && now >= bat.diagNextAt
    bat.diagNextAt = now + WTO_SPLIT_SAM_DIAG_INTERVAL_SEC
    var guidingCount = 0
    for i in range(bat.launcherCount)
      if bat.launcherConfigured[i] && bat.launcherAlive[i]
        let dlu = get_unit_by_eid(bat.launcherEids[i])
        if dlu != null
          let dgm = as_gm(dlu)
          if dgm != null && dgm.hasMissilesInFlight
            guidingCount++
    let fcsGm = as_gm(fcsUnit)
    let radarOn = fcsGm != null && fcsGm.useSearchRadar
    let airDist = nearestAirDistSq < 1.0e11 ? sqrt(nearestAirDistSq) : -1.0
    print("WTO_AI|SPLIT_SAM_ACTIVE|t={now}|fcs={uint(bat.fcsEid)}|army={bat.army}|alive={aliveCount}|ammo={totalAmmo}|air={airInRange ? 1 : 0}|airDist={airDist}|reacted={reacted ? 1 : 0}|cooled={cooled ? 1 : 0}|allow={allowNewShot ? 1 : 0}|guiding={guidingCount}|radar={radarOn ? 1 : 0}|site={bat.site ? 1 : 0}\n")

  for i in range(bat.launcherCount)
    if !bat.launcherConfigured[i] || !bat.launcherAlive[i]
      continue
    var lu = get_unit_by_eid(bat.launcherEids[i])
    if lu == null || !lu.isAlive
      continue
    // Keep the launcher open for the stock aimer: its targetMsl/targetPriority picks aircraft,
    // missiles and bombs, and set_sam_site channels bound the launch rate.
    set_unit_attack_type(lu, "fire_at_will")

// Main per-tactics-tick entry for a split SAM radar FCS bot. Returns true when handled.
[never_inline]
def public wto_split_sam_tick(world : WtoWorldSnap const&; var unit : Unit?; className : string; now : float;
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
    // Do not power on the FCS radar while driving: systems with parkRadarByVelocity (e.g.
    // uk_sky_sabre_fcs, highVelSpeed = 2.3 m/s) reject powerMode=1 while moving and leave
    // desiredPowerMode latched at 1 after the 0.5 s retry window expires.
    set_unit_attack_type(unit, "dont_aim")
    if !bat.sitePicked
      wto_ssam_pick_site(world, st, bIdx, slot.army, unit.pos, unit.unitTm[0], bat.sitePos, bat.faceDir)
      bat.sitePicked = true
      if WTO_AI_DIAG_TELEMETRY
        let d = sqrt(wto_xz_dist_sq(unit.pos, bat.sitePos))
        print("WTO_AI|SPLIT_SAM_SITE|t={now}|fcs={uint(slot.eid)}|army={slot.army}|dist={d}|fcsClass={className}|cnt={bat.desiredLaunchers}|deploySec={bat.deploySec}\n")
        bat.diagNextAt = now + WTO_SPLIT_SAM_DIAG_INTERVAL_SEC
    let distSq = wto_xz_dist_sq(unit.pos, bat.sitePos)
    let timedOut = (now - bat.enteredAt) >= WTO_AI_SPLIT_SAM_TRAVEL_TIMEOUT_SEC
    if distSq <= 14.0 * 14.0 || timedOut
      bat.state = WTO_SSAM_DEPLOYING
      bat.enteredAt = now
      bat.haltedSince = -100.0
      bat.deployReadyAt = now + bat.deploySec
      bat.sitePos = unit.pos
      slot.tactics.state = WTO_STATE_MARCH
      slot.tactics.moveGoal = unit.pos
      slot.tactics.desiredSpeedMps = 0.0
      slot.tactics.faceThreatDir = bat.faceDir
      if WTO_AI_DIAG_TELEMETRY
        print("WTO_AI|SPLIT_SAM_DEPLOYING|t={now}|fcs={uint(slot.eid)}|army={slot.army}|dist={sqrt(distSq)}|timeout={timedOut ? 1 : 0}|fcsClass={className}|desired={bat.desiredLaunchers}|deploySec={bat.deploySec}\n")
    else
      slot.tactics.state = WTO_STATE_MARCH
      slot.tactics.moveGoal = bat.sitePos
      slot.tactics.desiredSpeedMps = slot.spec.vMaxFwd * 0.85
      slot.tactics.faceThreatDir = bat.faceDir
    if WTO_AI_DIAG_TELEMETRY && now >= bat.diagNextAt
      bat.diagNextAt = now + WTO_SPLIT_SAM_DIAG_INTERVAL_SEC
      print("WTO_AI|SPLIT_SAM_SEEK|t={now}|fcs={uint(slot.eid)}|army={slot.army}|distToSite={sqrt(distSq)}|speed={sqrt(length_sq(unit.vel))}|elapsed={now - bat.enteredAt}|timedOut={timedOut ? 1 : 0}\n")
    return true

  // Deployed / deploying / degraded: pure stationary site, never retreats or moves.
  slot.tactics.state = WTO_STATE_MARCH
  slot.tactics.moveGoal = unit.pos
  slot.tactics.desiredSpeedMps = 0.0
  slot.tactics.faceThreatDir = bat.faceDir

  if bat.state == WTO_SSAM_DEPLOYING
    let speedSq = length_sq(unit.vel)
    if speedSq <= 0.36
      if bat.haltedSince < 0.0
        bat.haltedSince = now
    else
      bat.haltedSince = -100.0
    // Wait >= 1.0 s after coming to a full stop so ParkRadarByVelocityController's 0.75 s
    // lowVelLagTime clears before requesting powerMode=1 via changeSensorPowerModeByCond(false).
    let halted = (bat.haltedSince >= 0.0 && (now - bat.haltedSince) >= 1.0) || (now - bat.enteredAt) >= 4.0
    if halted
      wto_ssam_enable_fcs_radar(unit)
    if !bat.spawned
      set_unit_attack_type(unit, "dont_aim")
      if WTO_AI_DIAG_TELEMETRY && now >= bat.diagNextAt
        bat.diagNextAt = now + WTO_SPLIT_SAM_DIAG_INTERVAL_SEC
        print("WTO_AI|SPLIT_SAM_DEPLOY_WAIT|t={now}|fcs={uint(slot.eid)}|army={slot.army}|halted={halted ? 1 : 0}|speed={sqrt(speedSq)}|deployReadyIn={max(0.0, bat.deployReadyAt - now)}|fcsClass={className}|desired={bat.desiredLaunchers}\n")
      if halted && now >= bat.deployReadyAt
        wto_ssam_spawn_launchers(world, now, unit.pos, className, bat, st.nextTagSeq)
      return true
    if !bat.bound
      if wto_ssam_bind_site(unit, now, bat)
        bat.state = bat.bound ? WTO_SSAM_ACTIVE : WTO_SSAM_DEGRADED
        bat.enteredAt = now
        if WTO_AI_DIAG_TELEMETRY && !bat.bound
          print("WTO_AI|SPLIT_SAM_DEGRADED|t={now}|fcs={uint(slot.eid)}|army={slot.army}|launcherCount={bat.launcherCount}|reason=bind_failed\n")
    return true

  if bat.state == WTO_SSAM_ACTIVE
    wto_ssam_enable_fcs_radar(unit)
    set_unit_attack_type(unit, "fire_at_will")
    wto_ssam_tick_active(world, unit, now, bat)
    return true

  // WTO_SSAM_DEGRADED: stay alive in place with no weapons.
  set_unit_attack_type(unit, "dont_aim")
  return true

def public wto_split_sam_wants_parked(st : WtoSplitSamState const&; fcsEid : EntityId) : bool
  let idx = wto_ssam_find_by_fcs(st, fcsEid)
  return idx >= 0 && st.batteries[idx].state != WTO_SSAM_SEEK_SITE

// ---- Batteries deployed by the ground AI on a probed post ------------------------------------

def private wto_ssam_take_free_slot(var st : WtoSplitSamState&) : int
  for i in range(WTO_SPLIT_SAM_MAX_BATTERIES)
    if !st.batteries[i].used
      return i
  // Reclaim a slot whose radar vehicle and launchers are all gone.
  for i in range(WTO_SPLIT_SAM_MAX_BATTERIES)
    assume b = st.batteries[i]
    if b.fcsAlive
      continue
    var anyAlive = false
    for j in range(b.launcherCount)
      if b.launcherAlive[j]
        anyAlive = true
    if !anyAlive
      return i
  return -1

// Fields one split battery on a post that was probed already: the radar vehicle is created as
// mission AI on `sitePos`, its launchers flank it (wto_ssam_spawn_launchers), and the battery is
// bound by wto_split_sam_tick_sites once the units are there. Mission AI runs its sensors and
// fire control, so this battery engages; a bot's radar vehicle (wto_split_sam_tick) cannot.
// Returns the battery index, or -1 when nothing could be created.
[never_inline]
def public wto_split_sam_deploy_site(world : WtoWorldSnap const&; now : float; army : int;
                                     fcsClassName : string; sitePos, faceDir : float3;
                                     launchers : int; deploySec : float; ticketCost : int;
                                     var st : WtoSplitSamState&) : int
  let idx = wto_ssam_take_free_slot(st)
  if idx < 0
    return -1
  st.nextTagSeq++
  let fcsSeq = st.nextTagSeq
  let rEid = wto_spawn_unit(fcsClassName, army, sitePos, faceDir, ticketCost, "wto_aa_{army}_fcs_{fcsSeq}")
  if !rEid
    return -1
  assume bat = st.batteries[idx]
  wto_ssam_reset_battery(bat)
  bat.used = true
  bat.site = true
  bat.fcsAlive = true
  bat.fcsEid = rEid
  bat.fcsTagSeq = fcsSeq
  bat.army = army
  bat.state = WTO_SSAM_DEPLOYING
  bat.enteredAt = now
  bat.sitePicked = true
  bat.sitePos = sitePos
  bat.faceDir = wto_xz_normalize(faceDir, float3(1.0, 0.0, 0.0))
  bat.desiredLaunchers = clamp(launchers, 1, WTO_SPLIT_SAM_MAX_LAUNCHERS)
  bat.deploySec = deploySec
  bat.attackGroupIdx = 100 + clamp(army, 0, 4)
  wto_ssam_spawn_launchers(world, now, sitePos, fcsClassName, bat, st.nextTagSeq)
  if WTO_AI_DIAG_TELEMETRY
    print("WTO_AI|SPLIT_SAM_SITE_DEPLOY|t={now}|fcs={uint(bat.fcsEid)}|army={army}|cls={fcsClassName}|launchers={bat.launcherCount}|desired={bat.desiredLaunchers}|x={sitePos.x}|y={sitePos.y}|z={sitePos.z}\n")
  return idx

// True once a deployed site can no longer fight: radar vehicle lost, or every launcher gone.
def public wto_split_sam_site_dead(st : WtoSplitSamState const&; idx : int) : bool
  if idx < 0 || idx >= WTO_SPLIT_SAM_MAX_BATTERIES
    return true
  assume b = st.batteries[idx]
  if !b.used || !b.site
    return true
  if !b.fcsAlive || b.state == WTO_SSAM_DEGRADED
    return true
  for j in range(b.launcherCount)
    if b.launcherAlive[j]
      return false
  return true

// Ticks the batteries the ground AI deployed: wait for the launchers to be there, bind the
// battery, then hold and fire exactly like a bot-driven one in its deployed states.
[never_inline]
def public wto_split_sam_tick_sites(world : WtoWorldSnap const&; now : float; var st : WtoSplitSamState&)
  for i in range(WTO_SPLIT_SAM_MAX_BATTERIES)
    assume bat = st.batteries[i]
    if !bat.used || !bat.site || !bat.fcsAlive
      continue
    var fcsUnit = get_unit_by_eid(bat.fcsEid)
    if fcsUnit == null
      continue
    if bat.state == WTO_SSAM_DEPLOYING
      if !bat.bound
        if wto_ssam_bind_site(fcsUnit, now, bat)
          bat.state = bat.bound ? WTO_SSAM_ACTIVE : WTO_SSAM_DEGRADED
          bat.enteredAt = now
    elif bat.state == WTO_SSAM_ACTIVE
      wto_ssam_enable_fcs_radar(fcsUnit)
      set_unit_attack_type(fcsUnit, "fire_at_will")
      wto_ssam_tick_active(world, fcsUnit, now, bat)
