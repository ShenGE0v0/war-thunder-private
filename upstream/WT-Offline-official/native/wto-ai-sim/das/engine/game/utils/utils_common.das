// Simulator stand-in for the game's %game.utils.utils_common module: defines the real-engine
// weapon helper wrappers here (not in Weapon.das) so missing requires fail compilation in the
// simulator just as they do in War Thunder.
options indenting = 2
module utils_common shared public

require DagorMath
require Weapon

def foreach_primary_gun(var weapons : WeaponsHolder; blk : block<(var weapon : Weapon?#) : void>)
  pass

def foreach_primary_gun(weapons : WeaponsHolder; blk : block<(weapon : Weapon const? const#) : void>)
  pass

def weapon_calcShootTm(weapon; unitTm : float3x4 const&; var outTm : float3x4&)
  outTm = unitTm
