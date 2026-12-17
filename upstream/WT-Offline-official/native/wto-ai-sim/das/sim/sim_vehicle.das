// A simulated vehicle: pose, hull attitude on the terrain, turret and gun, reload and life, with
// the physical parameters of its model's game data (sim_scenario) and the AI spec the game would
// give it (sim_specs).
options indenting = 2
module sim_vehicle shared public

require math
require wto_sim
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %wtosim.sim_tuning
require %wtosim.sim_scenario
require %wtosim.sim_specs

[safe_when_uninitialized]
struct SimVehicle
  eid : uint
  army : int
  role : int
  defIdx : int              // index of its SimVehicleDef in the scenario
  alive : bool = true
  pos : float3
  yaw : float               // hull heading, atan2(z, x)
  speed : float             // signed forward speed
  yawRate : float
  fwd3 : float3 = float3(1.0, 0.0, 0.0)
  left3 : float3 = float3(0.0, 0.0, 1.0)
  up3 : float3 = float3(0.0, 1.0, 0.0)
  turretYaw : float         // relative to the hull, left positive (radians)
  gunPitch : float          // relative to the hull plane, up positive (radians)
  reloadLeft : float
  ammo : int
  lastShotAt : float = -100.0
  diedAt : float = -100.0
  spec : WtoVehicleSpec
  // Physical parameters from the model's game data.
  tracked : bool
  vFwd : float
  vRev : float
  accel : float
  turnRate : float          // rad/s when moving
  pivotRate : float         // rad/s on the spot, 0 for wheels
  gunHeight : float
  barrelLen : float
  hasGun : bool
  fullTurret : bool
  yawMin : float            // gun yaw limits relative to the hull, left positive (radians)
  yawMax : float
  pitchMin : float
  pitchMax : float
  fireInterval : float
  shellIdx : int            // the loaded shell among spec.shells
  isAutocannon : bool
  blockLogAt : float = -100.0 // when a refused move was last written (WTO_SIM|BLOCK)
  control : int             // SIM_CONTROL_*, and whether the AI runs it (scenario "fire")
  aiFire : bool = true
  routeIdx : int            // next route point of a "route" vehicle

def sim_vehicle_fwd(v : SimVehicle) : float3
  return float3(cos(v.yaw), 0.0, sin(v.yaw))

def sim_vehicle_vel(v : SimVehicle) : float3
  return v.fwd3 * v.speed

// The anti-armour shell with the most penetration, else the first one, as the game's fire control
// loads when it does not want a soft shell.
def sim_best_shell(spec : WtoVehicleSpec) : int
  var best = 0
  var bestPen = -1.0
  for i in range(spec.shellCount)
    if spec.shells[i].isAntiArmor && spec.shells[i].penMm > bestPen
      best = i
      bestPen = spec.shells[i].penMm
  return best

def private set_gun(var v : SimVehicle; d : SimVehicleDef)
  v.hasGun = d.hasGun && v.spec.shellCount > 0 && !d.gun.isRocketOnly
  // The files give yaw limits right positive; the simulator turns the turret left positive.
  v.fullTurret = d.gun.yawLimits.y - d.gun.yawLimits.x >= 359.0
  v.yawMin = -d.gun.yawLimits.y * WTO_DEG_TO_RAD
  v.yawMax = -d.gun.yawLimits.x * WTO_DEG_TO_RAD
  v.pitchMin = d.gun.pitchLimits.x * WTO_DEG_TO_RAD
  v.pitchMax = d.gun.pitchLimits.y * WTO_DEG_TO_RAD
  v.fireInterval = max(0.05, d.gun.fireIntervalSec)
  v.ammo = d.gun.ammo > 0 ? d.gun.ammo : 40
  v.isAutocannon = v.spec.isAutocannon
  v.shellIdx = sim_best_shell(v.spec)
  let caliber = v.spec.shellCount > 0 ? v.spec.shells[v.shellIdx].caliberM : 0.075
  v.barrelLen = clamp(caliber * SIM_BARREL_PER_CALIBER, SIM_BARREL_MIN_M, SIM_BARREL_MAX_M)

def sim_vehicle_make(eid : uint; defIdx : int; d : SimVehicleDef; pos : float3; yaw : float) : SimVehicle
  var v = SimVehicle()
  v.eid = eid
  v.army = d.army
  v.defIdx = defIdx
  v.pos = pos
  v.yaw = yaw
  sim_spec_from_def(d, v.spec)
  v.role = v.spec.role
  v.tracked = d.tracked
  v.vFwd = d.vMaxFwd > 1.0 ? d.vMaxFwd : v.spec.vMaxFwd
  v.vRev = d.vMaxRev > 0.5 ? d.vMaxRev : v.spec.vMaxRev
  v.accel = clamp(SIM_ACCEL_PER_HP_T * d.horsePowers / max(1.0, d.massT), SIM_ACCEL_MIN, SIM_ACCEL_MAX)
  v.turnRate = max(5.0, d.maxTurnDegSec) * WTO_DEG_TO_RAD
  v.pivotRate = !d.tracked ? 0.0 : (d.neutralSteer ? v.turnRate : v.turnRate * SIM_TRACK_BRAKED_TURN)
  v.gunHeight = d.gunHeight
  set_gun(v, d)
  v.control = d.control
  v.aiFire = d.aiFire
  sim_vehicle_settle(v)
  return v

