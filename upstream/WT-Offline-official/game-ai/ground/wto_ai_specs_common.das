// Per-vehicle specification loader: reads unit & weapon DataBlocks once per spawned bot.
options indenting = 2
options no_global_heap = true
module wto_ai_specs_common shared

require ecs
require app
require math
require strings
require DagorMath
require DagorDataBlock
require Unit
require IGroundModel
require HeavyVehicleModel
require Weapon
require WTBallistics
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_weapon_profile_common
require %game.utils.utils_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_traverse_common
require %appGame.wtoai.wto_ai_estimate_common

[never_inline]
def private wto_parse_role_strings(unitType, expClass : string; isLightTag : bool) : int
  if unitType == "typeSPAA" || expClass == "exp_SPAA"
    return WTO_ROLE_SPAA
  if unitType == "typeTankDestroyer" || expClass == "exp_tank_destroyer"
    return WTO_ROLE_TD
  return (unitType == "typeHeavyTank" || expClass == "exp_heavy_tank") ? WTO_ROLE_HEAVY : ((unitType == "typeLightTank" || isLightTag) ? WTO_ROLE_LIGHT : WTO_ROLE_MEDIUM)

[never_inline]
def private wto_rocket_info(rBlk : DataBlock const&; outerBt : string; var isAtgm, isGuided : bool&; var rangeM : float&) : int
  let op = (rBlk |> datablock_getBool("operated", false)) || (rBlk |> datablock_getBool("guided", false))
  let gType = rBlk |> datablock_getStr("guidanceType", "")
  let rBt = rBlk |> datablock_getStr("bulletType", outerBt)
  let guided = op || !empty(gType) || find(rBt, "atgm") >= 0 || find(rBt, "sam") >= 0
  let dLive = rBlk |> datablock_getReal("distToLive", 0.0)
  let mDist = rBlk |> datablock_getReal("maxDistance", 0.0)
  let altDist = max(rBlk |> datablock_getReal("operatedDist", 0.0), rBlk |> datablock_getReal("rangeMax", 0.0))
  rangeM = dLive > 50.0 ? dLive : (mDist > 50.0 ? mDist : altDist)
  isAtgm = isAtgm || guided || rangeM >= 1500.0 || (rBlk |> datablock_getReal("caliber", 0.0)) >= 0.08
  isGuided = isGuided || guided
  if gType == "optical" || gType == "ir"
    return 2
  return (gType == "saclos" || op) ? 1 : 0

[never_inline]
def private wto_read_rocket_shell(bBlk, rBlk : DataBlock const&; isGuided : bool; var shell : WtoShellProfile&)
  let sMax = max(rBlk |> datablock_getReal("maxSpeed", 0.0), rBlk |> datablock_getReal("endSpeed", 0.0))
  let rawSpd = max(sMax, max(rBlk |> datablock_getReal("startSpeed", 0.0), bBlk |> datablock_getReal("speed", 0.0)))
  shell.speedMps = clamp(max(180.0, rawSpd), 180.0, 2600.0)
  shell.guidance = wto_profile_rocket_guidance(rBlk, bBlk |> datablock_getStr("bulletType", ""))
  shell.dragCx = isGuided ? 0.0 : clamp(rBlk |> datablock_getReal("dragCx", 0.35), 0.05, 1.5)
  let bMass = bBlk |> datablock_getReal("mass", 0.0)
  shell.massKg = clamp(bMass > 0.05 ? bMass : (rBlk |> datablock_getReal("mass", 15.0)), 0.05, 250.0)
  let bCal = bBlk |> datablock_getReal("caliber", 0.0)
  shell.caliberM = clamp(bCal > 0.002 ? bCal : (rBlk |> datablock_getReal("caliber", 0.12)), 0.005, 0.4)

