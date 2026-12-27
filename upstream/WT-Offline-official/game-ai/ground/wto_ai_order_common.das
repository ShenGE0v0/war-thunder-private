// Task order contract between the team commander and per-bot hull behavior.
// Every per-bot decision reads `WtoTaskOrder` rather than guessing team intent.
options indenting = 2
options no_global_heap = true
module wto_ai_order_common shared

let public WTO_MODE_UNKNOWN = 0
let public WTO_MODE_BTTL = 1
let public WTO_MODE_CONQ = 2
let public WTO_MODE_DOM = 3

let public WTO_CMD_ASSAULT = 0
let public WTO_CMD_FLANK = 1
let public WTO_CMD_OVERWATCH = 2
let public WTO_CMD_DEFEND = 3
let public WTO_CMD_RESERVE = 4
let public WTO_CMD_SPAA = 5

let public WTO_URGENCY_LOW = 0
let public WTO_URGENCY_MED = 1
let public WTO_URGENCY_HIGH = 2

// A SPAA holds its hull anywhere within this radius of its air-defense post. A post adopted in
// place, after the unit failed to reach its assigned one, is entered this close first.
let public WTO_ORDER_SPAA_HOLD_RADIUS_M : float = 25.0
let public WTO_ORDER_SPAA_ARRIVE_M : float = 8.0

[safe_when_uninitialized]
struct public WtoTaskOrder
  valid : bool = false
  role : int = 0
  capIndex : int = -1
  laneId : int = 0
  goalPos : float3 = float3(0.0, 0.0, 0.0)
  hasAltGoal : bool = false
  altGoalPos : float3 = float3(0.0, 0.0, 0.0)
  altCoverPos : float3 = float3(0.0, 0.0, 0.0)
  routeRelayValid : bool = false
  routeRelayPos : float3 = float3(0.0, 0.0, 0.0)
  relayReached : bool = false
  routeWaypoints : float3[8]
  routeWaypointCount : int = 0
  routeWaypointIdx : int = 0
  routeIdx : int = -1
  rallyHold : bool = false
  urgency : int = 1
  maxStopRangeM : float = 800.0
  assignedAt : float = -100.0
  expiresAt : float = -100.0
  cautious : bool = false
  overwatchOutside : bool = false
  hasWatchDir : bool = false
  watchDir : float3 = float3(1.0, 0.0, 0.0)
  hasCover : bool = false
  coverPos : float3 = float3(0.0, 0.0, 0.0)
  peekPos : float3 = float3(0.0, 0.0, 0.0)
  retreatPts : float3[4]
  retreatPtCount : int = 0
  preciseStance : bool = false
  departHoldUntil : float = -100.0
  spaaAnchorValid : bool = false
  spaaAnchorPos : float3 = float3(0.0, 0.0, 0.0)
  spaaRelocateAt : float = -100.0
  // En-route watchdog of a SPAA heading for its anchor: closest approach so far, when it was last
  // improved and from where. One switch to another post is allowed before it takes root in place.
  spaaWatchBestM : float = 9999.0
  spaaWatchAt : float = -100.0
  spaaWatchPos : float3 = float3(0.0, 0.0, 0.0)
  spaaPostSwitched : bool = false
  spaaSettleArrive : bool = false
  corridorId : int = 0
  corridorGateValid : bool = false
  corridorGateReached : bool = false
  corridorGatePos : float3 = float3(0.0, 0.0, 0.0)

[never_inline]
def public wto_order_is_offensive(role : int) : bool
  return role == WTO_CMD_ASSAULT || role == WTO_CMD_FLANK

// Self-preservation and kills take precedence over reaching a zone: every combat role may stand
// for a shot within maxEngageRangeM; urgency reflects time pressure only, not refusing to shoot.
[never_inline]
def public wto_order_max_stop_range(role, urgency : int; maxEngageRangeM : float) : float
  if role == WTO_CMD_SPAA
    return urgency == WTO_URGENCY_HIGH ? 180.0 : 220.0
  return maxEngageRangeM
