// Ground missile fire control for independent launchers and gun-launched secondary rounds.
// The loaded projectile selects the launch mode and every ready barrel keeps its safety check.
options indenting = 2
options no_global_heap = true
module wto_ai_fire_atgm_common shared

require ecs
require math
require DagorMath
require DagorDataBlock
require DagorSystem
require Mission
require Unit
require Weapon
require %game.utils.utils_common
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_world_common
require %appGame.wtoai.wto_ai_estimate_common
require %appGame.wtoai.wto_ai_traverse_common
require %appGame.wtoai.wto_ai_fire_checks_common
require %appGame.wtoai.wto_ai_fire_budget_common
require %appGame.wtoai.wto_ai_weapon_profile_common
require %appGame.wtoai.wto_ai_missile_types_common

[safe_when_uninitialized]
struct public WtoMissileAim
  direction : float3 = float3(1.0, 0.0, 0.0)
  sharedYaw : bool = false
  sharedPitch : bool = false

[safe_when_uninitialized]
struct private WtoMissileMount
  muzzle : float3 = float3(0.0, 0.0, 0.0)
  shell : WtoShellProfile = WtoShellProfile()

[safe_when_uninitialized]
struct private WtoMissileGroup
  mounts : WtoMissileMount[16]
  count : int = 0
  loaded : int = 0
  triggerMask : uint64 = uint64(0)
  blocked : bool = false
  needsLock : bool = false
  needsGuidance : bool = false

[never_inline]
def private wto_atgm_query_lock(eid : EntityId; group : WeaponTriggerGroups; wantOn : bool;
                                launch : bool = false; triggers : uint64 = uint64(0)) : int
  var state = -1
  using() <| $(var blk : DataBlock)
    add(blk, "eid", "{uint(eid)}")
    add(blk, "group", "{int(group)}")
    if launch
      add(blk, "launchForMs", "{int(WTO_AI_TACTICS_TICK_SEC * 1000.0)}")
      add(blk, "triggers", "{triggers}")
    else
      add(blk, "want", wantOn ? "1" : "0")
    call_mission_action("wtoAtgmLock", blk)
    state = datablock_getInt(blk, launch ? "queued" : "state", -1)
  return state

def private wto_release_seeker(eid : EntityId; group : WeaponTriggerGroups; var state : WtoMissileState&)
  if state.lockActive
    let _result = wto_atgm_query_lock(eid, group, false)
    state.lockActive = false
    state.lockState = 0
  state.lockTarget = INVALID_ENTITY_ID

[never_inline]
def public wto_fire_atgm_release_lock(var slot : WtoBotSlot&)
  wto_release_seeker(slot.eid, WeaponTriggerGroups.TRIGGER_GROUP_SPECIAL_GUN, slot.trigger.specialMissile)
  wto_release_seeker(slot.eid, WeaponTriggerGroups.TRIGGER_GROUP_SECONDARY, slot.trigger.secondaryMissile)

def private wto_atgm_aim_pt(now : float; slot : WtoBotSlot const&) : float3
  let since = clamp(now - slot.perceive.lastSeenAt, 0.0, WTO_AI_EST_AIM_EXTRAP_MAX_SEC)
  return slot.perceive.visibleAimPt + wto_est_target_vel(slot.perceive) * since

def private wto_atgm_check_group(trigger : int) : int
  if trigger == int(WeaponTriggerGroups.TRIGGER_GROUP_SPECIAL_GUN)
    return WTO_FIRE_CHECK_MISSILE
  return trigger == int(WeaponTriggerGroups.TRIGGER_GROUP_SECONDARY) ? WTO_FIRE_CHECK_SECONDARY : -1

def private wto_legacy_launcher_guidance(spec : WtoVehicleSpec const&) : int
  return !spec.hasAtgm ? WTO_GUIDANCE_NONE : (spec.specialAtgmOptical ? WTO_GUIDANCE_LOCK : WTO_GUIDANCE_SACLOS)