[never_inline]
def private wto_record_shell_block(bBlk : DataBlock const&; isRocketBlk : bool; var spec : WtoVehicleSpec&; isDefault : bool)
  var shell = WtoShellProfile()
  let bt = bBlk |> datablock_getStr("bulletType", "")
  let childR = !isRocketBlk ? (bBlk |> datablock_get_block_by_name("rocket")) : null
  var isAtgm = find(bt, "atgm") >= 0 || find(bt, "sam") >= 0
  var isGuided = isAtgm
  var rangeM = 0.0
  if isRocketBlk
    let _g = wto_rocket_info(bBlk, bt, isAtgm, isGuided, rangeM)
    wto_read_rocket_shell(bBlk, bBlk, isGuided, shell)
  elif childR != null
    let _g = wto_rocket_info(*childR, bt, isAtgm, isGuided, rangeM)
    wto_read_rocket_shell(bBlk, *childR, isGuided, shell)
  elif !wto_profile_read(bBlk, shell)
    return
  else
    let bDist = bBlk |> datablock_getReal("maxDistance", 0.0)
    if isDefault && spec.shellCount == 0 && bDist > 50.0 && bDist < 2000.0
      spec.maxWeaponRangeM = max(200.0, bDist)
  spec.hasAtgm = spec.hasAtgm || isAtgm
  spec.isGuidedAtgm = spec.isGuidedAtgm || isGuided
  if rangeM > 50.0 && (isGuided || (isDefault && spec.shellCount == 0))
    let clampedR = isGuided ? clamp(rangeM, 500.0, 5000.0) : clamp(min(rangeM, 2000.0), 300.0, 2000.0)
    spec.maxWeaponRangeM = isGuided ? max(spec.maxWeaponRangeM, clampedR) : clampedR
  if isDefault && spec.shellCount == 0
    spec.muzzleSpeedMps = shell.speedMps
    spec.shellDragCx = shell.dragCx
    spec.shellMassKg = shell.massKg
    spec.shellCaliberM = shell.caliberM
  let rawName = bBlk |> datablock_getStr("bulletName", "")
  let bName = !empty(rawName) ? rawName : (isRocketBlk || childR != null ? "rocket_default" : "")
  wto_store_shell_entry(bBlk, childR, bName, bt, isGuided, shell, spec)

[never_inline]
def private wto_store_shell_entry(bBlk : DataBlock const&; childR : DataBlock const?; bName, bt : string; isGuided : bool; var shell : WtoShellProfile&; var spec : WtoVehicleSpec&)
  if empty(bName) || spec.shellCount >= WTO_MAX_SHELL_PROFILES
    return
  let h = ecs_hash(bName)
  for i in range(spec.shellCount)
    if spec.shells[i].nameHash == h
      return
  let idx = spec.shellCount
  let isSoft = !isGuided && (find(bt, "he_frag") >= 0 || find(bt, "hesh") >= 0 || find(bt, "he_part") >= 0 || find(bt, "heat") >= 0)
  let isNonCombat = find(bt, "smoke") >= 0 || find(bt, "practice") >= 0 || find(bt, "shrapnel") >= 0
  var pen = float(calc_max_penetration(bBlk))
  if childR != null
    pen = max(pen, float(calc_max_penetration(*childR)))
  if isGuided && pen < 1.0
    pen = 350.0
  shell.nameHash = h
  shell.isSoftShell = isSoft
  shell.isAntiArmor = isGuided || (!isSoft && !isNonCombat) || find(bt, "heat") >= 0
  shell.isApfsds = shell.isApfsds || find(bt, "apds_fs") >= 0
  spec.hasApfsds = spec.hasApfsds || shell.isApfsds
  shell.penMm = pen
  spec.shells[idx] = shell
  spec.shellCount = idx + 1

[never_inline]
def private wto_scan_blk_for_atgm(bBlk : DataBlock const&; isRocketBlk, isRocketGun : bool; var spec : WtoVehicleSpec&)
  let bt = bBlk |> datablock_getStr("bulletType", "")
  var isAtgm = find(bt, "atgm") >= 0 || find(bt, "sam") >= 0
  var isGuided = isAtgm
  var rangeM = 0.0
  var gKind = 0
  let childR = !isRocketBlk ? (bBlk |> datablock_get_block_by_name("rocket")) : null
  if isRocketBlk
    gKind = wto_rocket_info(bBlk, bt, isAtgm, isGuided, rangeM)
  elif childR != null
    gKind = wto_rocket_info(*childR, bt, isAtgm, isGuided, rangeM)
  spec.hasAtgm = spec.hasAtgm || isAtgm || (isRocketGun && isRocketBlk)
  spec.isGuidedAtgm = spec.isGuidedAtgm || isGuided
  spec.specialAtgmOptical = spec.specialAtgmOptical || gKind == 2
  if isGuided && rangeM > 50.0
    spec.maxWeaponRangeM = max(spec.maxWeaponRangeM, clamp(rangeM, 500.0, 5000.0))