// Ground under a point: bridge decks and platforms first, else the terrain.
def sim_ground_y(x, z, refY : float) : float
  let top = float3(x, refY + 3.0, z)
  var kind = 0
  var norm = float3(0.0)
  let d = wto_sim_geo_ray(top, float3(0.0, -1.0, 0.0), 6.0, WTO_SIM_RAY_BRIDGE | WTO_SIM_RAY_PLATFORM, kind, norm)
  let terrain = wto_sim_geo_height(x, z)
  return d >= 0.0 ? max(top.y - d, terrain) : terrain

// Puts the hull on the ground: height, then pitch and roll from the ground under its ends and sides.
def sim_vehicle_settle(var v : SimVehicle)
  let fwd = sim_vehicle_fwd(v)
  let left = float3(-fwd.z, 0.0, fwd.x)
  let hl = v.spec.halfLen * 0.8
  let hw = v.spec.halfWid * 0.8
  let refY = v.pos.y
  let yF = sim_ground_y(v.pos.x + fwd.x * hl, v.pos.z + fwd.z * hl, refY)
  let yB = sim_ground_y(v.pos.x - fwd.x * hl, v.pos.z - fwd.z * hl, refY)
  let yL = sim_ground_y(v.pos.x + left.x * hw, v.pos.z + left.z * hw, refY)
  let yR = sim_ground_y(v.pos.x - left.x * hw, v.pos.z - left.z * hw, refY)
  v.pos.y = 0.25 * (yF + yB + yL + yR)
  let pitch = atan2(yF - yB, 2.0 * hl)
  let roll = atan2(yL - yR, 2.0 * hw)
  v.fwd3 = fwd * cos(pitch) + float3(0.0, sin(pitch), 0.0)
  let leftTilted = left * cos(roll) + float3(0.0, sin(roll), 0.0)
  v.up3 = normalize(cross(leftTilted, v.fwd3))
  v.left3 = normalize(cross(v.fwd3, v.up3))

// Gun direction in the world from the turret yaw and gun pitch over the tilted hull.
def sim_vehicle_gun_dir(v : SimVehicle) : float3
  let cp = cos(v.gunPitch)
  return normalize(v.fwd3 * (cp * cos(v.turretYaw)) + v.left3 * (cp * sin(v.turretYaw)) + v.up3 * sin(v.gunPitch))

def sim_vehicle_pivot(v : SimVehicle) : float3
  return v.pos + v.up3 * v.gunHeight

def sim_vehicle_muzzle(v : SimVehicle) : float3
  return sim_vehicle_pivot(v) + sim_vehicle_gun_dir(v) * v.barrelLen

// Turns the turret and gun toward a world direction at the gun's traverse speeds, within its yaw
// limits and elevation limits.
def sim_vehicle_servo(var v : SimVehicle; wishDir : float3; dt : float)
  let f = dot(wishDir, v.fwd3)
  let l = dot(wishDir, v.left3)
  let u = dot(wishDir, v.up3)
  var wishYaw = atan2(l, f)
  if !v.fullTurret
    wishYaw = clamp(wishYaw, v.yawMin, v.yawMax)
  let wishPitch = clamp(atan2(u, max(1.0e-4, sqrt(f * f + l * l))), v.pitchMin, v.pitchMax)
  let yawStep = v.spec.turretYawSpd * WTO_DEG_TO_RAD * dt
  let pitchStep = v.spec.turretPitchSpd * WTO_DEG_TO_RAD * dt
  let dYaw = v.fullTurret ? wto_wrap_rad(wishYaw - v.turretYaw) : wishYaw - v.turretYaw
  v.turretYaw = wto_wrap_rad(v.turretYaw + clamp(dYaw, -yawStep, yawStep))
  v.gunPitch += clamp(wishPitch - v.gunPitch, -pitchStep, pitchStep)

// True when the wished direction lies outside the gun's yaw limits (the hull has to turn).
def sim_vehicle_yaw_blocked(v : SimVehicle; wishDir : float3) : bool
  if v.fullTurret
    return false
  let wishYaw = atan2(dot(wishDir, v.left3), dot(wishDir, v.fwd3))
  let margin = 1.0 * WTO_DEG_TO_RAD
  return wishYaw < v.yawMin - margin || wishYaw > v.yawMax + margin