def private wto_atgm_range(rangeM : float) : float
  return rangeM > 0.0 ? min(rangeM, WTO_AI_FC_MAX_RANGE_M) : WTO_AI_FC_MAX_RANGE_M

def private wto_atgm_shared_axes(direction : float3; aimed : bool; mount : WtoMountFire const&; var aim : WtoMissileAim&)
  // A zero-width axis follows the main turret even when the other axis has its own servo.
  let yaw = mount.traverse.yaw
  let pitch = mount.traverse.pitch
  aim.sharedYaw = !aimed || yaw.y <= yaw.x
  aim.sharedPitch = !aimed || (!mount.traverse.hasPitchTable && pitch.y <= pitch.x)
  aim.direction = direction

// Prepare both missile groups before the regular auxiliary aiming pass.
[never_inline]
def public wto_fire_atgm_aim(var unit : Unit?; className : string; now, dt : float; engage, guiding : bool;
                             var slot : WtoBotSlot&; var aim : WtoMissileAim&) : bool
  var changed = false
  let aimPt = wto_atgm_aim_pt(now, slot)
  if !WTO_AI_FC_AUX_ENABLED || !slot.spec.hasAtgm
    return false
  for tIdx, turret in iter_range(unit.weap.turret), unit.weap.turret
    let checkGroup = wto_atgm_check_group(int(turret.triggerGroupNo))
    if checkGroup < 0 || tIdx >= length(slot.fire.mounts)
      continue
    let active = guiding && slot.fire.saclosGroup == checkGroup
    if !engage && !active
      continue
    let weapon = get_weapon(unit.weap.Weapons, int(turret.triggerNo), int(turret.weaponIndex))
    if weapon == null || weapon.isDummyGun
      continue
    var gun = as_gun(weapon)
    assume mount = slot.fire.mounts[tIdx]
    var isMissile = false
    var ready = false
    if gun != null && !gun.isInoperable
      let profiled = wto_mount_load_shell(unit, className, tIdx, gun, mount)
      if checkGroup == WTO_FIRE_CHECK_SECONDARY && mount.missileSets != 0u
        wto_mount_select_missile(gun, mount)
      isMissile = profiled && mount.shell.guidance != WTO_GUIDANCE_NONE
      ready = gun.isReadyToShoot
    elif gun == null && weapon.prop.launcher && checkGroup == WTO_FIRE_CHECK_MISSILE
      isMissile = wto_legacy_launcher_guidance(slot.spec) != WTO_GUIDANCE_NONE
      ready = weapon.countBullets > 0
    if !active && !isMissile
      continue
    var gunTm : float3x4
    weapon_calcShootTm(weapon, unit.unitTm, gunTm)
    let point = active ? slot.fire.saclosAimPt : aimPt
    let delta = point - gunTm[3]
    let rangeLimit = wto_atgm_range(gun == null ? slot.spec.maxWeaponRangeM : mount.shell.rangeM)
    if length_sq(delta) <= 1.0e-4
      continue
    if !active && length_sq(delta) > rangeLimit * rangeLimit
      continue
    let direction = normalize(delta)
    let aimed = wto_aim_aux_mount(unit, className, tIdx, dt, direction, gunTm[0], length_sq(gunTm[0]) > 0.25, mount)
    changed = changed || aimed
    if active || (!guiding && ready && !aim.sharedYaw && !aim.sharedPitch)
      wto_atgm_shared_axes(direction, aimed, mount, aim)
  return changed

def private wto_atgm_on_target(dir, delta : float3; guidance : int) : bool
  if !wto_is_finite3(dir) || length_sq(dir) <= 0.25 || length_sq(delta) <= 1.0e-4
    return false
  let want = normalize(delta)
  let actual = normalize(dir)
  if guidance == WTO_GUIDANCE_LOCK
    let h = wto_xz_normalize(want, float3(1.0, 0.0, 0.0))
    let a = wto_xz_normalize(actual, h)
    return acos(clamp(dot(a, h), -1.0, 1.0)) * WTO_RAD_TO_DEG <= max(12.0, WTO_AI_FC_ATGM_AIM_SLACK_DEG)
  return acos(clamp(dot(actual, want), -1.0, 1.0)) * WTO_RAD_TO_DEG <= WTO_AI_FC_ATGM_AIM_SLACK_DEG

