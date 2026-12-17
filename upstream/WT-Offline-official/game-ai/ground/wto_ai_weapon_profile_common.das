// Stock shell data for a gun mount's active ammunition. Modules sharing a trigger still check
// each available barrel and its ammunition before firing.
options indenting = 2
options no_global_heap = true
module wto_ai_weapon_profile_common shared

require ecs
require app
require math
require strings
require DagorDataBlock
require Unit
require Weapon
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_traverse_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_missile_types_common

def public wto_profile_rocket_guidance(rocket : DataBlock const&; outerType : string) : int
  let guidance = rocket |> datablock_getStr("guidanceType", "")
  if guidance == "optical" || guidance == "ir"
    return WTO_GUIDANCE_LOCK
  let bt = rocket |> datablock_getStr("bulletType", outerType)
  let commanded = guidance == "saclos" || (rocket |> datablock_getBool("operated", false))
  let guided = commanded || (rocket |> datablock_getBool("guided", false)) || find(bt, "atgm") >= 0
  return guided ? WTO_GUIDANCE_SACLOS : WTO_GUIDANCE_NONE

def public wto_profile_read_rocket(bullet, rocket : DataBlock const&; var shell : WtoShellProfile&) : bool
  let start = rocket |> datablock_getReal("startSpeed", 0.0)
  let end = rocket |> datablock_getReal("endSpeed", 0.0)
  let fastest = rocket |> datablock_getReal("maxSpeed", 0.0)
  let speed = max(max(start, end), max(fastest, bullet |> datablock_getReal("speed", 0.0)))
  if speed <= 0.0
    return false
  shell.guidance = wto_profile_rocket_guidance(rocket, bullet |> datablock_getStr("bulletType", ""))
  shell.speedMps = speed
  shell.dragCx = shell.guidance != WTO_GUIDANCE_NONE ? 0.0 : (rocket |> datablock_getReal("dragCx", 0.35))
  let distance = rocket |> datablock_getReal("maxDistance", 0.0)
  let operated = rocket |> datablock_getReal("operatedDist", 0.0)
  let limit = rocket |> datablock_getReal("rangeMax", 0.0)
  shell.rangeM = rocket |> datablock_getReal("distToLive", max(distance, max(operated, limit)))
  shell.massKg = bullet |> datablock_getReal("mass", rocket |> datablock_getReal("mass", 0.0))
  shell.caliberM = bullet |> datablock_getReal("caliber", rocket |> datablock_getReal("caliber", 0.0))
  return true

def public wto_profile_read(bullet : DataBlock const&; var shell : WtoShellProfile&) : bool
  let rocket = bullet |> datablock_get_block_by_name("rocket")
  if rocket != null
    return wto_profile_read_rocket(bullet, *rocket, shell)
  let speed = bullet |> datablock_getReal("speed", 0.0)
  if speed <= 80.0 || speed >= 2600.0
    return false
  let cal = bullet |> datablock_getReal("ballisticCaliber", 0.0)
  let bt = bullet |> datablock_getStr("bulletType", "")
  shell.speedMps = speed
  shell.dragCx = clamp(bullet |> datablock_getReal("Cx", 0.35), 0.05, 1.5)
  shell.massKg = clamp(bullet |> datablock_getReal("mass", 10.0), 0.05, 250.0)
  shell.caliberM = clamp(cal > 0.002 ? cal : bullet |> datablock_getReal("caliber", 0.09), 0.005, 0.4)
  shell.isApfsds = find(bt, "apds_fs") >= 0
  return true

def public wto_profile_is_automatic(weapon : DataBlock const&) : bool
  let cannon = weapon |> datablock_getBool("cannon", false)
  let belt = weapon |> datablock_getBool("isBulletBelt", false)
  let rate = weapon |> datablock_getReal("shotFreq", 0.0)
  return belt || (cannon && rate >= WTO_AI_FC_AC_MIN_RATE_HZ)