[never_inline]
def private wto_scan_aux_weapon_blk(weapBlkPath : string; var spec : WtoVehicleSpec&)
  if empty(weapBlkPath) || find(weapBlkPath, "dummy_weapon") >= 0
    return
  datablock_load_cached(weapBlkPath, DataBlockReadFlag.ROBUST) <| $(wBlk)
    let isRocketGun = wBlk |> datablock_getBool("rocketGun", false)
    datablock_for_each_block(wBlk, "bullet") <| $(bBlk)
      wto_scan_blk_for_atgm(bBlk, false, isRocketGun, spec)
    datablock_for_each_block(wBlk, "rocket") <| $(rBlk)
      wto_scan_blk_for_atgm(rBlk, true, isRocketGun, spec)
    datablock_for_each_block(wBlk) <| $(subBlk)
      datablock_for_each_block(subBlk, "bullet") <| $(bBlk)
        wto_scan_blk_for_atgm(bBlk, false, isRocketGun, spec)
      datablock_for_each_block(subBlk, "rocket") <| $(rBlk)
        wto_scan_blk_for_atgm(rBlk, true, isRocketGun, spec)

[never_inline]
def private wto_parse_weapon_blk(weapBlkPath : string; beltMount : bool; var spec : WtoVehicleSpec&)
  if empty(weapBlkPath) || find(weapBlkPath, "dummy_weapon") >= 0
    return
  datablock_load_cached(weapBlkPath, DataBlockReadFlag.ROBUST) <| $(wBlk)
    let isRocket = wBlk |> datablock_getBool("rocketGun", false)
    let isCannon = wBlk |> datablock_getBool("cannon", false)
    if isRocket && !isCannon
      spec.hasAtgm = true
    spec.gunSpreadDeg = clamp(wBlk |> datablock_getReal("maxDeltaAngle", 0.04), 0.01, 0.45)
    let reloadTime = wBlk |> datablock_getReal("reloadTime", 0.0)
    let shotFreq = wBlk |> datablock_getReal("shotFreq", 0.0)
    spec.reloadSec = reloadTime > 0.05 ? reloadTime : (shotFreq > 0.01 ? 1.0 / shotFreq : 6.0)
    spec.primaryCartridge = max(0, wBlk |> datablock_getInt("bulletsCartridge", 0))
    spec.shellCount = 0
    datablock_for_each_block(wBlk, "bullet") <| $(bBlk)
      wto_record_shell_block(bBlk, false, spec, true)
    datablock_for_each_block(wBlk, "rocket") <| $(rBlk)
      wto_record_shell_block(rBlk, true, spec, true)
    datablock_for_each_block(wBlk) <| $(subBlk)
      let subName = subBlk |> datablock_getBlockName()
      if subName != "bullet" && subName != "rocket"
        datablock_for_each_block(subBlk, "bullet") <| $(bBlk)
          wto_record_shell_block(bBlk, false, spec, false)
        datablock_for_each_block(subBlk, "rocket") <| $(rBlk)
          wto_record_shell_block(rBlk, true, spec, false)
    spec.isAutocannon = !isRocket && !spec.isGuidedAtgm && (beltMount || wto_profile_is_automatic(wBlk))

