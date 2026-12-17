// Crowding while moving through: when enough teammates (and the wrecks of those who stayed) are
// already fighting from the same spot, a bot moving towards its goal does not stop there to duel
// but pushes on; only one or two players hold a mutually visible exit. A bot just hit, or with its
// target closer than behavior.crowdCloseM, still fights where it is.
options indenting = 2
options no_global_heap = true
module wto_ai_duel_crowd_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_math_common
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_hazard_common

// Nearby stationary or shooting friendly ground units facing or aiming into the threat's hemisphere,
// plus the wrecks within the same radius, each worth behavior.crowdWreckWeight of a shooter. Among
// bots only those spawned before this one count (lower entity id), so the crowd settles on the
// first cap shooters instead of every member leaving and returning together; players always count.
[never_inline]
def public wto_duel_nearby_shooters(world : WtoWorldSnap const&; myPos, threatDir : float3; slot : WtoBotSlot const&) : int
  let rSq = wto_sq(WTO_AI_BHV_SHOOTER_CROWD_R_M)
  let myId = uint(slot.eid)
  var cnt = 0
  for i in range(world.unitCount)
    assume u = world.units[i]
    let senior = u.isHuman || uint(u.eid) < myId
    if u.isAlive && u.isGround && u.army == slot.army && senior && wto_xz_dist_sq(myPos, u.pos) <= rSq
      if (u.isShooting || length_sq(u.vel) < 9.0) && (dot(u.hullFwd, threatDir) > -0.25 || (u.hasGun && dot(u.gunDir, threatDir) > 0.35))
        cnt++
  var wrecks = 0
  for w in range(world.wreckCount)
    if wto_xz_dist_sq(myPos, world.wrecks[w].pos) <= rSq
      wrecks++
  return cnt + int(float(wrecks) * WTO_AI_BHV_CROWD_WRECK_WEIGHT)

def private wto_duel_crowd_cap(slot : WtoBotSlot const&) : int
  let leading = slot.order.role == WTO_CMD_ASSAULT || slot.order.role == WTO_CMD_FLANK || abs(slot.order.corridorId) == 2
  return leading ? WTO_AI_BHV_SHOOTER_CROWD_MAX_ADV : WTO_AI_BHV_SHOOTER_CROWD_MAX_SUP

// Tracks opportunistic transit shots and shooter crowding; true when the bot should not halt. When
// the crowd sends it on, its self-defense is dropped so the hull channel pushes through as well.
[never_inline]
def public wto_duel_transit_bypass(world : WtoWorldSnap const&; now : float; myPos, threatDir : float3;
                                   inTransit : bool; var selfDefense : bool&; hasTarget : bool; distTarget, temper : float;
                                   var slot : WtoBotSlot&) : bool
  assume tac = slot.tactics
  assume p = slot.perceive
  if !inTransit
    tac.transitShotsTaken = 0
    tac.transitTargetEid = INVALID_ENTITY_ID
    return false
  if now >= tac.transitSuppressUntil && p.targetEid != tac.transitTargetEid
    tac.transitShotsTaken = 0
    tac.transitTargetEid = p.targetEid
  let hurt = (now - p.lastDamagedAt) <= WTO_AI_BHV_CROWD_HURT_SEC
  if slot.order.role == WTO_CMD_RESERVE || hurt || (hasTarget && distTarget <= WTO_AI_BHV_CROWD_CLOSE_M)
    return false
  if wto_duel_nearby_shooters(world, myPos, threatDir, slot) >= wto_duel_crowd_cap(slot)
    selfDefense = false
    return true
  if !wto_hazard_in_cap_exempt(world, myPos) && wto_hazard_recent_deaths(world, slot.army, myPos, now, WTO_AI_MACRO_DZ_NAV_TTL_SEC) >= 1
    selfDefense = false
    return true
  if selfDefense
    return false
  if (slot.order.role == WTO_CMD_ASSAULT || abs(slot.order.corridorId) == 2) && temper > 0.05 && hasTarget && distTarget > slot.spec.snapRangeM * 1.45
    return true
  let distant = !hasTarget || distTarget > max(260.0, slot.spec.snapRangeM)
  // An engage stop for the gun holds HULL_ANGLE rather than SHORT_HALT; both are a long-range halt.
  let halted = tac.state == WTO_STATE_SHORT_HALT || (tac.state == WTO_STATE_HULL_ANGLE && hasTarget)
  if halted && distant && now >= tac.transitSuppressUntil && (slot.fire.reloading || slot.fire.shotCount > tac.haltStartShots || (now - tac.haltEnterAt) >= 3.2)
    tac.transitShotsTaken++
    tac.transitSuppressUntil = now + WTO_AI_BHV_TRANSIT_COOLDOWN_SEC
  return tac.transitShotsTaken >= WTO_AI_BHV_TRANSIT_MAX_SHOTS && now < tac.transitSuppressUntil