def private wto_profile_match(bullet : DataBlock const&; gun : WTGun const?; var cached : WtoMountFire&)
  let name = bullet |> datablock_getStr("bulletName", "")
  if empty(name)
    return
  if !cached.shellValid && ecs_hash(name) == cached.shellHash
    cached.shellValid = wto_profile_read(bullet, cached.shell)
  let rocket = bullet |> datablock_get_block_by_name("rocket")
  if rocket == null || wto_profile_rocket_guidance(*rocket, bullet |> datablock_getStr("bulletType", "")) == WTO_GUIDANCE_NONE
    return
  for i in range(min(length(gun.properties.bulletSets), WTO_MAX_SHELL_PROFILES))
    assume set = gun.properties.bulletSets[i]
    if length(set.bullet) > 0 && set.bullet[0] != null && set.bullet[0].getName == name
      cached.missileSets |= 1u << uint(i)

[never_inline]
def private wto_profile_read_weapon(mount : DataBlock const&; gun : WTGun const?; var cached : WtoMountFire&)
  let path = mount |> datablock_getStr("blk", "")
  if empty(path)
    return
  let belt = mount |> datablock_getBool("isBulletBelt", false)
  datablock_load_cached(path, DataBlockReadFlag.ROBUST) <| $(weapon)
    cached.automatic = belt || wto_profile_is_automatic(weapon)
    datablock_for_each_block(weapon, "bullet") <| $(bullet)
      wto_profile_match(bullet, gun, cached)
    datablock_for_each_block(weapon) <| $(set)
      datablock_for_each_block(set, "bullet") <| $(bullet)
        wto_profile_match(bullet, gun, cached)

// Cache per turret and loaded projectile. Every ballistic check uses that weapon's profile.
[never_inline]
def public wto_mount_load_shell(unit : Unit const?; className : string; turretNo : int;
                                gun : WTGun const?; var cached : WtoMountFire&) : bool
  let idx = int(gun.loadedBulletType)
  var hash = 0u
  if idx >= 0 && idx < length(gun.properties.bulletSets)
    assume bulletSet = gun.properties.bulletSets[idx]
    if length(bulletSet.bullet) > 0 && bulletSet.bullet[0] != null
      let name = bulletSet.bullet[0].getName
      if !empty(name)
        hash = ecs_hash(name)
  if cached.profileReady && cached.shellHash == hash
    return cached.shellValid
  cached.profileReady = true
  cached.shellHash = hash
  cached.shellValid = false
  cached.missileSets = 0u
  cached.shell = WtoShellProfile()
  assume turret = unit.weap.turret[turretNo]
  wto_read_gunner_mount(className, int(turret.triggerNo), int(turret.weaponIndex)) <| $(mount)
    wto_profile_read_weapon(mount, gun, cached)
  return cached.shellValid

[never_inline]
def public wto_mount_select_missile(var gun : WTGun?; cached : WtoMountFire const&)
  let loaded = int(gun.loadedBulletType)
  var conventional = -1
  for i in range(min(length(gun.properties.bulletSets), WTO_MAX_SHELL_PROFILES))
    let stocked = cached.rackTracked ? cached.rackBySet[i] > 0 : gun.properties.bulletSets[i].bulletsCount > 0
    let available = stocked || (i == loaded && gun.currentLoadedAmmoCount > 0)
    if !available
      continue
    if (cached.missileSets & (1u << uint(i))) != 0u
      gun.selectedBulletType = uint8(i)
      return
    if conventional < 0
      conventional = i
  if conventional >= 0
    gun.selectedBulletType = uint8(conventional)

def public wto_mount_missile_rounds(gun : WTGun const?; cached : WtoMountFire const&; fallback : int) : int
  let index = int(gun.loadedBulletType)
  if !cached.rackTracked || index < 0 || index >= length(cached.rackBySet)
    return fallback
  return max(cached.rackBySet[index], int(gun.currentLoadedAmmoCount))
