// Chassis drive actuator: translates `WtoDriveCmd` into closed-loop `VehiclePhysActor` axes
// (throttle, steering, brakes, auto-transmission) with space-aware 3-point turns, smooth
// reverse control, and a dead-echo watchdog. Speed limits for corners and obstacles come from
// the navigation layer through the command; heading error alone slows the vehicle here.
options indenting = 2
options no_global_heap = true
module wto_ai_drive_common shared

require ecs
require math
require DagorMath
require DagorDataBlock
require DagorSystem
require Mission
require Unit
require IGroundModel
require vehicle
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_nav_types_common
require %appGame.wtoai.wto_ai_follow_common
require %appGame.wtoai.wto_ai_slots_common
require %appGame.wtoai.wto_ai_drive_axes_common

[never_inline]
def public wto_drive_announce_script_ready() : bool
  let own = (WTO_AI_ENABLED && WTO_AI_LAYER_NAVIGATION && WTO_AI_NAV_DRIVE_MODE == "vehicle_phys") ? "1" : "0"
  var pve = false
  using() <| $(var blk : DataBlock)
    add(blk, "customDrive", own)
    call_mission_action("wtoGroundAiScriptReady", blk)
    pve = datablock_getInt(blk, "pveMode", 0) != 0
  return pve

[never_inline]
def private wto_drive_request_control(eid : EntityId) : bool
  var ownsDrive = false
  using() <| $(var blk : DataBlock)
    add(blk, "eid", "{uint(eid)}")
    call_mission_action("wtoGroundAiDriveControl", blk)
    ownsDrive = datablock_getInt(blk, "ownsDrive", 0) != 0
  return ownsDrive

// Frees the unit's bot slot (MoveSystem.inactive stays engine-managed for engine audio).
[never_inline]
def public wto_drive_forget_bot(var bots : WtoBotSlot[64]&; eid : EntityId) : bool
  return wto_slots_forget(bots, eid)

// Clears all bot slots on mission reset.
[never_inline]
def public wto_drive_reset_bots(var bots : WtoBotSlot[64]&)
  wto_slots_reset_all(bots)

[never_inline]
def private wto_set_phys_axes(var actor : VehiclePhysActor&; thr, str, brk, handBrk : float)
  actor.phys.producedCT |> ground_control_state_setAutomaticTransmission(true)
  actor.phys.producedCT |> ground_control_state_setCruiseControl(int8(0))
  actor.phys.producedCT |> ground_control_state_setAxisValue(EGroundControlAxis.GCA_THROTTLE, clamp(thr, -1.0, 1.0))
  actor.phys.producedCT |> ground_control_state_setAxisValue(EGroundControlAxis.GCA_STEERING, clamp(str, -1.0, 1.0))
  actor.phys.producedCT |> ground_control_state_setAxisValue(EGroundControlAxis.GCA_BRAKE_LEFT, clamp(brk, 0.0, 1.0))
  actor.phys.producedCT |> ground_control_state_setAxisValue(EGroundControlAxis.GCA_BRAKE_RIGHT, clamp(brk, 0.0, 1.0))
  actor.phys.producedCT |> ground_control_state_setAxisValue(EGroundControlAxis.GCA_CLUTCH, 0.0)
  actor.phys.producedCT |> ground_control_state_setAxisValue(EGroundControlAxis.GCA_HAND_BRAKE, clamp(handBrk, 0.0, 1.0))

[never_inline]
def private wto_check_echo_watchdog(unitMissionName : string; var actor : VehiclePhysActor&;
                                    dt : float; var slot : WtoBotSlot&) : bool
  assume st = slot.drive
  let appThr = ground_control_state_getAxisValue(actor.phys.appliedCT, EGroundControlAxis.GCA_THROTTLE)
  let appStr = ground_control_state_getAxisValue(actor.phys.appliedCT, EGroundControlAxis.GCA_STEERING)
  let wantsThrottle = abs(st.prevThr) >= 0.35
  let wantsSteering = abs(st.prevStr) >= 0.45
  let throttleEchoed = !wantsThrottle || abs(appThr) >= 0.05
  let steeringEchoed = !wantsSteering || abs(appStr) >= 0.05
  if !throttleEchoed || !steeringEchoed
    st.deadEchoSec += clamp(dt, 0.0, 0.15)
    if st.deadEchoSec >= WTO_AI_NAV_DEAD_ECHO_SEC
      if !st.failLogged
        print("WTO_AI|PHYS_STALL|actor={unitMissionName}|eid={uint(slot.eid)}\n")
      return false
  else
    st.deadEchoSec = 0.0
  return true

