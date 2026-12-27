// Simulator stand-in for the engine's DagorDataBlock module: a flat list of named string values,
// which is all the scripts' "wtoNav" requests use (add strings, read ints and strings back).
// The block-tree reads of the live AI (wto_ai_specs_common, wto_ai_traverse_common,
// wto_ai_weapon_profile_common) exist only for the compile check: the stub hierarchy is empty.
options indenting = 2
module DagorDataBlock shared public

require strings

enum DataBlockReadFlag
  ROBUST

enum DataBlockParamType
  TYPE_STRING
  TYPE_INT
  TYPE_REAL
  TYPE_BOOL
  TYPE_POINT2
  TYPE_POINT3
  TYPE_POINT4

[safe_when_uninitialized]
struct DataBlock
  names : array<string>
  values : array<string>
  paramCount : uint = 0u
  blockCount : uint = 0u

// A block that lives for the duration of `blk`, as the engine's `using`.
def using(blk : block<(var b : DataBlock) : void>)
  var b : DataBlock
  invoke(blk, b)
  delete b

def private datablock_find(blk : DataBlock const&; name : string) : int
  for i in range(length(blk.names))
    if blk.names[i] == name
      return i
  return -1

def add(var blk : DataBlock; name, value : string)
  blk.names |> push(name)
  blk.values |> push(value)

def add(var blk : DataBlock; name : string; value : bool)
  blk.names |> push(name)
  blk.values |> push(value ? "1" : "0")

// Replaces the first value called `name`, or adds it.
def sim_datablock_set(var blk : DataBlock; name, value : string)
  let at = datablock_find(blk, name)
  if at >= 0
    blk.values[at] = value
  else
    add(blk, name, value)

def datablock_getStr(blk : DataBlock const&; name, fallback : string) : string
  let at = datablock_find(blk, name)
  return at >= 0 ? blk.values[at] : fallback

def datablock_getInt(blk : DataBlock const&; name : string; fallback : int) : int
  let at = datablock_find(blk, name)
  return at >= 0 && !empty(blk.values[at]) ? to_int(blk.values[at]) : fallback

def datablock_getReal(blk : DataBlock const&; name : string; fallback : float) : float
  let at = datablock_find(blk, name)
  return at >= 0 && !empty(blk.values[at]) ? to_float(blk.values[at]) : fallback

def datablock_getBool(blk : DataBlock const&; name : string; fallback : bool) : bool
  let at = datablock_find(blk, name)
  if at < 0
    return fallback
  let v = blk.values[at]
  return v == "1" || v == "true" || v == "yes"

def datablock_getPoint2(blk : DataBlock const&; name : string; fallback : float2) : float2
  return fallback

def datablock_getPoint4(blk : DataBlock const&; index : int) : float4
  return float4(0.0, 0.0, 0.0, 0.0)

def datablock_getParamType(blk : DataBlock const&; index : uint) : int
  return int(DataBlockParamType.TYPE_POINT4)

def datablock_getBlockName(blk : DataBlock const&) : string
  return ""

def datablock_get_block_by_name(blk : DataBlock const&; name : string) : DataBlock?
  return null

def datablock_for_each_block(blk : DataBlock const&; name : string; cb : block<(var sub : DataBlock) : void>)
  pass

def datablock_for_each_block(blk : DataBlock const&; cb : block<(var sub : DataBlock) : void>)
  pass

def datablock_load_cached(path : string; flags : DataBlockReadFlag; cb : block<(var blk : DataBlock) : void>) : bool
  return false

// "name=value" lines, the text the simulator's native module reads.
def sim_datablock_text(blk : DataBlock const&) : string
  return build_string() <| $(var w)
    for i in range(length(blk.names))
      w |> write(blk.names[i])
      w |> write("=")
      w |> write(blk.values[i])
      w |> write("\n")

// Sets every "name=value" line of `text` in the block.
def sim_datablock_read(var blk : DataBlock; text : string)
  var from = 0
  let total = length(text)
  while from < total
    var stop = find(text, "\n", from)
    if stop < 0
      stop = total
    let eq = find(text, "=", from)
    if eq > from && eq < stop
      sim_datablock_set(blk, slice(text, from, eq), slice(text, eq + 1, stop))
    from = stop + 1