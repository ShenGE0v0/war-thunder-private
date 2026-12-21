// Simulator stand-in for the engine's IGroundModel module: the ground-model facts the live AI
// reads (hull box, engine RPM, firing state, move system). The compile-check stubs own no unit.
options indenting = 2
module IGroundModel shared public

require math
require DagorMath
require Unit

[safe_when_uninitialized]
struct MoveSystem
  isActive : bool = false

[safe_when_uninitialized]
struct IGroundModel
  bodyBoundingBox : BBox3
  engineRelativeRPM : float = 0.0
  isShooting : bool = false
  hasMissilesInFlight : bool = false
  moveSys : MoveSystem?

def as_gm(unit) : IGroundModel?
  return null

def set_check_visibility_target(var gm : IGroundModel&; enable : bool)
  pass

def set_ignore_stop_for_fire(var gm : IGroundModel&; enable : bool)
  pass
