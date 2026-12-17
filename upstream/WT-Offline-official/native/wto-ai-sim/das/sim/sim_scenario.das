// A simulated battle's scenario file (JSON, written by the AI lab or by hand): the level and
// mission, the seed and time limit, and each team's vehicles with the game data of their models
// (the snapshot of scripts/build-sim-data.ts, as the lab copies it into the scenario):
//   { "level", "mission", "variant", "seed", "timeLimit", "maps", "geo",
//     "teams": [ { "army": 1, "vehicles": [ { "name", "country", "type", "expClass", "isLightTank",
//       "massT", "horsePowers", "vMaxFwd", "vMaxRev", "fileFwdKmh", "fileRevKmh", "maxTurnDegSec",
//       "tracked", "neutralSteer", "halfLen", "halfWid", "gunHeight",
//       "gun": { "speedYawDeg", "speedPitchDeg", "yawLimits", "pitchLimits", "hasVertStab", "isBelt",
//                "isCannon", "isRocketOnly", "shotFreq", "reloadSec", "fireIntervalSec", "ammo",
//                "shells": [ { "name", "bulletType", "speedMps", "dragCx", "massKg", "caliberM", "penMm" } ] },
//       "spawn": [x, z, yawDeg], "control": "ai" | "hold" | "route", "fire": true,
//       "route": [[x, z], ...], "speedMps", "loop" } ] } ] }
// The last group is optional, for problem scenarios (revision plan 3.6): a vehicle with "spawn"
// starts there instead of in its team's line-up; "hold" runs the AI but never drives, "route"
// drives the given points at speedMps (around again with "loop") while the AI aims and fires;
// "fire": false leaves the vehicle without AI, a passive target.
options indenting = 2
module sim_scenario shared public

require daslib/fio
require daslib/json
require %wtosim.sim_json

[safe_when_uninitialized]
struct SimShellDef
  name : string
  bulletType : string
  speedMps : float
  dragCx : float
  massKg : float
  caliberM : float
  isApfsds : bool
  penMm : float

[safe_when_uninitialized]
struct SimGunDef
  speedYawDeg : float
  speedPitchDeg : float
  yawLimits : float2
  pitchLimits : float2
  hasVertStab : bool
  isBelt : bool
  isCannon : bool
  isRocketOnly : bool
  shotFreq : float
  reloadSec : float
  fireIntervalSec : float
  ammo : int

let SIM_CONTROL_AI = 0
let SIM_CONTROL_HOLD = 1
let SIM_CONTROL_ROUTE = 2

[safe_when_uninitialized]
struct SimVehicleDef
  army : int
  name : string
  country : string
  unitType : string
  expClass : string
  isLightTank : bool
  massT : float
  horsePowers : float
  vMaxFwd : float
  vMaxRev : float
  fileFwdKmh : float
  fileRevKmh : float
  maxTurnDegSec : float
  tracked : bool
  neutralSteer : bool
  halfLen : float
  halfWid : float
  gunHeight : float
  gunSpreadDeg : float
  maxWeaponRangeM : float
  isGuidedAtgm : bool
  hasLaserRf : bool
  hasOpticalRf : bool
  hasApfsds : bool
  bestShellSpeedMps : float
  bestShellDragCx : float
  hullHeightM : float
  muzzleHeightM : float
  eyeHeightM : float
  hasGun : bool
  gun : SimGunDef
  shells : array<SimShellDef>
  control : int
  aiFire : bool = true
  hasSpawn : bool
  spawn : float3              // x, z, heading in degrees of atan2(z, x)
  route : array<float2>
  routeSpeed : float
  routeLoop : bool

[safe_when_uninitialized]
struct SimScenario
  level : string
  mission : string
  tag : string
  maps : string
  geo : string
  seed : int
  timeLimit : float
  vehicles : array<SimVehicleDef>

def private read_gun(g : JsonValue const?; var d : SimVehicleDef)
  d.hasGun = g != null
  if g == null
    return
  d.gun.speedYawDeg = json_num(g, "speedYawDeg")
  d.gun.speedPitchDeg = json_num(g, "speedPitchDeg")
  d.gun.yawLimits = json_pair(g, "yawLimits", float2(-180.0, 180.0))
  d.gun.pitchLimits = json_pair(g, "pitchLimits", float2(-8.0, 20.0))
  d.gun.hasVertStab = json_bool(g, "hasVertStab")
  d.gun.isBelt = json_bool(g, "isBelt")
  d.gun.isCannon = json_bool(g, "isCannon")
  d.gun.isRocketOnly = json_bool(g, "isRocketOnly")
  d.gun.shotFreq = json_num(g, "shotFreq")
  d.gun.reloadSec = json_num(g, "reloadSec")
  d.gun.fireIntervalSec = json_num(g, "fireIntervalSec")
  d.gun.ammo = int(json_num(g, "ammo"))
  if d.gunSpreadDeg <= 0.0
    d.gunSpreadDeg = json_num(g, "gunSpreadDeg")
  if d.maxWeaponRangeM <= 0.0
    d.maxWeaponRangeM = json_num(g, "maxWeaponRangeM")
  if !d.isGuidedAtgm
    d.isGuidedAtgm = json_bool(g, "isGuidedAtgm")
  let shells = json_field(g, "shells")
  for i in range(json_len(shells))
    let s = json_at(shells, i)
    var sh : SimShellDef
    sh.name = json_str(s, "name")
    sh.bulletType = json_str(s, "bulletType")
    sh.speedMps = json_num(s, "speedMps")
    sh.dragCx = json_num(s, "dragCx")
    sh.massKg = json_num(s, "massKg")
    sh.caliberM = json_num(s, "caliberM")
    sh.isApfsds = json_bool(s, "isApfsds")
    sh.penMm = json_num(s, "penMm")
    d.shells |> push(sh)

