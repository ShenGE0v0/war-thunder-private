// Ammunition assigned to each firing mount by the stock ammunition stowage.
options indenting = 2
options no_global_heap = true
module wto_ai_ammo_common shared

require ecs
require math
require DagorMath
require AmmoStowage
require Unit
require Weapon
require %appGame.wtoai.wto_ai_combat_types_common

[never_inline]
def public wto_main_gun_ammo(gun : WTGun const?; fc : WtoFireState const&) : int
  var stored = 0
  for set in gun.properties.bulletSets
    stored += max(0, set.bulletsCount)
  let stockCount = fc.rackTurret == fc.turretNo ? fc.rackRounds : -1
  if stockCount < 0 && stored == 0
    return -1
  return max(max(stockCount, stored), int(gun.currentLoadedAmmoCount))

def private wto_ammo_type_for_mount(unit : Unit const?; turret : int; first, end : int; weapons : IntList const&) : bool
  for i in range(max(0, first), min(length(weapons), end))
    let weapon = get_weapon(unit.weap.Weapons, weapons[i])
    if weapon != null && int(weapon.turretNo) == turret
      return true
  return false

[never_inline]
def private wto_ammo_sample_mount(unit : Unit const?; turret : int; distinctTypes : bool;
                                  types : IPoint4List const&; weapons : IntList const&; slots : UInt32List const&;
                                  counts : IPoint2List const&; var bySet : int[12]&) : int
  var total = -1
  for i in range(WTO_MAX_SHELL_PROFILES)
    bySet[i] = 0
  for ammoType in range(length(types))
    let remap = types[ammoType]
    if !wto_ammo_type_for_mount(unit, turret, remap.y, remap.z, weapons)
      continue
    var rounds = 0
    for i in range(min(length(slots), length(counts)))
      if int(slots[i] & 0xffu) == ammoType
        rounds += max(0, counts[i].x)
    total = max(0, total) + rounds
    if distinctTypes && remap.w >= 0 && remap.w < WTO_MAX_SHELL_PROFILES
      bySet[remap.w] += rounds
  return total

[never_inline]
def public wto_ammo_sample(unit : Unit const?; ammoState : uint; types : IPoint4List const&;
                           weapons : IntList const&; slots : UInt32List const&; counts : IPoint2List const&;
                           var fc : WtoFireState&)
  let distinctTypes = (ammoState & uint(AmmoState.ENABLE_PER_AMMO_TYPES)) != 0u
  if fc.turretNo >= 0
    fc.rackTurret = fc.turretNo
    fc.rackRounds = wto_ammo_sample_mount(unit, fc.turretNo, distinctTypes, types, weapons, slots, counts, fc.rackBySet)
  for turret in range(length(fc.mounts))
    if fc.mounts[turret].missileSets != 0u
      let rounds = wto_ammo_sample_mount(unit, turret, distinctTypes, types, weapons, slots, counts, fc.mounts[turret].rackBySet)
      fc.mounts[turret].rackTracked = distinctTypes && rounds >= 0
