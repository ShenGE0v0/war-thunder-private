// Simulator stand-in for the engine's HeavyVehicleModel module: the top speed the live AI clamps
// its own to. The compile-check stubs own no unit.
options indenting = 2
module HeavyVehicleModel shared public

require Unit

[safe_when_uninitialized]
struct HeavyVehicleModel
  getMaxSpeed : float = 0.0

def as_hv(unit) : HeavyVehicleModel?
  return null