[never_inline]
def private wto_drive_is_immobilized(actor : VehiclePhysActor const&) : bool
  assume dmg = actor.phys.currentState.damageState
  return (!dmg.allowMoveControl || dmg.engineReadyness <= 0.0 ||
          dmg.driverReadyness <= 0.0 || (dmg.trackLBroken && dmg.trackRBroken))

[never_inline]
def private wto_drive_halt_on_failure(var actor : VehiclePhysActor&;
                                      var slot : WtoBotSlot&; reason : string)
  assume st = slot.drive
  if !st.failLogged
    st.failLogged = true
    print("WTO_AI|DRIVE_FAIL|eid={uint(slot.eid)}|reason={reason}\n")
  st.prevThr = 0.0
  st.prevStr = 0.0
  st.deadEchoSec = 0.0
  wto_set_phys_axes(actor, 0.0, 0.0, 1.0, 1.0)

[never_inline]
def private wto_ensure_phys_owner(gm : IGroundModel const?; var actor : VehiclePhysActor&;
                                  var slot : WtoBotSlot&) : bool
  assume st = slot.drive
  if gm == null || gm.moveSys == null
    return false
  if !st.routeBOwned
    if !wto_drive_request_control(slot.eid)
      return false
    slot.spec.isTracked = actor.phys.trackWidth > 0.01
    slot.spec.canPivot = slot.spec.canPivot && slot.spec.isTracked && actor.phys.haveSeparateBrakes
    st.routeBOwned = true
  return true

// Holds a stationary deployed vehicle (e.g. a parked split SAM FCS) completely still without
// throttle twitching, steering jitter, or dead-echo faults so its radar never folds back up.
[never_inline]
def public wto_drive_park_phys(var gm : IGroundModel?; var actor : VehiclePhysActor&; var slot : WtoBotSlot&)
  if actor.physEdit == null
    return
  assume st = slot.drive
  st.prevThr = 0.0
  st.prevStr = 0.0
  st.deadEchoSec = 0.0
  st.failLogged = false
  let vel = vehicle_phys_getCurrentStateVelocity(actor.phys)
  if length_sq(vel) <= 0.04
    if gm != null && gm.moveSys != null
      gm.moveSys.inactive = true
    wto_set_phys_axes(actor, 0.0, 0.0, 1.0, 1.0)
    vehicle_actor_set_allow_move_control(actor, false)
  else
    vehicle_actor_set_allow_move_control(actor, true)
    wto_set_phys_axes(actor, 0.0, 0.0, 1.0, 1.0)

[never_inline]
def public wto_drive_step_phys(var unit : Unit?; unitMissionName : string;
                               gm : IGroundModel const?; var actor : VehiclePhysActor&;
                               dt, now : float; var slot : WtoBotSlot&)
  if unit == null || actor.physEdit == null
    return
  if !wto_ensure_phys_owner(gm, actor, slot)
    return
  if !slot.driveCmd.valid || (!slot.order.valid && !WTO_AI_LAYER_TACTICS)
    wto_drive_halt_on_failure(actor, slot, "invalid_drive_cmd")
    return
  if now > slot.nextNavAt + WTO_AI_NAV_TICK_SEC * 2.0
    wto_drive_halt_on_failure(actor, slot, "stale_nav_tick")
    return
  let immobile = wto_drive_is_immobilized(actor)
  slot.tactics.immobilized = immobile
  if immobile
    slot.drive.prevThr = 0.0
    slot.drive.prevStr = 0.0
    slot.drive.deadEchoSec = 0.0
    wto_set_phys_axes(actor, 0.0, 0.0, 1.0, 1.0)
    return
  if !wto_check_echo_watchdog(unitMissionName, actor, dt, slot)
    wto_drive_halt_on_failure(actor, slot, "dead_echo")
    return
  slot.drive.failLogged = false
  vehicle_actor_set_allow_move_control(actor, true)
  let fwd = wto_xz_normalize(unit.unitTm[0], float3(1.0, 0.0, 0.0))
  wto_drive_track_motion(now, fwd, vehicle_phys_getCurrentStateVelocity(actor.phys), slot.drive)
  var thr = 0.0
  var str = 0.0
  var brk = 0.0
  var hand = 0.0
  wto_drive_axes(fwd, unit.vel, slot, thr, str, brk, hand)
  wto_set_phys_axes(actor, thr, str, brk, hand)
