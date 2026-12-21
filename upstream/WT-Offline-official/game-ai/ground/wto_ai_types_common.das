// Shared zero-heap POD data structures and domain constants for WTOffline's ground AI pipeline.
options indenting = 2
options no_global_heap = true
module wto_ai_types_common shared

require ecs
require %appGame.wtoai.wto_ai_world_types_common public
require %appGame.wtoai.wto_ai_order_common
require %appGame.wtoai.wto_ai_combat_types_common
require %appGame.wtoai.wto_ai_nav_types_common

let public WTO_MAX_BOTS = 64
let public WTO_MAX_WEAK_POINTS = 32

let public WTO_ROLE_MEDIUM = 0
let public WTO_ROLE_LIGHT = 1
let public WTO_ROLE_HEAVY = 2
let public WTO_ROLE_TD = 3
let public WTO_ROLE_SPAA = 4

let public WTO_STATE_MARCH = 0
let public WTO_STATE_RUN_AND_GUN = 1
let public WTO_STATE_SHORT_HALT = 3
let public WTO_STATE_RETREAT_COVER = 4
let public WTO_STATE_COVER_RELOAD = 5
let public WTO_STATE_HULL_ANGLE = 7
let public WTO_STATE_REPOSITION = 8
let public WTO_STATE_DISABLED = 9
let public WTO_STATE_DISPERSE = 10
let public WTO_STATE_RIDGE_WITHDRAW = 11
let public WTO_STATE_PEEK_OUT = 12

// Hull channel behaviors, chosen by score in
// wto_ai_behavior_common.das; each runs as one or more WTO_STATE_* actions. REPAIR and WITHDRAW
// are not scored: they take over at once.
let public WTO_BHV_ADVANCE = 0
let public WTO_BHV_ENGAGE = 1
let public WTO_BHV_HALT = 2
let public WTO_BHV_COVER = 3
let public WTO_BHV_REPOSITION = 4
let public WTO_BHV_HOLD = 5
let public WTO_BHV_DISPERSE = 6
let public WTO_BHV_WITHDRAW = 7
let public WTO_BHV_REPAIR = 8
let public WTO_BHV_COUNT = 9

let public WTO_DRIVE_HALT = 0
let public WTO_DRIVE_CRUISE = 1
let public WTO_DRIVE_PIVOT = 2
let public WTO_DRIVE_REVERSE = 3

[safe_when_uninitialized]
struct public WtoVehicleSpec
  ready : bool = false
  role : int = 0
  hasVertStab : bool = false
  turretYawSpd : float = 24.0
  turretPitchSpd : float = 8.0
  muzzleSpeedMps : float = 880.0
  shellDragCx : float = 0.35
  shellMassKg : float = 10.0
  shellCaliberM : float = 0.09
  shellCount : int = 0
  shells : WtoShellProfile[12]
  isAutocannon : bool = false
  reloadSec : float = 0.0
  isPureLauncher : bool = false
  hasTurret : bool = true
  hasAtgm : bool = false
  halfLen : float = 3.4
  halfWid : float = 1.75
  isTracked : bool = true
  canPivot : bool = false
  vMaxFwd : float = 13.5
  vMaxRev : float = 3.2
  gunSpreadDeg : float = 0.05
  maxWeaponRangeM : float = 2000.0
  isGuidedAtgm : bool = false
  muzzleHeightM : float = 1.85
  hullHeightM : float = 1.15
  eyeHeightM : float = 2.15
  hasLaserRf : bool = false
  hasOpticalRf : bool = false
  hasApfsds : bool = false
  bestShellSpeedMps : float = 880.0
  bestShellDragCx : float = 0.35
  effectiveRangeM : float = 900.0
  snapRangeM : float = 260.0
  specialAtgmOptical : bool = false
  primaryCartridge : int = 0
  // Split air-defence master vehicle metadata (from unit blk supportPlanes[isSlave=yes]).
  isSplitSam : bool = false
  splitSamSlaveClass : string = ""
  splitSamSlaveCount : int = 0
  splitSamDeploySec : float = 3.0

[safe_when_uninitialized]
struct public WtoCrowdInfo
  nearestAllyEid : EntityId = INVALID_ENTITY_ID
  nearestAllyDistM : float = 999.0
  nearPersonalCount : int = 0
  clusterAllyCount : int = 0
  repulseDirXZ : float3 = float3(0.0, 0.0, 0.0)
  isCrowded : bool = false