[never_inline]
def private wto_parse_primary_mount(commonBlk : DataBlock const&; var spec : WtoVehicleSpec&)
  var primaryParsed = false
  datablock_for_each_block(commonBlk, "Weapon") <| $(weapBlk)
    let trig = weapBlk |> datablock_getStr("triggerGroup", "primary")
    let wPath = weapBlk |> datablock_getStr("blk", "")
    if empty(wPath) || find(wPath, "dummy_weapon") >= 0 || find(wPath, "machinegun") >= 0
      return
    if trig == "primary" && !primaryParsed
      primaryParsed = true
      spec.turretYawSpd = clamp(weapBlk |> datablock_getReal("speedYaw", 24.0), 4.0, 120.0)
      spec.turretPitchSpd = clamp(weapBlk |> datablock_getReal("speedPitch", 8.0), 2.0, 90.0)
      let stabBlk = weapBlk |> datablock_get_block_by_name("gunStabilizer")
      if stabBlk != null
        spec.hasVertStab = *stabBlk |> datablock_getBool("hasVertical", false)
      let limBlk = weapBlk |> datablock_get_block_by_name("limits")
      if limBlk != null
        let yawLim = *limBlk |> datablock_getPoint2("yaw", float2(-180.0, 180.0))
        spec.hasTurret = (yawLim.y - yawLim.x) > WTO_AI_TURRET_FIXED_MOUNT_SPAN_DEG
      wto_parse_weapon_blk(wPath, weapBlk |> datablock_getBool("isBulletBelt", false), spec)
    else
      wto_scan_aux_weapon_blk(wPath, spec)

[never_inline]
def private wto_parse_unit_blk(className : string; isLightTag : bool; var spec : WtoVehicleSpec&) : bool
  if empty(className)
    return false
  var loaded = false
  datablock_load_cached(wto_unit_model_path(className), DataBlockReadFlag.ROBUST) <| $(mBlk)
    if mBlk.paramCount == 0u && mBlk.blockCount == 0u
      return
    loaded = true
    spec.role = wto_parse_role_strings(mBlk |> datablock_getStr("type", ""), mBlk |> datablock_getStr("expClass", ""), isLightTag)
    let fwdKmh = mBlk |> datablock_getReal("maxFwdSpeed", 0.0)
    let revKmh = mBlk |> datablock_getReal("maxRevSpeed", 0.0)
    spec.vMaxFwd = fwdKmh > 5.0 ? clamp(fwdKmh / 3.6, 4.0, 28.0) : spec.vMaxFwd
    spec.vMaxRev = revKmh > 1.0 ? clamp(revKmh / 3.6, 1.0, 16.0) : spec.vMaxRev
    let physBlk = mBlk |> datablock_get_block_by_name("VehiclePhys")
    if physBlk != null
      let mechanics = *physBlk |> datablock_get_block_by_name("mechanics")
      if mechanics != null
        spec.isTracked = *mechanics |> datablock_getBool("tracked", true)
        spec.canPivot = spec.isTracked && (*mechanics |> datablock_getReal("neutralGearRatio", 0.0)) > 0.0
    let commonBlk = mBlk |> datablock_get_block_by_name("commonWeapons")
    if commonBlk != null
      wto_parse_primary_mount(*commonBlk, spec)
    let modsBlk = mBlk |> datablock_get_block_by_name("modifications")
    if modsBlk != null
      datablock_for_each_block(*modsBlk) <| $(modBlk)
        let mName = modBlk |> datablock_getBlockName()
        spec.hasLaserRf = spec.hasLaserRf || find(mName, "laser_rangefinder") >= 0
        spec.hasOpticalRf = spec.hasOpticalRf || (find(mName, "laser_rangefinder") < 0 && find(mName, "rangefinder") >= 0)
    // Generic split air-defence detection: any vehicle whose supportPlanes declare slave
    // tankModels launchers (e.g. IRIS-T SLM, CLAWS, NASAMS, Sky Sabre, SAMP/T, Buk-M3,
    // Type 81/03, and future multi-vehicle SAMs).
    let supportBlk = mBlk |> datablock_get_block_by_name("supportPlanes")
    if supportBlk != null
      var slaveClass = ""
      var slaveCount = 0
      datablock_for_each_block(*supportBlk, "plane") <| $(planeBlk)
        if !datablock_getBool(planeBlk, "isSlave", false)
          return
        let cls = datablock_getStr(planeBlk, "class", "")
        if starts_with(cls, "tankModels/")
          let bare = slice(cls, 11)
          if !empty(bare)
            if empty(slaveClass)
              slaveClass = bare
            slaveCount += max(1, datablock_getInt(planeBlk, "count", 1))
      if !empty(slaveClass) && slaveCount > 0
        spec.isSplitSam = true
        spec.splitSamSlaveCount = clamp(slaveCount, 1, 4)
        spec.splitSamDeploySec = clamp(mBlk |> datablock_getReal("radarDeployTime", 3.0), 0.5, 10.0)
      if WTO_AI_DIAG_TELEMETRY
        let recognized = !empty(slaveClass) && slaveCount > 0
        print("WTO_AI|SPLIT_SAM_SPEC|class={className}|support=1|slave={slaveClass}|desired={slaveCount}|deploy={spec.splitSamDeploySec}|splitSam={recognized ? 1 : 0}\n")
    elif WTO_AI_DIAG_TELEMETRY && find(className, "_fcs") >= 0
      print("WTO_AI|SPLIT_SAM_SPEC|class={className}|support=0|slave=|desired=0|deploy=0|splitSam=0\n")
  return loaded

