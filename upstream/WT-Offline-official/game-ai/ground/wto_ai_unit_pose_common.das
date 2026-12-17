// Live main-gun direction of any unit, bots and players alike, for the replay trace.
options indenting = 2
options no_global_heap = true
module wto_ai_unit_pose_common shared

require ecs
require math
require DagorMath
require Unit
require Weapon
require %game.utils.utils_common
require %appGame.wtoai.wto_ai_math_common

// World direction of the first real primary weapon's barrel; false when the unit has none.
[never_inline]
def public wto_pose_gun_dir(unit : Unit const?; var outDir : float3&) : bool
  if unit == null || unit.weap == null
    return false
  var sampled = false
  get_weapons_by_trigger_group(unit.weap.Weapons, WeaponTriggerGroups.TRIGGER_GROUP_PRIMARY) <| $(weapons : array<Weapon const? const> const#)
    for weapon in weapons
      if weapon == null || weapon.isDummyGun
        continue
      var gunTm : float3x4
      weapon_calcShootTm(weapon, unit.unitTm, gunTm)
      if wto_is_finite3(gunTm[0]) && length_sq(gunTm[0]) > 0.25
        outDir = normalize(gunTm[0])
        sampled = true
        return
  return sampled
