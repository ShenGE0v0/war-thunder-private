options indenting = 2
options no_global_heap = true
module wto_ai_combat_types_common shared

require ecs
require %appGame.wtoai.wto_ai_missile_types_common

let public WTO_MAX_EXPOSURE_TRACKS = 8
let public WTO_MAX_VIS_SAMPLES = 6
let public WTO_HIT_CUE_SEC = 4.5
let public WTO_MAX_VEL_SAMPLES = 6
let public WTO_MAX_SHELL_PROFILES = 12

let public WTO_BLOCK_NONE = 0
let public WTO_BLOCK_TERRAIN = 1
let public WTO_BLOCK_OBJECT = 2
let public WTO_BLOCK_WRECK = 3
let public WTO_BLOCK_VEHICLE = 4
let public WTO_BLOCK_SMOKE = 5
let public WTO_BLOCK_FOLIAGE = 6

let public WTO_DENY_OK = 0
let public WTO_DENY_NO_TARGET = 1
let public WTO_DENY_NOT_READY = 2
let public WTO_DENY_HIT_PROB = 3
let public WTO_DENY_LONG_WINDOW = 4
let public WTO_DENY_AIM_ERR = 5
let public WTO_DENY_SETTLE = 6
let public WTO_DENY_BUDGET = 7
let public WTO_DENY_MUZZLE_HARD = 8
let public WTO_DENY_ARC_HARD = 9
let public WTO_DENY_FRIENDLY = 10
let public WTO_DENY_MULTI_GUN = 11
let public WTO_DENY_TRAVERSE = 12
let public WTO_DENY_BURST_PAUSE = 13
let public WTO_DENY_COUNT = 14

[safe_when_uninitialized]
struct public WtoShellProfile
  nameHash : uint = 0u
  speedMps : float = 880.0
  dragCx : float = 0.35
  massKg : float = 10.0
  caliberM : float = 0.09
  isSoftShell : bool = false
  isAntiArmor : bool = true
  isApfsds : bool = false
  penMm : float = 0.0
  guidance : int = 0
  rangeM : float = 0.0

[safe_when_uninitialized]
struct public WtoPerceiveState
  targetEid : EntityId = INVALID_ENTITY_ID
  targetIsAir : bool = false
  hasClearLos : bool = false
  visiblePointCount : int = 0
  visSampleCount : int = 0
  visSamples : float3[6]
  goodLosSec : float = 0.0
  visibleAimPt : float3 = float3(0.0, 0.0, 0.0)
  knownPos : float3 = float3(0.0, 0.0, 0.0)
  estVel : float3 = float3(0.0, 0.0, 0.0)
  velQuality : float = 0.0
  sampleTargetEid : EntityId = INVALID_ENTITY_ID
  sampleCount : int = 0
  sampleHead : int = 0
  samplePos : float3[6]
  sampleAt : float[6]
  wasEngaging : bool = false
  watchPos : float3 = float3(0.0, 0.0, 0.0)
  watchUntil : float = -100.0
  oppKey : uint = 0u
  oppBiasU : float = 0.0
  oppBiasV : float = 0.0
  oppSeeded : bool = false
  lastSeenAt : float = -100.0
  alertYawRad : float = 0.0
  alertUntil : float = -100.0
  cuePos : float3 = float3(0.0, 0.0, 0.0)
  cueDist : float = 9999.0
  cueUntil : float = -100.0
  lastDamagedAt : float = -100.0
  lastHitYawRad : float = 0.0
  lastOffenderEid : EntityId = INVALID_ENTITY_ID
  lastRadioSentAt : float = -100.0
  expEids : EntityId[8]
  expScore : float[8]
  expDanger : float[8]
  expGoodLosSec : float[8]
  expSeenAt : float[8]
  expPos : float3[8]
  expVis : int[8]
  expAimPt : float3[8]
  expVisPts : float3[48]
  expHitAt : float[8]
  revealEid : EntityId = INVALID_ENTITY_ID
  revealUntil : float = -100.0
  airEid : EntityId = INVALID_ENTITY_ID
  targetShotAt : float = -100.0
  targetFleeting : bool = false

// One discovered enemy in the bot's threat table (decision layer design, section 4).
[safe_when_uninitialized]
struct public WtoThreatEntry
  eid : EntityId = INVALID_ENTITY_ID
  seen : bool = false
  pos : float3 = float3(0.0, 0.0, 0.0)
  dist : float = 0.0
  aiming : bool = false
  seesMe : bool = false
  danger : float = 0.0

// Rebuilt every perception tick, with the highest danger overall and among visible contacts.
[safe_when_uninitialized]
struct public WtoThreatTable
  count : int = 0
  entries : WtoThreatEntry[8]
  topIdx : int = -1
  topVisibleIdx : int = -1

// Why the turret points where it does this frame (WtoTurretState.lookReason, replay trace).
let public WTO_LOOK_NONE = 0
let public WTO_LOOK_ENGAGE = 1
let public WTO_LOOK_THREAT = 2
let public WTO_LOOK_WATCH = 3
let public WTO_LOOK_MEMORY = 4
let public WTO_LOOK_CUE = 5
let public WTO_LOOK_SCAN = 6
let public WTO_LOOK_BELIEF = 7

// Turret channel (decision layer design, section 5): focus/look target and requested aim direction.
[safe_when_uninitialized]
struct public WtoTurretState
  lookEid : EntityId = INVALID_ENTITY_ID
  lookReason : int = 0
  wishDir : float3 = float3(1.0, 0.0, 0.0)