[never_inline]
def private wto_atgm_scan(unit : Unit const?; group : WeaponTriggerGroups; aimPt : float3;
                          slot : WtoBotSlot const&; var shot : WtoMissileGroup&)
  get_weapons_by_trigger_group(unit.weap.Weapons, group) <| $(weapons : array<Weapon const? const> const#)
    for i in range(length(weapons))
      assume weapon = weapons[i]
      if weapon == null || weapon.isDummyGun
        continue
      let gun = as_gun(weapon)
      let turret = int(weapon.turretNo)
      var ammo = 0
      var ready = false
      var shell = WtoShellProfile()
      if gun != null && !gun.isInoperable
        ammo = max(max(gun.currentBulletSet.bulletsCount, weapon.countBullets), int(gun.currentLoadedAmmoCount))
        ready = gun.isReadyToShoot
        if turret >= 0 && turret < length(slot.fire.mounts) && slot.fire.mounts[turret].shellValid
          shell = slot.fire.mounts[turret].shell
          ammo = wto_mount_missile_rounds(gun, slot.fire.mounts[turret], ammo)
      elif gun == null && weapon.prop.launcher && group == WeaponTriggerGroups.TRIGGER_GROUP_SPECIAL_GUN
        ammo = weapon.countBullets
        ready = ammo > 0
        shell.guidance = wto_legacy_launcher_guidance(slot.spec)
        shell.speedMps = WTO_AI_FC_ATGM_SPEED_MPS
        shell.rangeM = slot.spec.maxWeaponRangeM
      if shell.guidance != WTO_GUIDANCE_NONE
        shot.loaded += max(0, ammo)
      if !ready
        continue
      if shell.guidance == WTO_GUIDANCE_NONE || ammo <= 0 || shot.count >= length(shot.mounts)
        shot.blocked = true
        continue
      var gunTm : float3x4
      weapon_calcShootTm(weapon, unit.unitTm, gunTm)
      let delta = aimPt - gunTm[3]
      let rangeLimit = wto_atgm_range(shell.rangeM)
      if length_sq(delta) > rangeLimit * rangeLimit || !wto_atgm_on_target(gunTm[0], delta, shell.guidance)
        shot.blocked = true
        continue
      shot.mounts[shot.count].muzzle = gunTm[3]
      shot.mounts[shot.count].shell = shell
      shot.count++
      let trigNo = turret >= 0 && turret < length(unit.weap.turret) ? int(unit.weap.turret[turret].triggerNo) : int(group)
      if trigNo >= 0 && trigNo < 64
        shot.triggerMask |= uint64(1) << uint64(trigNo)
      shot.needsLock = shot.needsLock || shell.guidance == WTO_GUIDANCE_LOCK
      shot.needsGuidance = shot.needsGuidance || shell.guidance == WTO_GUIDANCE_SACLOS

[never_inline]
def private wto_atgm_locked(now : float; group : WeaponTriggerGroups; slot : WtoBotSlot const&; var state : WtoMissileState&) : bool
  let target = slot.perceive.targetEid
  if state.lockTarget != target
    let releasing = state.lockActive
    wto_release_seeker(slot.eid, group, state)
    state.lockTarget = target
    if releasing
      state.lockCheckAt = now
      return false
  if now - state.lockCheckAt >= WTO_AI_TACTICS_TICK_SEC
    let next = wto_atgm_query_lock(slot.eid, group, true)
    if WTO_AI_TRACE_ENABLED && (next != state.lockState || state.lockCheckAt < 0.0)
      print("WTO_AI|ATGM_LOCK|eid={slot.eid}|tgt={target}|group={int(group)}|state={next}\n")
    state.lockCheckAt = now
    state.lockState = next
    state.lockActive = next >= 0
  return state.lockState == 64

[never_inline]
def private wto_atgm_safe(world : WtoWorldSnap const&; unit : Unit const?; aimPt : float3;
                          slot : WtoBotSlot const&; shot : WtoMissileGroup const&) : bool
  for i in range(shot.count)
    assume mount = shot.mounts[i]
    let line = normalize(aimPt - mount.muzzle)
    var blockCode = WTO_BLOCK_NONE
    if wto_fire_check_guided_line(world, unit.pos, slot, mount.muzzle, line, aimPt, mount.shell, blockCode) != WTO_DENY_OK
      return false
  return true

[never_inline]
def private wto_atgm_fire_group(world : WtoWorldSnap const&; var unit : Unit?; now : float; aimPt : float3;
                                group : WeaponTriggerGroups; slotIndex : int; var slot : WtoBotSlot&;
                                var state : WtoMissileState&; var fireBudget : WtoFireBudget&)
  var shot = WtoMissileGroup()
  wto_atgm_scan(unit, group, aimPt, slot, shot)
  if state.awaitingRound && shot.loaded < state.previousCount
    state.awaitingRound = false
    slot.trigger.atgmShots++
    if WTO_AI_TRACE_ENABLED
      let mode = state.lastLaunchWasLock ? "opt" : "saclos"
      print("WTO_AI|ATGM|t={now}|eid={slot.eid}|group={int(group)}|left={shot.loaded}|mode={mode}\n")
  if shot.count == 0 || shot.blocked
    wto_release_seeker(slot.eid, group, state)
    return
  if shot.needsGuidance && now < slot.fire.missileInFlightUntil
    return
  if shot.needsLock && !wto_atgm_locked(now, group, slot, state)
    return
  if now - state.lastLaunchAt < WTO_AI_FC_MIN_SHOT_INTERVAL_SEC
    return
  let checkGroup = wto_atgm_check_group(int(group))
  if !wto_fire_budget_take(slotIndex, checkGroup, slot, fireBudget, true)
    return
  if !wto_atgm_safe(world, unit, aimPt, slot, shot)
    return
  if shot.needsLock
    // The stock controller transfers its seeker target to the missile during the launch.
    state.lastLaunchAt = now
    if wto_atgm_query_lock(slot.eid, group, true, true, shot.triggerMask) != 1
      if WTO_AI_TRACE_ENABLED
        print("WTO_AI|ATGM_LAUNCH_DEFERRED|eid={slot.eid}|group={int(group)}\n")
      return
  else
    unit_single_shot(unit, int(group))
  state.previousCount = shot.loaded
  state.awaitingRound = true
  state.lastLaunchAt = now
  state.lastLaunchWasLock = shot.needsLock
  if shot.needsLock
    state.lockState = 0
    state.lockCheckAt = now
  if shot.needsGuidance
    let dist = length(aimPt - shot.mounts[0].muzzle)
    slot.fire.missileInFlightUntil = now + min(8.0, dist / shot.mounts[0].shell.speedMps + 0.6)
    slot.fire.saclosGroup = checkGroup
    slot.fire.saclosTargetEid = slot.perceive.targetEid
    slot.fire.saclosAimPt = aimPt

[never_inline]
def public wto_fire_atgm_update(world : WtoWorldSnap const&; var unit : Unit?; now : float;
                                slotIndex : int; var slot : WtoBotSlot&; var fireBudget : WtoFireBudget&)
  if !WTO_AI_FC_AUX_ENABLED || !slot.spec.hasAtgm
    return
  let aimPt = wto_atgm_aim_pt(now, slot)
  var special = slot.trigger.specialMissile
  wto_atgm_fire_group(world, unit, now, aimPt, WeaponTriggerGroups.TRIGGER_GROUP_SPECIAL_GUN,
    slotIndex, slot, special, fireBudget)
  slot.trigger.specialMissile = special
  var secondary = slot.trigger.secondaryMissile
  wto_atgm_fire_group(world, unit, now, aimPt, WeaponTriggerGroups.TRIGGER_GROUP_SECONDARY,
    slotIndex, slot, secondary, fireBudget)
  slot.trigger.secondaryMissile = secondary
