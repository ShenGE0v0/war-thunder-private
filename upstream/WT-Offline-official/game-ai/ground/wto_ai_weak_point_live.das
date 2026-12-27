// Live weak-point aim selection for ground bots (runtime only).
// Samples enabled damage-model parts through their collision-node bounds, asks the game's
// critical_damage_test with the current primary shell for each candidate, then ranks effective
// shots: ammunition/crew/modules first, then exposed weak armour.  The simulator keeps the
// coarse exposed-sample picker in wto_ai_aim_pick_common; this module is required only by the
// live runtime so the common AI and simulator stay engine-independent.
options indenting = 2
options no_global_heap = true
options stack = 65536
module wto_ai_weak_point_live shared

require ecs
require math
require strings
require DagorMath
require Unit
require Weapon
require dm
require WTDamageModel
require CollRes
require PropsManager
require %game.utils.utils_common
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_missile_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_world_common
require %appGame.wtoai.wto_ai_aim_pick_common
require %appGame.wtoai.wto_ai_primary_weapon_common
require %appGame.wtoai.wto_ai_estimate_common
require %appGame.wtoai.wto_ai_sight_common

let private WTO_WP_MAX_RAW = 768
let private WTO_WP_CAT_ARMOR = 0
let private WTO_WP_CAT_AMMO = 1
let private WTO_WP_CAT_CREW = 2
let private WTO_WP_CAT_MODULE = 3

// -1 skips parts that do not help kill an armoured target; otherwise the category drives
// the candidate budget and the score bonus in wto_wp_category_priority.
def private wto_wp_part_category(name : string) : int
  if find(name, "ammo") >= 0
    return WTO_WP_CAT_AMMO
  if find(name, "autoloader") >= 0 || find(name, "engine") >= 0 || find(name, "transmission") >= 0 || find(name, "breech") >= 0 || find(name, "cannon") >= 0 || find(name, "gun_barrel") >= 0 || find(name, "turret_ring") >= 0 || find(name, "turret_drive") >= 0 || find(name, "fuel_tank") >= 0
    return WTO_WP_CAT_MODULE
  if find(name, "driver") >= 0 || find(name, "gunner") >= 0 || find(name, "loader") >= 0 || find(name, "commander") >= 0
    return WTO_WP_CAT_CREW
  if find(name, "track") >= 0 || find(name, "wheel") >= 0 || find(name, "suspension") >= 0 || find(name, "spall_liner") >= 0 || find(name, "xray") >= 0 || find(name, "exhaust") >= 0
    return -1
  return WTO_WP_CAT_ARMOR

def private wto_wp_category_priority(cat : int) : float
  if cat == WTO_WP_CAT_AMMO
    return 1.0
  if cat == WTO_WP_CAT_CREW
    return 0.88
  if cat == WTO_WP_CAT_MODULE
    return 0.78
  return 0.45

// Current loaded projectile of the first usable primary gun.  The real engine exposes PropsId
// on weapon.prop.shellProps.shellPropsId (BaseShellProperties), not on WTBulletSet.bullet[i].
def private wto_wp_primary_shell(unit : Unit?; var outShell : PropsId&; var outBulletIdx : int&; var outTurretNo : int&) : bool
  var found = false
  if unit == null || unit.weap == null
    return false
  foreach_primary_gun(unit.weap.Weapons) <| $(var weapon)
    if found || weapon == null || weapon.isDummyGun
      return
    let gun = as_gun(weapon)
    if gun == null || gun.isInoperable
      return
    let idx = int(gun.loadedBulletType)
    if idx < 0 || idx >= length(gun.properties.bulletSets)
      return
    if weapon.prop.shellProps == null
      return
    let packed = weapon.prop.shellProps.shellPropsId.spacked
    let shell = PropsId(packed)
    if !shell.valid
      return
    outShell = shell
    outBulletIdx = idx
    outTurretNo = int(weapon.turretNo)
    found = true
  return found

