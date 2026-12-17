// Simulator stand-in for the game's repair system events.
options indenting = 2
module repair_system_events shared public

struct EventRepairSystemRequestRepair
  repair : bool
