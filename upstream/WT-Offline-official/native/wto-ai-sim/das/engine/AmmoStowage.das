// Simulator stand-in for the engine's AmmoStowage module: the per-ammo-type stowage flag the AI's
// ammunition sampler tests. The compile-check stubs report no stowed rounds.
options indenting = 2
module AmmoStowage shared public

enum AmmoState
  ENABLE_PER_AMMO_TYPES
