// The simulator's fire control, in place of the game's wto_ai_fire_common: the same decisions
// (wto_ai_fire_decide_common, wto_ai_fire_permit_common, wto_ai_fire_checks_common) on a simulated
// gun. Order per frame: weapon state -> where to aim -> turret turns at the class's speed -> the
// hull helps a gun out of its yaw arc -> permission -> barrel check -> shot. The runner then hands
// a fired shot to the engagement model (sim_combat).
options indenting = 2
module sim_fire shared public

require math
require ecs
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_fire_decide_common
require %appGame.wtoai.wto_ai_fire_permit_common
require %appGame.wtoai.wto_ai_fire_budget_common
require %appGame.wtoai.wto_ai_fire_checks_common
require %wtosim.sim_tuning
require %wtosim.sim_vehicle

// The live barrel, as the game samples it before perception.
def sim_fire_sample_sight(v : SimVehicle; var fc : WtoFireState)
  fc.hasBarrelSight = true
  fc.barrelSight = sim_vehicle_gun_dir(v)

// Readiness, reload, ammunition and the loaded shell of the simulated gun. It always carries its
// best anti-armour shell (the game's fire control may load a soft one for light targets).
def private weapon_state(v : SimVehicle; var fc : WtoFireState)
  fc.turretNo = 0
  fc.traverseTurretNo = 0
  fc.gunDamaged = false
  fc.gunReady = v.hasGun && v.reloadLeft <= 0.0 && v.ammo > 0
  fc.reloading = v.hasGun && !fc.gunReady && v.ammo > 0 && !v.isAutocannon
  fc.ammoRemaining = v.hasGun ? v.ammo : -1
  fc.loadedBulletIdx = v.shellIdx
  assume shell = v.spec.shells[v.shellIdx]
  fc.activeSpeedMps = shell.speedMps
  fc.activeDragCx = shell.dragCx
  fc.activeMassKg = shell.massKg
  fc.activeCaliberM = shell.caliberM
  fc.activeIsApfsds = shell.isApfsds
  fc.servoInit = true
  if fc.pendingShotConfirm
    fc.shotCount++
    fc.pendingShotConfirm = false

// A gun with a limited yaw arc asks the hull to turn when the target lies outside it.
def private hull_aim(v : SimVehicle; active : bool; wishDir : float3; var slot : WtoBotSlot)
  assume fc = slot.fire
  var target = INVALID_ENTITY_ID
  fc.mountCanAim = true
  if active && sim_vehicle_yaw_blocked(v, wishDir)
    fc.mountCanAim = false
    target = slot.perceive.targetEid
    fc.hullAimDir = wto_xz_normalize(wishDir, sim_vehicle_fwd(v))
  if target != fc.hullAimTarget
    slot.nextNavAt = 0.0
  fc.hullAimTarget = target
  fc.hullAimForPitch = false

// Permission, the barrel check and the shot; true when the gun fired.
def private try_shoot(world : WtoWorldSnap; var vs : array<SimVehicle>; vi : int; now, distXZ : float;
                      muzzle, aimPt, liveDir, wishDir : float3; slotIndex : int; var slot : WtoBotSlot;
                      var budget : WtoFireBudget) : bool
  let speed = abs(vs[vi].speed)
  var started = false
  if !wto_permit_primary(world, now, distXZ, speed, vs[vi].pos, liveDir, wishDir, slotIndex, slot, budget, started)
    return false
  var shell = vs[vi].spec.shells[vs[vi].shellIdx]
  shell.speedMps = slot.fire.activeSpeedMps
  var blk = WTO_BLOCK_NONE
  let res = wto_fire_check_barrel(world, vs[vi].pos, sim_vehicle_vel(vs[vi]), slot, muzzle, liveDir, aimPt, shell, !slot.spec.isAutocannon, blk)
  if res != WTO_DENY_OK
    wto_permit_log_deny(now, distXZ, res, blk, slot)
    return false
  vs[vi].reloadLeft = vs[vi].fireInterval
  vs[vi].ammo--
  vs[vi].lastShotAt = now
  wto_permit_note_shot(now, distXZ, speed, started, slot)
  return true

// One frame of vehicle `vi`'s fire control; true when it fired at slot.perceive.targetEid.
def sim_fire_update(world : WtoWorldSnap; var vs : array<SimVehicle>; vi : int; now, dt : float;
                    slotIndex : int; var slot : WtoBotSlot; var budget : WtoFireBudget) : bool
  vs[vi].reloadLeft = max(0.0, vs[vi].reloadLeft - dt)
  if !WTO_AI_LAYER_FIRE_CONTROL
    return false
  let wasReloading = slot.fire.reloading
  weapon_state(vs[vi], slot.fire)
  if wasReloading && !slot.fire.reloading && slot.fire.gunReady
    slot.nextTacticsAt = now
    slot.nextNavAt = now
  let hFwd = vs[vi].fwd3
  let engage = wto_fire_has_engagement(slot)
  let distXZ = sqrt(wto_xz_dist_sq(vs[vi].pos, slot.perceive.knownPos))
  var wishDir = hFwd
  let muzzle0 = sim_vehicle_muzzle(vs[vi])
  var aimPt = muzzle0
  let distToTgt = wto_fire_decide_aim(world, now, engage, muzzle0, vs[vi].pos, sim_vehicle_vel(vs[vi]), hFwd, slot, aimPt, wishDir)
  sim_vehicle_servo(vs[vi], wishDir, dt)
  let muzzle = sim_vehicle_muzzle(vs[vi])
  let liveDir = sim_vehicle_gun_dir(vs[vi])
  sim_fire_sample_sight(vs[vi], slot.fire)
  let maxRange = min(WTO_AI_FC_MAX_RANGE_M, max(200.0, slot.spec.maxWeaponRangeM))
  let canEngage = engage && distToTgt <= maxRange
  hull_aim(vs[vi], canEngage, wishDir, slot)
  if !canEngage
    wto_fire_hold(slot)
    return false
  return try_shoot(world, vs, vi, now, distXZ, muzzle, aimPt, liveDir, wishDir, slotIndex, slot, budget)
