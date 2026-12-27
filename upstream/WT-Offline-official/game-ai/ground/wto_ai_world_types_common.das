// World snapshot POD data structures for units, wrecks, capture zones, tickets, and radio cues.
options indenting = 2
options no_global_heap = true
module wto_ai_world_types_common shared

require ecs

let public WTO_MAX_UNITS = 96
let public WTO_MAX_WRECKS = 64
let public WTO_MAX_CAPS = 8
let public WTO_MAX_DEATHS = 32
let public WTO_MAX_JAMS = 24
let public WTO_MAX_RADIO = 24

[safe_when_uninitialized]
struct public WtoUnitSnap
  eid : EntityId = INVALID_ENTITY_ID
  army : int = 0
  pos : float3 = float3(0.0, 0.0, 0.0)
  vel : float3 = float3(0.0, 0.0, 0.0)
  hullFwd : float3 = float3(1.0, 0.0, 0.0)
  hullFwd3 : float3 = float3(1.0, 0.0, 0.0)
  hullLeft : float3 = float3(0.0, 0.0, 1.0)
  gunDir : float3 = float3(0.0, 0.0, 0.0)
  hasGun : bool = false
  halfLen : float = 3.4
  halfWid : float = 1.75
  engineRpm : float = 0.0
  isAlive : bool = false
  isGround : bool = false
  isAir : bool = false
  // Fixed-wing aircraft (not a helicopter): a flight-model unit whose model behaviour is not `helicopter`.
  isFixedWing : bool = false
  isLightTag : bool = false
  isShooting : bool = false
  isBurn : bool = false
  isHuman : bool = false

[safe_when_uninitialized]
struct public WtoWreckSnap
  eid : EntityId = INVALID_ENTITY_ID
  pos : float3 = float3(0.0, 0.0, 0.0)
  hullFwd : float3 = float3(1.0, 0.0, 0.0)
  halfLen : float = 3.4
  halfWid : float = 1.75

[safe_when_uninitialized]
struct public WtoCapSnap
  zoneId : int = -1
  center : float3 = float3(0.0, 0.0, 0.0)
  radius : float = 25.0
  ownerArmy : int = 0
  progress : float = 0.0
  contested : bool = false

[safe_when_uninitialized]
struct public WtoDeathEvent
  pos : float3 = float3(0.0, 0.0, 0.0)
  army : int = 0
  at : float = -100.0

[safe_when_uninitialized]
struct public WtoJamZone
  pos : float3 = float3(0.0, 0.0, 0.0)
  untilAt : float = -100.0
  hits : int = 0

[safe_when_uninitialized]
struct public WtoRadioSpot
  pos : float3 = float3(0.0, 0.0, 0.0)
  army : int = 0
  targetEid : EntityId = INVALID_ENTITY_ID
  untilAt : float = -100.0

[safe_when_uninitialized]
struct public WtoWorldSnap
  valid : bool = false
  time : float = 0.0
  matchStartAt : float = -100.0
  unitCount : int = 0
  units : WtoUnitSnap[96]
  wreckCount : int = 0
  wrecks : WtoWreckSnap[64]
  deadIdCursor : int = 0
  recordedDeadEids : EntityId[64]
  battleMode : int = 0
  pveMode : bool = false
  zoneVersion : int = 0
  capCount : int = 0
  caps : WtoCapSnap[8]
  nextCapRefreshAt : float = -100.0
  nextGunSampleAt : float = -100.0
  battleCenter : float3 = float3(0.0, 0.0, 0.0)
  battleRadius : float = 0.0
  teamSpawnFromPoints : bool[3]
  teamSpawnValid : bool[3]
  teamSpawnCenter : float3[3]
  teamTickets : float[3]
  teamMaxTickets : float[3]
  ticketsValid : bool = false
  deathCursor : int = 0
  deaths : WtoDeathEvent[32]
  jamCursor : int = 0
  jams : WtoJamZone[24]
  radioCursor : int = 0
  radioSpots : WtoRadioSpot[24]
