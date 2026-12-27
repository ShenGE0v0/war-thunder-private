// Simulator stand-in for the engine's PropsManager module: the projectile identifier a damage
// test takes. The compile-check stubs own no props database, so PropsId.valid stays false.
// The real PropsId exposes getName()/getType() methods; the stub keeps them as plain fields so
// the live AI's dot reads on nullable bullet pointers type-check in open-source daScript.
options indenting = 2
module PropsManager shared public

require strings

[safe_when_uninitialized]
struct PropsId
  valid : bool = false
  spacked : int = -1
  getName : string = ""
  getType : string = ""

def PropsId(packed : int) : PropsId
  var p : PropsId
  p.spacked = packed
  return p