// Focused enemy (revision plan 4.1) shared by turret, trigger and hull facing.
[safe_when_uninitialized]
struct public WtoFocusState
  eid : EntityId = INVALID_ENTITY_ID
  since : float = -100.0
  pos : float3 = float3(0.0, 0.0, 0.0)
  danger : float = 0.0
  visible : bool = false
  urgent : bool = false

let public WTO_MAX_BELIEFS = 6

// Free-look observation direction, periodic glance, and fading threat-direction beliefs (4.2).
[safe_when_uninitialized]
struct public WtoObserveState
  dir : float3 = float3(1.0, 0.0, 0.0)
  nextGlanceAt : float = 0.0
  glanceUntil : float = -100.0
  glanceDir : float3 = float3(-1.0, 0.0, 0.0)
  glanceCount : int = 0
  lastGlanceBelief : bool = false
  nextCueGlanceAt : float = -100.0
  beliefYaw : float[6]
  beliefWeight : float[6]
  beliefAt : float[6]
  holdIdx : int = -1
  lastHitAt : float = -100.0

[safe_when_uninitialized]
struct public WtoWeaponBurst
  untilAt : float = -100.0
  pauseUntil : float = -100.0
  lastShotAt : float = -100.0

[safe_when_uninitialized]
struct public WtoTriggerState
  hitProb : float = 0.0
  hitProbAligned : float = 0.0
  hitProbStand : float = 0.0
  threshold : float = 1.0
  aimSlackDeg : float = 1.0
  wantSpeedMps : float = 99.0
  wantSpeedAt : float = -100.0
  targetEid : EntityId = INVALID_ENTITY_ID
  biasEpoch : int = 0
  burstUntil : float = -100.0
  burstPauseUntil : float = -100.0
  secondary : WtoWeaponBurst = WtoWeaponBurst()
  coaxial : WtoWeaponBurst = WtoWeaponBurst()
  machineGun : WtoWeaponBurst = WtoWeaponBurst()
  auxShots : int = 0
  atgmShots : int = 0
  specialMissile : WtoMissileState = WtoMissileState()
  secondaryMissile : WtoMissileState = WtoMissileState()

[safe_when_uninitialized]
struct public WtoGunTraverse
  known : bool = false
  yaw : float2 = float2(0.0, 0.0)
  pitch : float2 = float2(1.0, 0.0)
  hasPitchTable : bool = false
  pitchSector : float4 = float4(1.0, 0.0, 1.0, 0.0)

[safe_when_uninitialized]
struct public WtoMountFire
  shellHash : uint = 0u
  profileReady : bool = false
  shellValid : bool = false
  automatic : bool = false
  missileSets : uint = 0u
  rackTracked : bool = false
  rackBySet : int[12]
  shell : WtoShellProfile = WtoShellProfile()
  traverseReady : bool = false
  aimRequested : bool = false
  yawOffsetDeg : float = 0.0
  pitchOffsetDeg : float = 0.0
  offsetReady : bool = false
  traverse : WtoGunTraverse = WtoGunTraverse()

[safe_when_uninitialized]
struct public WtoFireState
  turretNo : int = -1
  traverseTurretNo : int = -1
  traverse : WtoGunTraverse = WtoGunTraverse()
  hullAimTarget : EntityId = INVALID_ENTITY_ID
  hullAimForPitch : bool = false
  mountCanAim : bool = true
  hullAimDir : float3 = float3(0.0, 0.0, 0.0)
  gunReady : bool = false
  reloading : bool = false
  gunDamaged : bool = false
  notReadySince : float = -100.0
  loadedBulletIdx : int = -1
  ammoRemaining : int = -1
  rackTurret : int = -1
  rackRounds : int = -1
  rackBySet : int[12]
  mounts : WtoMountFire[16]
  activeSpeedMps : float = 880.0
  activeDragCx : float = 0.35
  activeMassKg : float = 10.0
  activeCaliberM : float = 0.09
  activeIsApfsds : bool = false
  activeGuidance : int = 0
  pitchBlocked : bool = false
  pitchAtLimit : bool = false
  pitchClampSec : float = 0.0
  curYawDeg : float = 0.0
  curPitchDeg : float = 0.0
  prevPitchDeg : float = 0.0
  yawOffsetDeg : float = 0.0
  pitchOffsetDeg : float = 0.0
  offsetReady : bool = false
  cmdYawDeg : float = 0.0
  cmdPitchDeg : float = 0.0
  servoInit : bool = false
  nativeAimActive : bool = false
  sightPrimaryIndex : int = -1
  hasBarrelSight : bool = false
  barrelSight : float3 = float3(1.0, 0.0, 0.0)
  aimTargetEid : EntityId = INVALID_ENTITY_ID
  prevAimOffset : float3 = float3(0.0, 0.0, 0.0)
  prevAimAt : float = -100.0
  aimDriftDegSec : float = 0.0
  settleHoldSec : float = 0.0
  lastAligned : bool = false
  lastAimErrDeg : float = 0.0
  lastShotAt : float = -100.0
  prevLoadedAmmo : int = -1
  pendingShotConfirm : bool = false
  pendingShotAt : float = -100.0
  missileInFlightUntil : float = -100.0
  saclosTargetEid : EntityId = INVALID_ENTITY_ID
  saclosAimPt : float3 = float3(0.0, 0.0, 0.0)
  saclosGroup : int = -1
  cartridgeFired : int = 0
  cartridgeReloadUntil : float = -100.0
  lastDenyReason : int = 0
  lastDenyBlock : int = 0
  lastDenyLogAt : float = -100.0
  hardUnblockPending : bool = false
  nextHardUnblockAt : float = -100.0
  shotCount : int = 0
  shotErrSumDeg : float = 0.0
  maxShotErrDeg : float = 0.0