[never_inline]
def private wto_apply_runtime_heights(unit : Unit const?; gm : IGroundModel const?; var spec : WtoVehicleSpec&)
  let bodyY = gm != null ? gm.bodyBoundingBox.boxMax.y : 0.0
  let topY = max(unit != null ? unit.boundingBox.boxMax.y : 2.25, bodyY)
  spec.hullHeightM = clamp(bodyY > 0.4 ? bodyY * 0.72 : topY * 0.52, 0.85, 1.45)
  var muzzleY = topY > 0.5 ? topY * 0.82 : 1.85
  if unit != null && unit.weap != null
    var sampled = false
    foreach_primary_gun(unit.weap.Weapons) <| $(weapon)
      if sampled || weapon == null || weapon.isDummyGun
        return
      var gunTm : float3x4
      weapon_calcShootTm(weapon, unit.unitTm, gunTm)
      let localY = dot(gunTm[3] - unit.pos, unit.unitTm[1])
      if wto_is_finite(localY) && localY > 0.6
        muzzleY = localY
        sampled = true
  spec.muzzleHeightM = clamp(muzzleY, 1.35, 2.45)
  spec.eyeHeightM = spec.muzzleHeightM + 0.30

[never_inline]
def private wto_apply_runtime_fallbacks(unit : Unit const?; gm : IGroundModel const?; isLightTag, blkLoaded : bool; var spec : WtoVehicleSpec&)
  if gm != null
    let box = gm.bodyBoundingBox
    spec.halfLen = max(2.0, max(abs(box.boxMin.x), abs(box.boxMax.x)) + 0.15)
    spec.halfWid = max(1.0, max(abs(box.boxMin.z), abs(box.boxMax.z)) + 0.18)
  wto_apply_runtime_heights(unit, gm, spec)
  let hv = unit != null ? as_hv(unit) : null
  if hv != null && hv.getMaxSpeed > 1.5 && wto_is_finite(hv.getMaxSpeed)
    spec.vMaxFwd = min(spec.vMaxFwd, hv.getMaxSpeed)
  if unit == null || unit.weap == null
    return
  var gunCount = 0
  var launcherCount = 0
  foreach_primary_gun(unit.weap.Weapons) <| $(weapon)
    if weapon == null || weapon.isDummyGun
      return
    if weapon.prop.launcher
      launcherCount++
    elif as_gun(weapon) != null
      gunCount++
  spec.isPureLauncher = gunCount == 0 && launcherCount > 0
  spec.hasAtgm = spec.hasAtgm || spec.isPureLauncher
  if !blkLoaded
    if length(unit.weap.turret) == 0 && gunCount > 0
      spec.role = WTO_ROLE_TD
      spec.hasTurret = false
    else
      spec.role = isLightTag ? WTO_ROLE_LIGHT : ((spec.vMaxFwd <= 10.5 && spec.halfLen >= 3.3) ? WTO_ROLE_HEAVY : spec.role)

