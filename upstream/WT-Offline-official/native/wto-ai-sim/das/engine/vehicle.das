// Simulator stand-in for the engine's vehicle module: the physics actor and its control state
// that the live drive actuator writes. The compile-check stubs never move a vehicle.
options indenting = 2
module vehicle shared public

require math

enum EGroundControlAxis
  GCA_THROTTLE
  GCA_STEERING
  GCA_BRAKE_LEFT
  GCA_BRAKE_RIGHT
  GCA_CLUTCH
  GCA_HAND_BRAKE

[safe_when_uninitialized]
struct GroundControlState
  isAutomatic : bool = false
  cruise : int = 0
  throttle : float = 0.0
  steering : float = 0.0
  brakeLeft : float = 0.0
  brakeRight : float = 0.0
  clutch : float = 0.0
  handBrake : float = 0.0

def ground_control_state_setAutomaticTransmission(var st : GroundControlState&; on : bool)
  st.isAutomatic = on

def ground_control_state_setCruiseControl(var st : GroundControlState&; mode : int8)
  st.cruise = int(mode)

def ground_control_state_setAxisValue(var st : GroundControlState&; axis : EGroundControlAxis; value : float)
  if axis == EGroundControlAxis.GCA_THROTTLE
    st.throttle = value
  elif axis == EGroundControlAxis.GCA_STEERING
    st.steering = value
  elif axis == EGroundControlAxis.GCA_BRAKE_LEFT
    st.brakeLeft = value
  elif axis == EGroundControlAxis.GCA_BRAKE_RIGHT
    st.brakeRight = value
  elif axis == EGroundControlAxis.GCA_CLUTCH
    st.clutch = value
  else
    st.handBrake = value

def ground_control_state_getAxisValue(st : GroundControlState const&; axis : EGroundControlAxis) : float
  if axis == EGroundControlAxis.GCA_THROTTLE
    return st.throttle
  if axis == EGroundControlAxis.GCA_STEERING
    return st.steering
  if axis == EGroundControlAxis.GCA_BRAKE_LEFT
    return st.brakeLeft
  if axis == EGroundControlAxis.GCA_BRAKE_RIGHT
    return st.brakeRight
  if axis == EGroundControlAxis.GCA_CLUTCH
    return st.clutch
  return st.handBrake

[safe_when_uninitialized]
struct VehicleDamageState
  allowMoveControl : bool = true
  engineReadyness : float = 1.0
  driverReadyness : float = 1.0
  trackLBroken : bool = false
  trackRBroken : bool = false

[safe_when_uninitialized]
struct VehiclePhysCurrentState
  damageState : VehicleDamageState

[safe_when_uninitialized]
struct VehiclePhysState
  producedCT : GroundControlState
  appliedCT : GroundControlState
  currentState : VehiclePhysCurrentState
  trackWidth : float = 0.0
  haveSeparateBrakes : bool = false

[safe_when_uninitialized]
struct PhysEdit
  dummy : int = 0

[safe_when_uninitialized]
struct VehiclePhysActor
  physEdit : PhysEdit?
  phys : VehiclePhysState

def vehicle_actor_set_allow_move_control(var actor : VehiclePhysActor&; allow : bool)
  actor.phys.currentState.damageState.allowMoveControl = allow

def vehicle_phys_getCurrentStateVelocity(phys : VehiclePhysState const&) : float3
  return float3(0.0, 0.0, 0.0)