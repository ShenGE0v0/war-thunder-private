// Primary gun selection, the currently chambered round, and live barrel sampling.
options indenting = 2
options no_global_heap = true
module wto_ai_primary_weapon_common shared

require ecs
require math
require strings
require DagorMath
require Unit
require Weapon
require %game.utils.utils_common
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_ammo_common
require %appGame.wtoai.wto_ai_missile_types_common

[never_inline]
def private wto_sync_active_shell(gun : WTGun const?; spec : WtoVehicleSpec const&; var fc : WtoFireState&)
  if gun == null
    return
  let chosenIdx = int(gun.loadedBulletType)
  if fc.loadedBulletIdx == chosenIdx && fc.activeSpeedMps > 80.0
    return
  fc.loadedBulletIdx = chosenIdx
  fc.activeSpeedMps = spec.muzzleSpeedMps
  fc.activeDragCx = spec.shellDragCx
  fc.activeMassKg = spec.shellMassKg
  fc.activeCaliberM = spec.shellCaliberM
  fc.activeIsApfsds = spec.hasApfsds
  fc.activeGuidance = WTO_GUIDANCE_NONE
  if chosenIdx >= 0 && chosenIdx < length(gun.properties.bulletSets)
    assume bs = gun.properties.bulletSets[chosenIdx]
    if length(bs.bullet) > 0 && bs.bullet[0] != null
      let bName = bs.bullet[0].getName
      if !empty(bName)
        let h = ecs_hash(bName)
        for i in range(spec.shellCount)
          if spec.shells[i].nameHash == h
            fc.activeSpeedMps = spec.shells[i].speedMps
            fc.activeDragCx = spec.shells[i].dragCx
            fc.activeMassKg = spec.shells[i].massKg
            fc.activeCaliberM = spec.shells[i].caliberM
            fc.activeIsApfsds = spec.shells[i].isApfsds
            fc.activeGuidance = spec.shells[i].guidance
            return

[never_inline]
def private wto_select_next_shell(var gun : WTGun?; spec : WtoVehicleSpec const&; wantSoft : bool; fc : WtoFireState const&)
  if gun == null || (spec.isAutocannon && !spec.hasApfsds)
    return
  let setCount = length(gun.properties.bulletSets)
  if setCount < 2
    return
  var bestSoft = -1
  var bestApfsds = -1
  var bestApfsdsPen = -1.0
  var bestMissile = -1
  var bestArmor = -1
  var bestArmorPen = -1.0
  var firstAvail = -1
  for bsIdx in range(setCount)
    assume bs = gun.properties.bulletSets[bsIdx]
    let loaded = bsIdx == int(gun.loadedBulletType) && gun.currentLoadedAmmoCount > 0
    let stocked = fc.rackTurret == fc.turretNo && bsIdx < length(fc.rackBySet) && fc.rackBySet[bsIdx] > 0
    if !(loaded || stocked || bs.bulletsCount > 0) || length(bs.bullet) <= 0 || bs.bullet[0] == null
      continue
    if firstAvail < 0
      firstAvail = bsIdx
    let bName = bs.bullet[0].getName
    if empty(bName)
      continue
    let h = ecs_hash(bName)
    for si in range(spec.shellCount)
      if spec.shells[si].nameHash != h
        continue
      if spec.shells[si].isApfsds && spec.shells[si].penMm > bestApfsdsPen
        bestApfsds = bsIdx
        bestApfsdsPen = spec.shells[si].penMm
      if spec.shells[si].guidance != WTO_GUIDANCE_NONE && bestMissile < 0
        bestMissile = bsIdx
      if spec.shells[si].isSoftShell && bestSoft < 0
        bestSoft = bsIdx
      let armorScore = spec.shells[si].penMm + (spec.shells[si].isApfsds ? 1000.0 : 0.0)
      if spec.shells[si].isAntiArmor && armorScore > bestArmorPen
        bestArmor = bsIdx
        bestArmorPen = armorScore
      break
  // High-tier ground AI defaults to highest-pen APFSDS ("steel dart") over ATGM, HEAT-FS, APDS, and HE.
  let wantIdx = wantSoft ? (bestSoft >= 0 ? bestSoft : (bestApfsds >= 0 ? bestApfsds : (bestArmor >= 0 ? bestArmor : firstAvail))) : (bestApfsds >= 0 ? bestApfsds : (bestMissile >= 0 ? bestMissile : (bestArmor >= 0 ? bestArmor : firstAvail)))
  if wantIdx >= 0 && int(gun.selectedBulletType) != wantIdx
    gun.selectedBulletType = uint8(wantIdx)

// The first working gun of the primary group becomes the weapon the fire control aims and loads.
[never_inline]
def private wto_take_primary_gun(var gun : WTGun?; turretNo, previousTurret : int; spec : WtoVehicleSpec const&;
                                 wantSoftShell : bool; var fc : WtoFireState&)
  fc.turretNo = turretNo
  if fc.turretNo != previousTurret
    fc.loadedBulletIdx = -1
  wto_select_next_shell(gun, spec, wantSoftShell, fc)
  wto_sync_active_shell(gun, spec, fc)

def private wto_reset_primary_inspect(var fc : WtoFireState&) : int
  let prev = fc.turretNo
  fc.turretNo = -1
  fc.gunReady = false
  fc.reloading = false
  fc.gunDamaged = false
  fc.ammoRemaining = -1
  return prev

