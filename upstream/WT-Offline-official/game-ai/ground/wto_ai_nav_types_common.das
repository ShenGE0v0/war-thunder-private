// Per-bot path, path-following, avoidance and unstick state (route / follow / avoid / unstick /
// nav modules) and the shared constants of the navigation layer.
options indenting = 2
options no_global_heap = true
module wto_ai_nav_types_common shared

// Corners a path may carry; matches WTO_NAV_RT_MAX_CORNERS of the native engine.
let public WTO_NAV_MAX_CORNERS = 96

// Where a bot's corridor came from.
let public WTO_ROUTE_SRC_NONE = 0
let public WTO_ROUTE_SRC_MESH = 1
let public WTO_ROUTE_SRC_STOCK = 2
let public WTO_ROUTE_SRC_RECOVER = 3

[safe_when_uninitialized]
struct public WtoRouteState
  corridor : float3[96]
  corridorLen : int = 0
  source : int = 0
  segIdx : int = 0
  segT : float = 0.0
  offTrackM : float = 0.0
  goal : float3 = float3(0.0, 0.0, 0.0)
  truncated : bool = false
  pending : bool = false
  ticket : int = 0
  pendingGoal : float3 = float3(0.0, 0.0, 0.0)
  nextReplanAt : float = -100.0
  replanRequested : bool = false
  tier : int = -1
  filter : int = 0
  lastStatus : int = -1
  goalUnreachable : bool = false
  unreachableGoal : float3 = float3(0.0, 0.0, 0.0)
  requests : int = 0
  noGoalCount : int = 0

[safe_when_uninitialized]
struct public WtoNavState
  steerDir : float3 = float3(1.0, 0.0, 0.0)
  lastBattlePos : float3 = float3(0.0)
  lastBattlePosValid : bool = false
  returningToBattle : bool = false
  frontClearM : float = 30.0
  rearClearM : float = 16.0
  frontTrafficSpeedCap : float = 99.0
  rearTrafficSpeedCap : float = 99.0
  onMesh : bool = false
  wallDistM : float = 99.0
  surfaceArea : int = 0
  chokepoint : bool = false
  bumperClearM : float = 99.0
  bumperBlockedSince : float = -100.0
  yieldUntil : float = -100.0
  yieldCooldownUntil : float = -100.0
  avoidActive : bool = false
  avoidTarget : float3 = float3(0.0, 0.0, 0.0)
  passEntry : float3 = float3(0.0, 0.0, 0.0)
  passExit : float3 = float3(0.0, 0.0, 0.0)
  passAtSide : bool = false
  passUntil : float = -100.0
  avoidSide : float = 0.0
  avoidSideUntil : float = -100.0
  avoidSpeedCap : float = 99.0
  blockedSince : float = -100.0
  contactSince : float = -100.0
  contactBodyPos : float3 = float3(0.0, 0.0, 0.0)
  contactBodyRadiusM : float = 0.0
  lastContactAt : float = -100.0
  lastContactPos : float3 = float3(0.0, 0.0, 0.0)
  contactRepeats : int = 0
  stuckOrigin : float3 = float3(0.0, 0.0, 0.0)
  stuckCheckAt : float = -100.0
  orbitCheckAt : float = -100.0
  orbitOrigin : float3 = float3(0.0, 0.0, 0.0)
  orbitAccumYaw : float = 0.0
  orbitPrevYaw : float = 0.0
  preciseArrival : bool = false
  unstickAnchor : float3 = float3(0.0, 0.0, 0.0)
  unstickLevel : int = 0
  unstickAttempts : int = 0
  lastUnstickAt : float = -100.0
  reverseTarget : float3 = float3(0.0, 0.0, 0.0)
  reverseUntil : float = -100.0
  unstickForward : bool = false
  reverseCount : int = 0
  unstickEvents : int = 0
  contactEvents : int = 0
  blockEvents : int = 0
  unreachableEvents : int = 0
  ridgeWithdrawEvents : int = 0

[safe_when_uninitialized]
struct public WtoVantagePostOut
  found : bool = false
  kind : int = 0
  stance : float3 = float3(0.0, 0.0, 0.0)
  hide : float3 = float3(0.0, 0.0, 0.0)
  watchDir : float3 = float3(1.0, 0.0, 0.0)
  hasAlt : bool = false
  altStance : float3 = float3(0.0, 0.0, 0.0)
  altHide : float3 = float3(0.0, 0.0, 0.0)
  retreatLen : int = 0
  retreatPts : float3[4]
  crossfire : float = 0.0
  routeDistM : float = 0.0

[safe_when_uninitialized]
struct public WtoVantageRouteOut
  found : bool = false
  pointCount : int = 0
  points : float3[24]
  lengthM : float = 0.0
