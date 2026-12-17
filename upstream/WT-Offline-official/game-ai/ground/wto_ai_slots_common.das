// Bot slots of the ground AI runtime: finding, acquiring and freeing a bot's slot, the cap on
// bots driven through vehicle physics, and the per-hit bookkeeping of EventUnitDamage.
options indenting = 2
options no_global_heap = true
module wto_ai_slots_common shared

require ecs
require math
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_types_common
require %appGame.wtoai.wto_ai_world_common

[never_inline]
def public wto_slots_find(bots : WtoBotSlot[64]; eid : EntityId) : int
  let cap = min(WTO_MAX_BOTS, WTO_AI_MAX_TRACKED_BOTS)
  for i in range(cap)
    if bots[i].used && bots[i].eid == eid
      return i
  return -1

// Frees the unit's slot and clears engagement counters aimed at it; true when a slot was freed.
// The game releases the vehicle's control first (wto_drive_forget_bot).
[never_inline]
def public wto_slots_forget(var bots : WtoBotSlot[64]&; eid : EntityId) : bool
  let idx = wto_slots_find(bots, eid)
  if idx >= 0
    bots[idx] = WtoBotSlot()
  for i in range(WTO_MAX_BOTS)
    if bots[i].used && bots[i].tactics.engageTargetEid == eid
      bots[i].tactics.engageShotsNoEffect = 0
      bots[i].tactics.engageNoShotHalts = 0
      bots[i].tactics.engageTotalHaltSec = 0.0
  return idx >= 0

// The unit's slot, taking a free one for a new unit (then `created` is set); -1 when full.
[never_inline]
def public wto_slots_acquire(var bots : WtoBotSlot[64]&; eid : EntityId; army : int; now : float;
                             var created : bool&) : int
  let cap = min(WTO_MAX_BOTS, WTO_AI_MAX_TRACKED_BOTS)
  var freeIdx = -1
  for i in range(cap)
    if bots[i].used && bots[i].eid == eid
      bots[i].army = army
      bots[i].lastSeenAt = now
      return i
    if !bots[i].used && freeIdx < 0
      freeIdx = i
  if freeIdx >= 0
    bots[freeIdx] = WtoBotSlot()
    bots[freeIdx].used = true
    bots[freeIdx].eid = eid
    bots[freeIdx].army = army
    bots[freeIdx].lastSeenAt = now
    bots[freeIdx].nextTacticsAt = now - 0.01
    bots[freeIdx].nextNavAt = now - 0.01
    bots[freeIdx].route.nextReplanAt = now - 0.01
    created = true
  return freeIdx

// Clears the mission's bot slots.
[never_inline]
def public wto_slots_reset_all(var bots : WtoBotSlot[64]&)
  for i in range(WTO_MAX_BOTS)
    bots[i] = WtoBotSlot()

// Slots not refreshed by the pipeline for a while belong to units that are gone.
[never_inline]
def public wto_slots_drop_stale(var bots : WtoBotSlot[64]&; now : float)
  for i in range(WTO_MAX_BOTS)
    if bots[i].used && (now - bots[i].lastSeenAt) > 3.5
      bots[i] = WtoBotSlot()

[never_inline]
def public wto_slots_phys_available(bots : WtoBotSlot[64]) : bool
  if WTO_AI_NAV_MAX_PHYS_BOTS <= 0
    return false
  var count = 0
  for i in range(WTO_MAX_BOTS)
    if bots[i].used && bots[i].drive.routeBOwned && !bots[i].drive.routeAFallback
      count++
      if count >= WTO_AI_NAV_MAX_PHYS_BOTS
        return false
  return true

// A hit on `eid` (of team `army`, at `pos`, facing `hullFwd`) by `offEid`: confirms an effective shot
// of our firing bot (resetting its stalemate counters) and gives our damaged bot the direction of
// its attacker (revision plan 4.4; the impact point when the attacker is not in the snapshot).
// Within near awareness and line of sight the attacker is then seen at once (wto_ai_perceive_common).
[never_inline]
def public wto_slots_on_damage(world : WtoWorldSnap const&; var bots : WtoBotSlot[64]&; eid, offEid : EntityId;
                               army : int; pos, hullFwd, hitPos : float3; hpDropped : bool; now : float)
  let offBotIdx = wto_slots_find(bots, offEid)
  if offBotIdx >= 0 && bots[offBotIdx].army != army && bots[offBotIdx].aimPick.targetEid == eid
    bots[offBotIdx].aimPick.hitsHere++
  if offBotIdx >= 0 && bots[offBotIdx].army != army && hpDropped
    assume tac = bots[offBotIdx].tactics
    if tac.engageTargetEid == eid || bots[offBotIdx].perceive.targetEid == eid
      tac.engageShotsNoEffect = 0
      tac.engageNoShotHalts = 0
      tac.lastEffectAt = now
  let idx = wto_slots_find(bots, eid)
  if idx < 0
    return
  let offUnitIdx = wto_world_find_unit(world, offEid)
  if offUnitIdx >= 0 && world.units[offUnitIdx].army == bots[idx].army
    return
  var imp = hitPos - pos
  if offUnitIdx >= 0
    imp = world.units[offUnitIdx].pos - pos
  bots[idx].perceive.lastHitYawRad = (imp.x * imp.x + imp.z * imp.z) > 0.04 ? atan2(imp.z, imp.x) : atan2(hullFwd.z, hullFwd.x)
  bots[idx].perceive.revealEid = offEid
  bots[idx].perceive.revealUntil = now + WTO_AI_THREAT_HIT_MEMORY_SEC
  bots[idx].perceive.lastDamagedAt = now
  bots[idx].perceive.lastOffenderEid = offEid
  for i in range(WTO_MAX_EXPOSURE_TRACKS)
    if bots[idx].perceive.expEids[i] == offEid
      bots[idx].perceive.expHitAt[i] = now
