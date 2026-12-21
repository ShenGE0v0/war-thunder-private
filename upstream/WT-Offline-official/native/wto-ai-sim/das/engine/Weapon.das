// Simulator stand-in for the engine's Weapon module: the weapon types the live runtime compiler
// check reads. The simulator's own battle does not drive stock weapons, so lists are empty.
options indenting = 2
module Weapon shared public

require math
require strings
require DagorMath
require PropsManager

enum WeaponTriggerGroups
  TRIGGER_GROUP_PRIMARY
  TRIGGER_GROUP_SECONDARY
  TRIGGER_GROUP_SPECIAL_GUN
  TRIGGER_GROUP_COAXIAL_GUN
  TRIGGER_GROUP_MACHINE_GUN

[safe_when_uninitialized]
struct WTBulletSet
  bulletsCartridge : int = 0
  initialBulletsCount : int = 0
  bulletsCount : int = 0
  bulletsBorn : int = 0
  bullet : array<PropsId?>
  modificationId : int = 0

[safe_when_uninitialized]
struct WTGunProperties
  bulletSets : array<WTBulletSet>

[safe_when_uninitialized]
struct WTGun
  isInoperable : bool = false
  isReadyToShoot : bool = false
  loadedBulletType : uint8 = 0u8
  selectedBulletType : uint8 = 0u8
  currentLoadedAmmoCount : int = 0
  properties : WTGunProperties
  currentBulletSet : WTBulletSet

[safe_when_uninitialized]
struct WeaponProps
  launcher : bool = false

[safe_when_uninitialized]
struct Weapon
  isDummyGun : bool = false
  turretNo : int = 0
  prop : WeaponProps
  countBullets : int = 0

[safe_when_uninitialized]
struct WTTurret
  triggerGroupNo : int = 0
  triggerNo : int = 0
  weaponIndex : int = 0
  currentState : WTTurretState
  yawLim : float = 0.0
  pitchLim : float = 0.0

[safe_when_uninitialized]
struct WTTurretState
  yaw : float = 0.0
  pitch : float = 0.0

[safe_when_uninitialized]
struct WeaponsHolder
  count : int = 0

[safe_when_uninitialized]
struct WeaponSystem
  Weapons : WeaponsHolder
  turret : array<WTTurret>

def foreach_primary_gun(weapons : WeaponsHolder; blk : block<(var weapon : Weapon?) : void>)
  pass

def get_weapon(weapons : WeaponsHolder; triggerNo, weaponIndex : int) : Weapon?
  return null

def get_weapon(weapons : WeaponsHolder; index : int) : Weapon?
  return null

def get_weapons_by_trigger_group(weapons : WeaponsHolder; group : WeaponTriggerGroups;
                                 blk : block<(weapons : array<Weapon const? const> const#) : void>)
  pass

def as_gun(weapon) : WTGun?
  return null

def weapon_calcShootTm(weapon; unitTm : float3x4 const&; var outTm : float3x4&)
  outTm = unitTm

def updateWeaponAnims(var ws : WeaponSystem&; frameTime, dtStep : float; var pos : float3&)
  pass