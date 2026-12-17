// Simulator stand-in for the engine's DagorDataBlock module: a flat list of named string values,
// which is all the scripts' "wtoNav" requests use (add strings, read ints and strings back).
options indenting = 2
module DagorDataBlock shared public

require strings

struct DataBlock
  names : array<string>
  values : array<string>

// A block that lives for the duration of `blk`, as the engine's `using`.
def using(blk : block<(var b : DataBlock) : void>)
  var b : DataBlock
  invoke(blk, b)
  delete b

def private datablock_find(blk : DataBlock; name : string) : int
  for i in range(length(blk.names))
    if blk.names[i] == name
      return i
  return -1

def add(var blk : DataBlock; name, value : string)
  blk.names |> push(name)
  blk.values |> push(value)

// Replaces the first value called `name`, or adds it.
def sim_datablock_set(var blk : DataBlock; name, value : string)
  let at = datablock_find(blk, name)
  if at >= 0
    blk.values[at] = value
  else
    add(blk, name, value)

def datablock_getStr(blk : DataBlock; name, fallback : string) : string
  let at = datablock_find(blk, name)
  return at >= 0 ? blk.values[at] : fallback

def datablock_getInt(blk : DataBlock; name : string; fallback : int) : int
  let at = datablock_find(blk, name)
  return at >= 0 && !empty(blk.values[at]) ? to_int(blk.values[at]) : fallback

def datablock_getReal(blk : DataBlock; name : string; fallback : float) : float
  let at = datablock_find(blk, name)
  return at >= 0 && !empty(blk.values[at]) ? to_float(blk.values[at]) : fallback

def datablock_getBool(blk : DataBlock; name : string; fallback : bool) : bool
  let at = datablock_find(blk, name)
  if at < 0
    return fallback
  let v = blk.values[at]
  return v == "1" || v == "true" || v == "yes"

// "name=value" lines, the text the simulator's native module reads.
def sim_datablock_text(blk : DataBlock) : string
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