def private wto_wp_check_point(world : WtoWorldSnap const&; selfEid, targetEid : EntityId; shell : PropsId;
                               muzzlePos, eyePos, worldPt : float3; speedMps, dragCx, massKg, caliberM : float) : int
  if wto_sight_visual_clear(world, selfEid, targetEid, eyePos, worldPt) != WTO_BLOCK_NONE
    return -1
  let delta = worldPt - muzzlePos
  let d = length(delta)
  if d < 5.0
    return -1
  // The retarded speed model is v(s) = v0 * exp(-drag * s), with drag = shot_drag(Cx, m, cal).
  // critical_damage_test wants the speed at impact, not the time-of-flight average.
  let drag = wto_shot_drag(dragCx, massKg, caliberM)
  let dragDist = min(drag * d, 60.0)
  let hitSpeed = max(120.0, speedMps * exp(-dragDist))
  var res = -1
  using() <| $(var testParams : CriticalDamageTesterParams#)
    testParams.speed = hitSpeed
    testParams.distance = d
    testParams.rayStart = muzzlePos
    testParams.rayDir = delta / d
    testParams.rayLength = d
    testParams.testSecondaryShatters = false
    testParams.testExplosion = false
    testParams.volumetricShell = false
    res = critical_damage_test(targetEid, shell, testParams)
  return res

def private wto_wp_result_quality(res : int) : float
  if res == int(TestResult.EFFECTIVE)
    return 1.0
  if res == int(TestResult.POSSIBLE_EFFECTIVE)
    return 0.55
  return 0.0

def private wto_wp_phase(eid : EntityId) : float
  var x = uint(eid) * 2654435761u
  x = x ^ (x >> 15u)
  x = x * 2246822519u
  return float(x & 1023u) / 1023.0

// Refresh weak-point candidates when the target/shell changes or the refresh timer expires.
// Called before the perception tick so wto_aim_pick_update can use the new list immediately.
[never_inline]
def public wto_weak_point_update(world : WtoWorldSnap const&; now : float; unit : Unit?; var slot : WtoBotSlot&)
  if !WTO_AI_FC_WEAK_POINT_AIM || !WTO_AI_LAYER_FIRE_CONTROL || unit == null
    return
  assume p = slot.perceive
  assume a = slot.aimPick
  if !p.targetEid || p.targetIsAir || a.targetEid != p.targetEid || !p.hasClearLos
    a.weakCount = 0
    return
  if slot.spec.isAutocannon || slot.spec.isPureLauncher || slot.fire.activeGuidance != WTO_GUIDANCE_NONE || wto_is_guided_missile_shot(slot.spec, slot.fire.activeDragCx)
    a.weakCount = 0
    return
  let tIdx = wto_world_find_unit(world, p.targetEid)
  if tIdx < 0
    a.weakCount = 0
    return
  assume tgt = world.units[tIdx]
  let distToTgt = length(tgt.pos - unit.pos)
  if distToTgt > WTO_AI_FC_WEAK_POINT_MAX_RANGE_M || distToTgt > WTO_AI_FC_MAX_RANGE_M
    a.weakCount = 0
    a.weakNextAt = now + 0.5
    return
  var shell = PropsId()
  var bulletIdx = -1
  var turretNo = -1
  if !wto_wp_primary_shell(unit, shell, bulletIdx, turretNo)
    a.weakCount = 0
    a.weakNextAt = now + 0.5
    return
  let activeSpeed = slot.fire.activeSpeedMps > 80.0 ? slot.fire.activeSpeedMps : slot.spec.muzzleSpeedMps
  let activeDrag = slot.fire.activeDragCx > 0.01 ? slot.fire.activeDragCx : slot.spec.shellDragCx
  let activeMass = slot.fire.activeMassKg > 0.01 ? slot.fire.activeMassKg : slot.spec.shellMassKg
  let activeCaliber = slot.fire.activeCaliberM > 0.01 ? slot.fire.activeCaliberM : slot.spec.shellCaliberM
  let shellChanged = a.weakBulletIdx >= 0 && (a.weakBulletIdx != bulletIdx || a.weakTurretNo != turretNo || abs(a.weakSpeedMps - activeSpeed) > 5.0 || abs(a.weakMassKg - activeMass) > 0.05 || abs(a.weakCaliberM - activeCaliber) > 0.002)
  let facingChanged = a.weakCount > 0 && dot(a.weakHullFwd, tgt.hullFwd) < 0.985
  if !shellChanged && !facingChanged && now < a.weakNextAt
    return

  var rawOff : float3[WTO_WP_MAX_RAW]
  var rawCat : int[WTO_WP_MAX_RAW]
  var rawCount = 0
  query(p.targetEid) <| $ [es] (transform : float3x4; unit__ref : UnitRef)
    let u = unit__ref.unit
    if u == null || u.visual == null
      return
    let collres = u.visual.collisionResource
    if collres == null
      return
    assume dmData = u.dmData
    let numParts = get_damage_part_props_count(dmData)
    for partId in range(numParts)
      if rawCount < WTO_WP_MAX_RAW
        assume dmPart = get_damage_part_props(dmData, partId)
        if dmPart.enabled && dmPart.relHpFixed != uint16(0)
          let partName = get_part_name(dmData, partId)
          let cat = wto_wp_part_category(partName)
          if cat >= 0
            let nodeId = get_collision_node_id(dmData, partId)
            if nodeId >= 0
              var nodeTm : float3x4 = transform
              *collres |> collres_get_collision_node_tm(nodeId, transform, u.visual.collNodeTree, nodeTm)
              let bbox = collres_get_node_bbox(*collres, nodeId)
              let wc = nodeTm * bbox.center
              rawOff[rawCount] = wto_aim_to_local(tgt, wc)
              rawCat[rawCount] = cat
              rawCount++
              // Large armour plates also get their upper/lower thirds samples so a weak
              // lower plate or turret-ring strip is not hidden by the plate's centre.
              if cat == WTO_WP_CAT_ARMOR && rawCount + 1 < WTO_WP_MAX_RAW
                let ext = bbox.boxMax - bbox.boxMin
                if ext.y > 0.5
                  let up = float3(0.0, ext.y * 0.33, 0.0)
                  rawOff[rawCount] = wto_aim_to_local(tgt, nodeTm * (bbox.center + up))
                  rawCat[rawCount] = cat
                  rawCount++
                  rawOff[rawCount] = wto_aim_to_local(tgt, nodeTm * (bbox.center - up))
                  rawCat[rawCount] = cat
                  rawCount++

  let maxCand = clamp(WTO_AI_FC_WEAK_POINT_MAX_CANDIDATES, 4, WTO_MAX_WEAK_POINTS)
  var chosenOff : float3[WTO_MAX_WEAK_POINTS]
  var chosenCat : int[WTO_MAX_WEAK_POINTS]
  var chosenMask : bool[WTO_WP_MAX_RAW]
  for i in range(rawCount)
    chosenMask[i] = false
  var chosenCount = 0
  var highCount = 0
  for i in range(rawCount)
    if rawCat[i] != WTO_WP_CAT_ARMOR
      highCount++
  // Half the budget for high-value modules spread evenly across their list, half for
  // farthest-point sampling over all parts so weak armour plates are represented.
  let highBudget = max(1, maxCand / 2)
  if highCount > 0
    let highTake = min(highBudget, highCount)
    for k in range(highTake)
      let wantHi = (k * highCount) / highTake
      var hi = 0
      var got = false
      for i in range(rawCount)
        if rawCat[i] != WTO_WP_CAT_ARMOR
          if !got && hi == wantHi
            chosenOff[chosenCount] = rawOff[i]
            chosenCat[chosenCount] = rawCat[i]
            chosenCount++
            chosenMask[i] = true
            got = true
          hi++
  // Fill the rest by farthest-point sampling in target space, so the test covers
  // spatially distinct parts: lower plate, turret ring, side/rear/top etc.
  for slotIdx in range(maxCand - chosenCount)
    if chosenCount < maxCand && rawCount > 0
      var bestRaw = -1
      var bestMin = -1.0
      for i in range(rawCount)
        if !chosenMask[i]
          var minD = 1.0e9
          if chosenCount > 0
            for k in range(chosenCount)
              let dd = length_sq(rawOff[i] - chosenOff[k])
              if dd < minD
                minD = dd
          if minD > bestMin
            bestMin = minD
            bestRaw = i
      if bestRaw >= 0
        chosenMask[bestRaw] = true
        chosenOff[chosenCount] = rawOff[bestRaw]
        chosenCat[chosenCount] = rawCat[bestRaw]
        chosenCount++

  // barrelSight is a direction.  Sample the live gun transform for the real muzzle position.
  var muzzlePos = unit.pos + float3(0.0, slot.spec.muzzleHeightM, 0.0)
  var muzzleDir = unit.unitTm[0]
  if !wto_fire_sample_primary(unit, slot.fire, muzzlePos, muzzleDir)
    muzzlePos = unit.pos + unit.unitTm[0] * 2.0 + float3(0.0, slot.spec.muzzleHeightM, 0.0)
  let eyePos = unit.pos + float3(0.0, slot.spec.eyeHeightM, 0.0)

  var valOff : float3[WTO_MAX_WEAK_POINTS]
  var valScore : float[WTO_MAX_WEAK_POINTS]
  var valCount = 0
  var effectiveCount = 0
  for ci in range(chosenCount)
    let wpt = wto_aim_to_world(tgt, chosenOff[ci])
    let res = wto_wp_check_point(world, slot.eid, p.targetEid, shell, muzzlePos, eyePos, wpt, activeSpeed, activeDrag, activeMass, activeCaliber)
    let quality = wto_wp_result_quality(res)
    if quality > 0.0
      if res == int(TestResult.EFFECTIVE)
        effectiveCount++
      let score = quality * (1.0 + wto_wp_category_priority(chosenCat[ci]))
      valOff[valCount] = chosenOff[ci]
      valScore[valCount] = score
      valCount++

  // Selection sort: highest quality/priority weak point first; the aim picker rotates down
  // this list when hits or shots at the current point do not kill.
  for i in range(valCount)
    var best = i
    for j in range(i + 1, valCount)
      if valScore[j] > valScore[best]
        best = j
    if best != i
      let tmpOff = valOff[i]
      valOff[i] = valOff[best]
      valOff[best] = tmpOff
      let tmpScore = valScore[i]
      valScore[i] = valScore[best]
      valScore[best] = tmpScore

  var keepIndex = -1
  if !shellChanged && a.weakCount > 0 && a.weakIndex >= 0 && a.weakIndex < a.weakCount
    for i in range(valCount)
      if keepIndex < 0 && length_sq(valOff[i] - a.weakOff[a.weakIndex]) < 0.04
        keepIndex = i
  let newCount = min(valCount, WTO_MAX_WEAK_POINTS)
  a.weakCount = newCount
  for i in range(newCount)
    a.weakOff[i] = valOff[i]
  if newCount > 0
    if keepIndex >= 0
      a.weakIndex = keepIndex
    else
      a.weakIndex = 0
      a.hitsHere = 0
      a.epochAtPick = slot.trigger.biasEpoch
  else
    a.weakIndex = 0
  // Stagger refreshes across bots; the first scan is immediate and later ones spread out.
  a.weakNextAt = now + WTO_AI_FC_WEAK_POINT_REFRESH_SEC * (0.75 + 0.5 * wto_wp_phase(slot.eid))
  a.weakBulletIdx = bulletIdx
  a.weakTurretNo = turretNo
  a.weakHullFwd = tgt.hullFwd
  a.weakSpeedMps = activeSpeed
  a.weakMassKg = activeMass
  a.weakCaliberM = activeCaliber
  if WTO_AI_DIAG_TELEMETRY
    print("WTO_AI|WEAK|t={now}|eid={uint(slot.eid)}|target={uint(p.targetEid)}|parts={rawCount}|tested={chosenCount}|effective={effectiveCount}|found={newCount}|bullet={bulletIdx}|dist={distToTgt}\n")