[never_inline]
def public wto_specs_load(eid : EntityId; className : string; unit : Unit const?; gm : IGroundModel const?; var spec : WtoVehicleSpec&)
  let isLightTag = has(eid, "unit_tag__light_vehicle")
  let blkLoaded = wto_parse_unit_blk(className, isLightTag, spec)
  wto_apply_runtime_fallbacks(unit, gm, isLightTag, blkLoaded, spec)
  wto_finalize_best_shell(spec)
  wto_calc_spec_ranges(spec)
  spec.ready = true

// Mission-AI ammo arming for script-spawned gun+missile "hybrid" SPAAGs. Stock tank units
// spawned with setting__bullets/setting__bulletsCount left empty only get their default
// primary gun ammo; special missile groups (and WeaponPilons slots, e.g. Pantsir SM-SV)
// stay at zero rounds. Mirror the stock airfield SAM loadouts: choose an HE belt for the
// autocannon and one missile type for the special/pilon group, with positive counts.
[never_inline]
def public wto_specs_hybrid_arming(className : string; var names : StringList&; var counts : IntList&) : bool
  if empty(className)
    return false
  var heMod = ""
  var hasPrimary = false
  var hasSpecial = false
  var specialBullets = 0
  var pilonPreset = ""
  var pilonBullets = 0
  var pilonScore = -1
  var loaded = false
  datablock_load_cached(wto_unit_model_path(className), DataBlockReadFlag.ROBUST) <| $(mBlk)
    if mBlk.paramCount == 0u && mBlk.blockCount == 0u
      return
    loaded = true
    let commonBlk = mBlk |> datablock_get_block_by_name("commonWeapons")
    if commonBlk != null
      datablock_for_each_block(*commonBlk, "Weapon") <| $(weapBlk)
        let trig = weapBlk |> datablock_getStr("triggerGroup", "primary")
        let wPath = weapBlk |> datablock_getStr("blk", "")
        if empty(wPath) || find(wPath, "dummy_weapon") >= 0 || find(wPath, "machinegun") >= 0
          return
        if trig == "primary"
          hasPrimary = true
        elif trig == "special"
          hasSpecial = true
          specialBullets = max(specialBullets, weapBlk |> datablock_getInt("bullets", 0))
    let pilonsBlk = mBlk |> datablock_get_block_by_name("WeaponPilons")
    if pilonsBlk != null
      datablock_for_each_block(*pilonsBlk) <| $(slotBlk)
        datablock_for_each_block(slotBlk) <| $(presetBlk)
          let pName = presetBlk |> datablock_getStr("name", "")
          if empty(pName)
            return
          datablock_for_each_block(presetBlk, "Weapon") <| $(pwBlk)
            let pPath = pwBlk |> datablock_getStr("blk", "")
            if empty(pPath) || find(pPath, "dummy_weapon") >= 0
              return
            let pBullets = pwBlk |> datablock_getInt("bullets", 0)
            var score = 0
            if find(pName, "57e6m") >= 0
              score = 3
            elif find(pName, "57e6") >= 0
              score = 2
            elif find(pName, "tkb") >= 0
              score = 1
            if score > pilonScore
              pilonScore = score
              pilonPreset = pName
              pilonBullets = pBullets
    let modsBlk = mBlk |> datablock_get_block_by_name("modifications")
    if modsBlk != null
      datablock_for_each_block(*modsBlk) <| $(modBlk)
        let mName = modBlk |> datablock_getBlockName()
        if empty(heMod) && find(mName, "_HE") >= 0 && find(mName, "_ammo_pack") < 0
          heMod = mName
  if !loaded || !hasPrimary || (!hasSpecial && empty(pilonPreset))
    return false
  if !empty(heMod)
    names |> push(heMod)
    counts |> push(9999)
  if hasSpecial
    names |> push("")
    counts |> push(specialBullets > 0 ? specialBullets : 9999)
  elif !empty(pilonPreset)
    names |> push(pilonPreset)
    counts |> push(pilonBullets > 0 ? pilonBullets : 9999)
  return length(names) > 0
