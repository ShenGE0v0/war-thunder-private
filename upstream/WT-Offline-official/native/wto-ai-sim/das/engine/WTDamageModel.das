// Simulator stand-in for the engine's WTDamageModel module: the result of a projectile damage test
// against a target entity. The compile-check stub never reports penetration.
options indenting = 2
module WTDamageModel shared public

require math
require ecs
require PropsManager

// Values from aces.exe 2.63.0.15 (enum registration near .text 0x3f294e0).
enum TestResult
  EMPTY
  RICOCHET
  NOT_PENETRATE
  INEFFECTIVE
  POSSIBLE_EFFECTIVE
  EFFECTIVE

[safe_when_uninitialized]
struct CriticalDamageTesterParams
  speed : float = 0.0
  distance : float = 0.0
  rayStart : float3 = float3(0.0, 0.0, 0.0)
  rayDir : float3 = float3(0.0, 0.0, 1.0)
  rayLength : float = 0.0
  testSecondaryShatters : bool = false
  testExplosion : bool = false
  volumetricShell : bool = false

// The game's using() hands the block a temporary parameter structure by pointer. Stock daScript's
// builtin using() only covers das_string, so the simulator declares this overload for the type.
// It is a compile-check stub: the block is type-checked but not run.
def using(blk : block<(var params : CriticalDamageTesterParams#) : void>)
  pass

def critical_damage_test(eid : EntityId; shellId : PropsId; params : CriticalDamageTesterParams#) : int
  return int(TestResult.NOT_PENETRATE)