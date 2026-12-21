// Simulator stand-in for the game's %game.events module: the event and update types the ground
// AI runtime's handlers name. The compile-check stubs never raise them.
options indenting = 2
module events shared public

[safe_when_uninitialized]
struct Event
  dummy : int = 0

[safe_when_uninitialized]
struct EventMissionUnload
  dummy : int = 0

[safe_when_uninitialized]
struct EventEntityManagerBeforeClear
  dummy : int = 0

[safe_when_uninitialized]
struct EventEcsMissionLoaded
  dummy : int = 0

[safe_when_uninitialized]
struct EventOnUnitDead
  dummy : int = 0

[safe_when_uninitialized]
struct EventUnitBecameDead
  dummy : int = 0

[safe_when_uninitialized]
struct EventUnitRespawn
  dummy : int = 0

[safe_when_uninitialized]
struct EventZoneCaptured
  areaId : int = 0
  wasArmy : int = 0
  army : int = 0

[safe_when_uninitialized]
struct UpdateStageInfoAct
  curTime : float = 0.0
  dt : float = 0.0