[safe_when_uninitialized]
struct public WtoCrowdSummary
  crowdedBotCount : int = 0
  maxClusterSize : int = 1
  minPairDistM : float = 999.0
  disperseEvents : int = 0

// What the bot's hull is doing about its current duel or unseen contact (Q2, replay trace).
let public WTO_DUEL_NONE = 0
let public WTO_DUEL_STAND = 1
let public WTO_DUEL_HIDE = 2
let public WTO_DUEL_PEEK = 3
let public WTO_DUEL_COVER_ADV = 4
let public WTO_DUEL_PUSH = 5
let public WTO_DUEL_SEEK = 6
let public WTO_DUEL_AMBUSH = 7

[safe_when_uninitialized]
struct public WtoDuelState
  choice : int = 0
  hasPeek : bool = false
  peekPos : float3 = float3(0.0, 0.0, 0.0)
  peekTargetPos : float3 = float3(0.0, 0.0, 0.0)
  peekTargetValid : bool = false
  peekEnemyEid : EntityId = INVALID_ENTITY_ID
  peekUntil : float = -100.0
  advCoverGoal : float3 = float3(0.0, 0.0, 0.0)
  advCoverValid : bool = false
  advCoverUntil : float = -100.0
  ambushSince : float = -100.0
  seekFailedAt : float = -100.0
  seekSide : float = 1.0

[safe_when_uninitialized]
struct public WtoTacticsState
  state : int = 0
  stateEnteredAt : float = -100.0
  moveGoal : float3 = float3(0.0, 0.0, 0.0)
  desiredSpeedMps : float = 10.0
  haltEnterAt : float = -100.0
  haltStartShots : int = 0
  shortHaltCooldownUntil : float = -100.0
  immobilized : bool = false
  lastCoverPos : float3 = float3(0.0, 0.0, 0.0)
  lastCoverValid : bool = false
  lastCoverAt : float = -100.0
  retreatTarget : float3 = float3(0.0, 0.0, 0.0)
  retreatUntil : float = -100.0
  retreatReverse : bool = false
  retreatPath : float3[4]
  retreatPathLen : int = 0
  retreatPathIdx : int = 0
  retreatMoveCheckAt : float = -100.0
  retreatMoveOrigin : float3 = float3(0.0, 0.0, 0.0)
  repositionGoal : float3 = float3(0.0, 0.0, 0.0)
  repositionOrigin : float3 = float3(0.0, 0.0, 0.0)
  repositionActive : bool = false
  engageTargetEid : EntityId = INVALID_ENTITY_ID
  engageShotsNoEffect : int = 0
  engageObservedShots : int = 0
  engageNoShotHalts : int = 0
  engageTotalHaltSec : float = 0.0
  lastEffectAt : float = -100.0
  repairCoverGoal : float3 = float3(0.0, 0.0, 0.0)
  repairCoverValid : bool = false
  spaaYieldAir : bool = false
  onExposedRidge : bool = false
  ridgeEnterAt : float = -100.0
  ridgeShotsStart : int = 0
  ridgeFailedAt : float = -100.0
  withdrawAnchor : float3 = float3(0.0, 0.0, 0.0)
  withdrawUntil : float = -100.0
  clearLofUntil : float = -100.0
  clearLofGoal : float3 = float3(0.0, 0.0, 0.0)
  blockedAimSince : float = -100.0
  proactiveCoverGoal : float3 = float3(0.0, 0.0, 0.0)
  proactiveHidePos : float3 = float3(0.0, 0.0, 0.0)
  proactiveCoverValid : bool = false
  proactiveCoverUntil : float = -100.0
  stationExposedAt : float = -100.0
  exposedStationPos : float3 = float3(0.0, 0.0, 0.0)
  // Hull channel (decision layer design, section 7): the chosen behavior, its score, since when
  // it runs, when to score again, and what the last scoring saw (a change scores at once).
  behavior : int = 0
  behaviorScore : float = 0.0
  behaviorSince : float = -100.0
  nextScoreAt : float = 0.0
  scoredHasTarget : bool = false
  scoredReloading : bool = false
  scoredNearThreat : bool = false
  scoredDamageAt : float = -100.0
  coverFailedAt : float = -100.0
  // Facing constraint (7.3): the hull should point along faceDir (within the facing tolerance)
  // when it stands; threatDir is the threat it faces. reverseTravel: drive the route backwards
  // to keep the front toward that threat, decided at reverseSince.
  faceActive : bool = false
  faceDir : float3 = float3(1.0, 0.0, 0.0)
  faceThreatDir : float3 = float3(1.0, 0.0, 0.0)
  faceFromThreat : bool = false
  faceForGun : bool = false
  reverseTravel : bool = false
  reverseSince : float = -100.0
  duel : WtoDuelState = WtoDuelState()
  transitTargetEid : EntityId = INVALID_ENTITY_ID
  transitShotsTaken : int = 0
  transitSuppressUntil : float = -100.0