def private read_control(v : JsonValue const?; var d : SimVehicleDef)
  let control = json_str(v, "control")
  d.control = control == "hold" ? SIM_CONTROL_HOLD : (control == "route" ? SIM_CONTROL_ROUTE : SIM_CONTROL_AI)
  let fire = json_field(v, "fire")
  d.aiFire = fire == null || json_bool(v, "fire")
  let spawn = json_field(v, "spawn")
  d.hasSpawn = json_len(spawn) >= 3
  if d.hasSpawn
    d.spawn = float3(json_to_float(json_at(spawn, 0)), json_to_float(json_at(spawn, 1)), json_to_float(json_at(spawn, 2)))
  let route = json_field(v, "route")
  for i in range(json_len(route))
    let pt = json_at(route, i)
    d.route |> push(float2(json_to_float(json_at(pt, 0)), json_to_float(json_at(pt, 1))))
  d.routeSpeed = json_num(v, "speedMps")
  d.routeLoop = json_bool(v, "loop")

def private read_vehicle(army : int; v : JsonValue const?; var d : SimVehicleDef)
  d.army = army
  d.name = json_str(v, "name")
  d.country = json_str(v, "country")
  d.unitType = json_str(v, "type")
  d.expClass = json_str(v, "expClass")
  d.isLightTank = json_bool(v, "isLightTank")
  d.massT = json_num(v, "massT")
  d.horsePowers = json_num(v, "horsePowers")
  d.vMaxFwd = json_num(v, "vMaxFwd")
  d.vMaxRev = json_num(v, "vMaxRev")
  d.fileFwdKmh = json_num(v, "fileFwdKmh")
  d.fileRevKmh = json_num(v, "fileRevKmh")
  d.maxTurnDegSec = json_num(v, "maxTurnDegSec")
  d.tracked = json_bool(v, "tracked")
  d.neutralSteer = json_bool(v, "neutralSteer")
  d.halfLen = json_num(v, "halfLen")
  d.halfWid = json_num(v, "halfWid")
  d.gunHeight = json_num(v, "gunHeight")
  d.gunSpreadDeg = json_num(v, "gunSpreadDeg")
  d.maxWeaponRangeM = json_num(v, "maxWeaponRangeM")
  d.isGuidedAtgm = json_bool(v, "isGuidedAtgm")
  d.hasLaserRf = json_bool(v, "hasLaserRf")
  d.hasOpticalRf = json_bool(v, "hasOpticalRf")
  d.hasApfsds = json_bool(v, "hasApfsds")
  d.bestShellSpeedMps = json_num(v, "bestShellSpeedMps")
  d.bestShellDragCx = json_num(v, "bestShellDragCx")
  d.hullHeightM = json_num(v, "hullHeightM")
  d.muzzleHeightM = json_num(v, "muzzleHeightM")
  d.eyeHeightM = json_num(v, "eyeHeightM")
  read_gun(json_field(v, "gun"), d)
  read_control(v, d)

// Reads the scenario; returns an error text, empty on success.
def sim_scenario_load(path : string; var sc : SimScenario) : string
  var error = ""
  let root = read_json(fread(path), error)
  if root == null
    return "cannot read scenario {path}: {error}"
  sc.level = json_str(root, "level")
  sc.mission = json_str(root, "mission")
  sc.tag = json_str(root, "variant")
  sc.maps = json_str(root, "maps")
  sc.geo = json_str(root, "geo")
  sc.seed = int(json_num(root, "seed"))
  sc.timeLimit = json_num(root, "timeLimit")
  let teams = json_field(root, "teams")
  for t in range(json_len(teams))
    let team = json_at(teams, t)
    let army = int(json_num(team, "army"))
    let list = json_field(team, "vehicles")
    for i in range(json_len(list))
      var d : SimVehicleDef
      read_vehicle(army, json_at(list, i), d)
      sc.vehicles |> emplace(d)
  return sc.level == "" || length(sc.vehicles) == 0 ? "scenario {path} has no level or no vehicles" : ""
