// Simulator stand-in for the engine's WTBallistics module: the shell penetration summary the live
// spec loader reads from a weapon DataBlock. The compile-check stubs have no shell data.
options indenting = 2
module WTBallistics shared public

require DagorDataBlock

def calc_max_penetration(blk : DataBlock const&) : float
  return 0.0
