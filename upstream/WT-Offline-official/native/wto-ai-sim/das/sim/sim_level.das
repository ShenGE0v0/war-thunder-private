// The simulated battle's level: spawn points and capture zones of one mission from the map's
// .pois.json (a variant tag, such as "arcade", picks the points whose names carry it), the level
// geometry (.wtogeo), the navigation pack (.wtonav) and the battle rectangle.
options indenting = 2
module sim_level shared public

require math
require strings
require daslib/fio
require daslib/json
require Mission
require %wtosim.sim_json
require wto_sim
require %appGame.wtoai.wto_ai_order_common

[safe_when_uninitialized]
struct SimCapDef
  name : string
  center : float3
  radius : float

[safe_when_uninitialized]
struct SimLevel
  level : string
  mission : string
  spawns1 : array<float3>
  spawns2 : array<float3>
  slots1 : array<float4>
  slots2 : array<float4>
  caps : array<SimCapDef>
  modeHint : int = 0
  areaMin : float2
  areaMax : float2

// Matches stock dom/conq/bttl_template.blk: realistic uses `_realistic` when present, else falls
// back to `_arcade` and untagged non-sim points; hardcore uses `_hardcore`/`_sim_`, else `_arcade`.
def private match_variant(name, tag : string; round : int) : bool
  let lower = to_lower(name)
  let isSim = find(lower, "hardcore") >= 0 || find(lower, "_sim_") >= 0
  let isRb = find(lower, "realistic") >= 0
  let isAb = find(lower, "arcade") >= 0
  if tag == "hardcore"
    return round == 0 ? isSim : (round == 1 ? isAb : !isRb)
  if tag == "realistic"
    return round == 0 ? isRb : (round == 1 ? isAb : !isSim)
  return round == 0 ? isAb : (round == 1 ? (!isSim && !isRb) : true)

def private pick_points(list : JsonValue const?; mission, tag : string; var out : array<float3>; var names : array<string>; var radii : array<float>)
  if list == null || !(list.value is _array)
    return
  for round in range(3)
    for p in list.value as _array
      let name = json_str(p, "name")
      if json_str(p, "mission") != mission || !match_variant(name, tag, round)
        continue
      out |> push(float3(json_num(p, "x"), json_num(p, "y"), json_num(p, "z")))
      names |> push(name)
      radii |> push(json_num(p, "radius"))
    if length(out) > 0
      return

def private load_spawns(root : JsonValue const?; key, mission, tag : string; var out : array<float3>)
  var names : array<string>
  var radii : array<float>
  pick_points(json_field(root, key), mission, tag, out, names, radii)
  for i in range(length(out))
    out[i].y = wto_sim_geo_height(out[i].x, out[i].z)

// The mission's own spawn places of a team (x, y, z, heading in radians), from "spawnSlots".
def private load_slots(root : JsonValue const?; army : int; mission, tag : string; var out : array<float4>)
  let list = json_field(root, "spawnSlots")
  if list == null || !(list.value is _array)
    return
  for round in range(3)
    for p in list.value as _array
      let name = json_str(p, "name")
      if json_str(p, "mission") != mission || int(json_num(p, "army")) != army || !match_variant(name, tag, round)
        continue
      let x = json_num(p, "x")
      let z = json_num(p, "z")
      out |> push(float4(x, wto_sim_geo_height(x, z), z, json_num(p, "yawDeg") * PI / 180.0))
    if length(out) > 0
      return

// Capture zones sorted by name, so their order does not depend on the file.
def private load_caps(root : JsonValue const?; mission, tag : string; var lvl : SimLevel)
  var pts : array<float3>
  var names : array<string>
  var radii : array<float>
  pick_points(json_field(root, "captureZones"), mission, tag, pts, names, radii)
  for i in range(length(pts))
    var c = SimCapDef()
    c.name = names[i]
    c.center = float3(pts[i].x, wto_sim_geo_height(pts[i].x, pts[i].z), pts[i].z)
    c.radius = clamp(radii[i], 10.0, 180.0)
    lvl.caps |> push(c)
  sort(lvl.caps) <| $(a, b)
    return a.name < b.name
  if length(lvl.caps) > 0
    let first = lvl.caps[0].name
    lvl.modeHint = find(first, "bttl") >= 0 ? WTO_MODE_BTTL : find(first, "conq") >= 0 ? WTO_MODE_CONQ : find(first, "dom") >= 0 ? WTO_MODE_DOM : WTO_MODE_UNKNOWN