[safe_when_uninitialized]
struct public WtoDriveCmd
  valid : bool = false
  mode : int = 0
  targetPos : float3 = float3(0.0, 0.0, 0.0)
  desiredDir : float3 = float3(1.0, 0.0, 0.0)
  speedMps : float = 0.0
  frontClearM : float = 30.0
  rearClearM : float = 16.0

[safe_when_uninitialized]
struct public WtoDriveState
  routeBOwned : bool = false
  routeAFallback : bool = false
  failLogged : bool = false
  nextControlRequestAt : float = -1.0
  deadEchoSec : float = 0.0
  prevYaw : float = 0.0
  prevYawAt : float = -100.0
  omegaYawRad : float = 0.0
  prevThr : float = 0.0
  prevStr : float = 0.0
  lastVFwd : float = 0.0

// Per-bot bookkeeping of the battle statistics (wto_ai_stats_common.das).
[safe_when_uninitialized]
struct public WtoBotStats
  spotEid : EntityId = INVALID_ENTITY_ID
  spotAt : float = -100.0
  spotShots : int = 0
  spotPending : bool = false
  lastShots : int = 0
  lastAuxShots : int = 0
  lastAtgmShots : int = 0
  nextSampleAt : float = 0.0

// The exposed part of the engaged target the bot aims at (wto_ai_aim_pick_common): an offset in the
// target's hull frame, and the hits and shots there since it was chosen.
[safe_when_uninitialized]
struct public WtoAimPick
  targetEid : EntityId = INVALID_ENTITY_ID
  hasOff : bool = false
  localOff : float3 = float3(0.0, 0.0, 0.0)
  hitsHere : int = 0
  epochAtPick : int = 0
  switches : int = 0
  // Weak-point candidates chosen by the live damage-model scan, highest score first.
  // Offsets use the target hull frame, so they follow target movement and hull rotation.
  // They are refreshed on a timer or when the hull turns; turret-mounted points can drift
  // slightly while the target turret rotates independently between refreshes.
  weakCount : int = 0
  weakIndex : int = 0
  weakOff : float3[32]
  weakNextAt : float = -100.0
  weakBulletIdx : int = -1
  weakTurretNo : int = -1
  weakHullFwd : float3 = float3(0.0, 0.0, 0.0)
  weakSpeedMps : float = 0.0
  weakMassKg : float = 0.0
  weakCaliberM : float = 0.0

[safe_when_uninitialized]
struct public WtoBotSlot
  used : bool = false
  eid : EntityId = INVALID_ENTITY_ID
  army : int = 0
  lastSeenAt : float = -100.0
  prepared : bool = false
  nextTacticsAt : float = -100.0
  nextNavAt : float = -100.0
  spec : WtoVehicleSpec = WtoVehicleSpec()
  crowd : WtoCrowdInfo = WtoCrowdInfo()
  order : WtoTaskOrder = WtoTaskOrder()
  perceive : WtoPerceiveState = WtoPerceiveState()
  tactics : WtoTacticsState = WtoTacticsState()
  route : WtoRouteState = WtoRouteState()
  nav : WtoNavState = WtoNavState()
  driveCmd : WtoDriveCmd = WtoDriveCmd()
  drive : WtoDriveState = WtoDriveState()
  fire : WtoFireState = WtoFireState()
  stats : WtoBotStats = WtoBotStats()
  threat : WtoThreatTable = WtoThreatTable()
  turret : WtoTurretState = WtoTurretState()
  trigger : WtoTriggerState = WtoTriggerState()
  aimPick : WtoAimPick = WtoAimPick()
  focus : WtoFocusState = WtoFocusState()
  observe : WtoObserveState = WtoObserveState()
