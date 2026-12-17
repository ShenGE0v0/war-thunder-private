// Each vehicle and trigger group has one deferred check. Reservations carry the shooter and
// target identities; the callers still revalidate the weapon and the shot on the current frame.
options indenting = 2
options no_global_heap = true
module wto_ai_fire_budget_common shared

require ecs
require %appGame.wtoai.wto_ai_config_common
require %appGame.wtoai.wto_ai_types_common

let public WTO_FIRE_CHECK_PRIMARY = 0
let public WTO_FIRE_CHECK_SECONDARY = 1
let public WTO_FIRE_CHECK_COAXIAL = 2
let public WTO_FIRE_CHECK_MACHINE_GUN = 3
let public WTO_FIRE_CHECK_MISSILE = 4
let private WTO_FIRE_CHECK_GROUPS = 5
let private WTO_FIRE_CHECK_COUNT = WTO_MAX_BOTS * WTO_FIRE_CHECK_GROUPS

[safe_when_uninitialized]
struct public WtoFireCheckRequest
  shooter : EntityId = INVALID_ENTITY_ID
  target : EntityId = INVALID_ENTITY_ID
  expiresAt : float = 0.0
  waiting : bool = false
  granted : bool = false
  expired : bool = false

[safe_when_uninitialized]
struct public WtoFireBudget
  requests : WtoFireCheckRequest[WTO_FIRE_CHECK_COUNT]
  nextPrimary : int = 0
  nextAuxiliary : int = 0
  spare : int = 0
  preferPrimary : bool = true
  expiresAtForNewRequest : float = 0.0

def private wto_fire_budget_refresh(bots : WtoBotSlot[64] const&; now : float; var budget : WtoFireBudget&) : bool
  var hasAuxiliary = false
  for i in range(WTO_FIRE_CHECK_COUNT)
    assume request = budget.requests[i]
    request.expired = false
    if request.shooter == INVALID_ENTITY_ID
      continue
    assume bot = bots[i % WTO_MAX_BOTS]
    let sameEngagement = bot.used && request.shooter == bot.eid && request.target == bot.perceive.targetEid
    if !request.waiting || !sameEngagement
      request = WtoFireCheckRequest()
      continue
    if now >= request.expiresAt
      request = WtoFireCheckRequest()
      request.expired = true
      continue
    request.waiting = false
    request.granted = false
    hasAuxiliary = hasAuxiliary || i >= WTO_MAX_BOTS
  return hasAuxiliary

def private wto_fire_budget_reserve(first, count, limit : int;
                                    var requests : WtoFireCheckRequest[WTO_FIRE_CHECK_COUNT]&; var next : int&) : int
  let start = next
  var reserved = 0
  var firstExpired = -1
  for offset in range(count)
    if reserved >= limit
      break
    let i = (start + offset) % count
    assume request = requests[first + i]
    if request.expired && firstExpired < 0
      firstExpired = i
    if request.shooter != INVALID_ENTITY_ID
      request.granted = true
      next = (i + 1) % count
      reserved++
  // A new request from an expired position can take its turn on the next frame.
  if firstExpired >= 0
    next = firstExpired
  return reserved

[never_inline]
def public wto_fire_budget_begin_frame(bots : WtoBotSlot[64] const&; now : float; limit : int; var budget : WtoFireBudget&)
  let hasAuxiliary = wto_fire_budget_refresh(bots, now, budget)
  // Reserve a turn for waiting auxiliary groups. A one-check limit alternates the two queues.
  let holdAux = hasAuxiliary && (limit > 1 || !budget.preferPrimary)
  let primary = wto_fire_budget_reserve(0, WTO_MAX_BOTS, limit - (holdAux ? 1 : 0), budget.requests, budget.nextPrimary)
  let aux = wto_fire_budget_reserve(WTO_MAX_BOTS, WTO_FIRE_CHECK_COUNT - WTO_MAX_BOTS,
    limit - primary, budget.requests, budget.nextAuxiliary)
  budget.spare = limit - primary - aux
  budget.expiresAtForNewRequest = now + WTO_AI_FC_MAX_CHECK_WAIT_SEC
  if limit == 1 && budget.spare == 0
    budget.preferPrimary = aux > 0

[never_inline]
def public wto_fire_budget_take(slotIndex, group : int; slot : WtoBotSlot const&; var budget : WtoFireBudget&;
                                missilePriority : bool = false) : bool
  assume request = budget.requests[group * WTO_MAX_BOTS + slotIndex]
  let sameTarget = request.shooter == slot.eid && request.target == slot.perceive.targetEid
  if request.granted
    request = WtoFireCheckRequest()
    if sameTarget
      return true
    budget.spare++
  if budget.spare > 0
    request = WtoFireCheckRequest()
    budget.spare--
    return true
  if missilePriority && group != WTO_FIRE_CHECK_PRIMARY
    assume primary = budget.requests[slotIndex]
    if primary.granted && primary.shooter == slot.eid && primary.target == slot.perceive.targetEid
      primary = WtoFireCheckRequest()
      request = WtoFireCheckRequest()
      return true
  if !sameTarget
    request.shooter = slot.eid
    request.target = slot.perceive.targetEid
    request.expiresAt = budget.expiresAtForNewRequest
  request.waiting = true
  return false

// A vehicle can finish its update without using every reservation. Release those checks to
// other weapons this frame. Keep requests that still asked for a check and were deferred.
[never_inline]
def public wto_fire_budget_release_unused(slotIndex : int; var budget : WtoFireBudget&)
  for group in range(WTO_FIRE_CHECK_GROUPS)
    assume request = budget.requests[group * WTO_MAX_BOTS + slotIndex]
    if request.shooter == INVALID_ENTITY_ID
      continue
    if request.granted
      budget.spare++
    if !request.waiting
      request = WtoFireCheckRequest()