// Mission battle rectangle from `.pois.json` "battleAreas", or zones + spawns +- 350 m fallback.
def private load_battle_areas(root : JsonValue const?; mission, tag : string; var lo, hi : float2&) : bool
  let list = json_field(root, "battleAreas")
  if list == null || !(list.value is _array)
    return false
  for round in range(3)
    var found = false
    for p in list.value as _array
      let name = json_str(p, "name")
      if json_str(p, "mission") != mission || !match_variant(name, tag, round)
        continue
      lo = min(lo, float2(json_num(p, "minX"), json_num(p, "minZ")))
      hi = max(hi, float2(json_num(p, "maxX"), json_num(p, "maxZ")))
      found = true
    if found
      return true
  return false

def private set_battle_area(root : JsonValue const?; mission, tag : string; var lvl : SimLevel)
  var lo = float2(1.0e9)
  var hi = float2(-1.0e9)
  let hasAreas = load_battle_areas(root, mission, tag, lo, hi)
  let spPad = float2(hasAreas ? 30.0 : 350.0)
  let capPad = hasAreas ? 0.0 : 350.0
  for p in lvl.spawns1
    lo = min(lo, p.xz - spPad)
    hi = max(hi, p.xz + spPad)
  for p in lvl.spawns2
    lo = min(lo, p.xz - spPad)
    hi = max(hi, p.xz + spPad)
  for c in lvl.caps
    lo = min(lo, c.center.xz - float2(c.radius + capPad))
    hi = max(hi, c.center.xz + float2(c.radius + capPad))
  var bmin = float2(-1.0e9)
  var bmax = float2(1.0e9)
  let bl = json_field(root, "boundsMin")
  let bh = json_field(root, "boundsMax")
  if bl != null && bh != null && bl.value is _array && bh.value is _array
    bmin = float2(json_to_float(json_at(bl, 0)), json_to_float(json_at(bl, 1)))
    bmax = float2(json_to_float(json_at(bh, 0)), json_to_float(json_at(bh, 1)))
  lvl.areaMin = max(lo, bmin)
  lvl.areaMax = min(hi, bmax)
  sim_mission_set_battle_area(lvl.areaMin, lvl.areaMax)

// Loads everything of `level` for `mission`; returns an error text, empty on success.
def sim_level_load(mapsDir, geoDir, level, mission, tag : string; var lvl : SimLevel) : string
  lvl.level = level
  lvl.mission = mission
  if !wto_sim_geo_load("{geoDir}/{level}.wtogeo")
    return "cannot load {geoDir}/{level}.wtogeo"
  wto_sim_nav_set_pack("{mapsDir}/{level}.wtonav", level)
  wto_sim_nav_set_vantage(mapsDir, mission, tag != "" ? tag : "arcade")
  let text = fread("{mapsDir}/{level}.pois.json")
  var error = ""
  let root = read_json(text, error)
  if root == null
    return "cannot read {level}.pois.json: {error}"
  load_spawns(root, "team1Spawns", mission, tag, lvl.spawns1)
  load_spawns(root, "team2Spawns", mission, tag, lvl.spawns2)
  load_slots(root, 1, mission, tag, lvl.slots1)
  load_slots(root, 2, mission, tag, lvl.slots2)
  load_caps(root, mission, tag, lvl)
  if length(lvl.spawns1) == 0 || length(lvl.spawns2) == 0
    return "mission {mission} has no spawns for both teams"
  set_battle_area(root, mission, tag, lvl)
  return ""