def private wto_take_primary_launcher(turretNo : int; spec : WtoVehicleSpec const&; var fc : WtoFireState&)
  fc.turretNo = turretNo
  fc.activeSpeedMps = spec.muzzleSpeedMps
  fc.activeDragCx = spec.shellDragCx
  fc.activeMassKg = spec.shellMassKg
  fc.activeCaliberM = spec.shellCaliberM
  fc.activeIsApfsds = false
  fc.activeGuidance = spec.isGuidedAtgm ? WTO_GUIDANCE_SACLOS : WTO_GUIDANCE_NONE

[never_inline]
def public wto_inspect_primary_weapon(var unit : Unit?; now : float;
                                       spec : WtoVehicleSpec const&; wantSoftShell : bool;
                                       var fc : WtoFireState&) : int
  let previousTurret = wto_reset_primary_inspect(fc)
  if unit == null || unit.weap == null
    return -1
  var selected = -1
  var nextIndex = 0
  var anyGun = false
  var anyAlive = false
  var anyReserve = false
  var totalLoaded = 0
  foreach_primary_gun(unit.weap.Weapons) <| $(var weapon)
    let index = nextIndex
    nextIndex++
    if weapon == null || weapon.isDummyGun
      return
    var gun = as_gun(weapon)
    if gun == null
      if weapon.prop.launcher && weapon.countBullets > 0
        anyGun = true
        anyAlive = true
        anyReserve = true
        if selected < 0
          selected = index
          wto_take_primary_launcher(int(weapon.turretNo), spec, fc)
        fc.gunReady = true
        totalLoaded += weapon.countBullets
      return
    anyGun = true
    if gun.isInoperable
      return
    anyAlive = true
    if selected < 0
      selected = index
      wto_take_primary_gun(gun, int(weapon.turretNo), previousTurret, spec, wantSoftShell, fc)
      fc.ammoRemaining = wto_main_gun_ammo(gun, fc)
      anyReserve = anyReserve || fc.ammoRemaining > 0
    fc.gunReady = fc.gunReady || gun.isReadyToShoot
    totalLoaded += max(0, gun.currentLoadedAmmoCount)
    if gun.currentLoadedAmmoCount > 0 || gun.currentBulletSet.bulletsCount > 0 || weapon.countBullets > 0
      anyReserve = true
  wto_finish_weapon_state(now, spec, anyGun, anyAlive, anyReserve, totalLoaded, fc)
  return selected

// Damage, reload and shot confirmation from what wto_inspect_primary_weapon found.
[never_inline]
def private wto_finish_weapon_state(now : float; spec : WtoVehicleSpec const&; anyGun, anyAlive, anyReserve : bool;
                                    totalLoaded : int; var fc : WtoFireState&)
  if !anyReserve || now < fc.cartridgeReloadUntil
    fc.gunReady = false
  fc.gunDamaged = anyGun && !anyAlive
  // An autocannon is not ready between two rounds; only a longer wait is a reload.
  if fc.gunReady || !anyAlive
    fc.notReadySince = now
  let acReload = (now - fc.notReadySince) > WTO_AI_FC_AC_RELOAD_DETECT_SEC
  fc.reloading = anyAlive && anyReserve && (now < fc.cartridgeReloadUntil || (!fc.gunReady && (!spec.isAutocannon || acReload)))
  if fc.pendingShotConfirm
    if (fc.prevLoadedAmmo >= 0 && totalLoaded < fc.prevLoadedAmmo) || !fc.gunReady
      fc.shotCount++
      fc.pendingShotConfirm = false
    elif (now - fc.pendingShotAt) > 0.35
      fc.pendingShotConfirm = false
  fc.prevLoadedAmmo = totalLoaded

[never_inline]
def private wto_sample_muzzle(unit : Unit const?; primaryIndex : int;
                              var outPos, outDir : float3&) : bool
  if unit == null || unit.weap == null
    return false
  var sampled = false
  get_weapons_by_trigger_group(unit.weap.Weapons, WeaponTriggerGroups.TRIGGER_GROUP_PRIMARY) <| $(weapons : array<Weapon const? const> const#)
    if primaryIndex >= length(weapons)
      return
    let first = max(0, primaryIndex)
    let end = primaryIndex < 0 ? length(weapons) : min(primaryIndex + 1, length(weapons))
    for i in range(first, end)
      assume weapon = weapons[i]
      if weapon == null || weapon.isDummyGun
        continue
      var gunTm : float3x4
      weapon_calcShootTm(weapon, unit.unitTm, gunTm)
      if wto_is_finite3(gunTm[0]) && length_sq(gunTm[0]) > 0.25
        outPos = gunTm[3]
        outDir = normalize(gunTm[0])
        sampled = true
        return
  return sampled

// Sense from the live barrel even when the stock controller is moving the turret.
def public wto_fire_sample_sight(unit : Unit const?; var state : WtoFireState&)
  var muzzlePos = float3(0.0, 0.0, 0.0)
  var barrelDir = muzzlePos
  let primary = state.sightPrimaryIndex
  state.hasBarrelSight = wto_sample_muzzle(unit, primary, muzzlePos, barrelDir)
  if !state.hasBarrelSight && primary >= 0
    state.hasBarrelSight = wto_sample_muzzle(unit, -1, muzzlePos, barrelDir)
  if state.hasBarrelSight
    state.barrelSight = barrelDir

def public wto_fire_sample_primary(unit : Unit const?; var state : WtoFireState&; var muzzlePos, barrelDir : float3&) : bool
  if state.sightPrimaryIndex < 0 || !wto_sample_muzzle(unit, state.sightPrimaryIndex, muzzlePos, barrelDir)
    return false
  state.hasBarrelSight = true
  state.barrelSight = barrelDir
  return true
