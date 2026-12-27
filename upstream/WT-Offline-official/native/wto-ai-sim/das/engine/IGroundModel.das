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
  inactive : bool = false

[safe_when_uninitialized]
struct RearmOnField
  rearmTime : float = 0.0
  isRearmAllowedByMission : bool = false

[safe_when_uninitialized]
struct IGroundModel
  bodyBoundingBox : BBox3
  engineRelativeRPM : float = 0.0
  isShooting : bool = false
  hasMissilesInFlight : bool = false
  useSearchRadar : bool = false
  mayTargetAAA : bool = false
  maxNumAttackersPerTargetGroupIdx : int = -1
  maxNumAttackersPerTarget : int = 0
  rearmOnField : RearmOnField
  moveSys : MoveSystem?

def as_gm(unit) : IGroundModel?
  return null

def set_check_visibility_target(var gm : IGroundModel&; enable : bool)
  pass

def set_ignore_stop_for_fire(var gm : IGroundModel&; enable : bool)
  pass

def set_search_radar_enabled(var gm : IGroundModel&; enable : bool)
  gm.useSearchRadar = enable

def set_gun_properties_from_mission(var gm : IGroundModel&; group : int; reset : bool;
                                    aimMaxDist, aimMinDist, attackMaxDist, attackMinHeight, attackMaxHeight : float)
  pass
