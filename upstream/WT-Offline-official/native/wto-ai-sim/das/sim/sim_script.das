// Scenario-controlled driving (sim_scenario "control": "route"): the vehicle drives its route
// points at the given speed, steering like a driver toward the next point, and brakes at the end
// of a route that does not loop. Its AI still aims and fires unless the scenario says "fire": false.
options indenting = 2
module sim_script shared public

require math
require %appGame.wtoai.wto_ai_math_common
require %wtosim.sim_scenario
require %wtosim.sim_vehicle

let private ROUTE_REACH_M = 4.0
let private ROUTE_STEER_GAIN = 2.0
let private ROUTE_SHARP_TURN_RAD = 1.2
let private ROUTE_SHARP_TURN_THROTTLE = 0.3

// The driver's axes toward the next route point (throttle, steering left positive, brake).
def sim_route_axes(var v : SimVehicle; d : SimVehicleDef; var thr, str, brk : float&)
  thr = 0.0
  str = 0.0
  brk = 1.0
  let n = length(d.route)
  if n == 0
    return
  if v.routeIdx >= n
    if !d.routeLoop
      return
    v.routeIdx = 0
  let to = d.route[v.routeIdx] - v.pos.xz
  if length(to) < ROUTE_REACH_M
    v.routeIdx++
    return
  let turn = wto_wrap_rad(atan2(to.y, to.x) - v.yaw)
  str = clamp(turn * ROUTE_STEER_GAIN, -1.0, 1.0)
  let speed = d.routeSpeed > 0.0 ? d.routeSpeed : v.vFwd * 0.5
  thr = clamp(speed / max(1.0, v.vFwd), 0.0, 1.0) * (abs(turn) > ROUTE_SHARP_TURN_RAD ? ROUTE_SHARP_TURN_THROTTLE : 1.0)
  brk = 0.0
