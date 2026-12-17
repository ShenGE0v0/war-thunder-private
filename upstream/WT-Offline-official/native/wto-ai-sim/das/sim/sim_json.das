// Small readers over daslib/json for the simulator's input files.
options indenting = 2
module sim_json shared public

require daslib/json

def json_field(obj : JsonValue const?; key : string) : JsonValue const?
  if obj == null || !(obj.value is _object)
    return null
  var found : JsonValue const? = null
  get(obj.value as _object, key) <| $(v)
    found = v
  return found

def json_str(obj : JsonValue const?; key : string) : string
  let v = json_field(obj, key)
  return (v != null && v.value is _string) ? v.value as _string : ""

// Numbers come as doubles, whole numbers as long integers.
def json_to_float(v : JsonValue const?) : float
  if v == null
    return 0.0
  if v.value is _number
    return float(v.value as _number)
  if v.value is _longint
    return float(v.value as _longint)
  return 0.0

def json_num(obj : JsonValue const?; key : string) : float
  return json_to_float(json_field(obj, key))

def json_bool(obj : JsonValue const?; key : string) : bool
  let v = json_field(obj, key)
  return v != null && v.value is _bool && v.value as _bool

def json_len(arr : JsonValue const?) : int
  return (arr != null && arr.value is _array) ? length(arr.value as _array) : 0

def json_at(arr : JsonValue const?; i : int) : JsonValue const?
  return (arr != null && arr.value is _array && i < length(arr.value as _array)) ? (arr.value as _array)[i] : null

// The two numbers of a [a, b] array.
def json_pair(obj : JsonValue const?; key : string; fallback : float2) : float2
  let v = json_field(obj, key)
  return json_len(v) >= 2 ? float2(json_to_float(json_at(v, 0)), json_to_float(json_at(v, 1))) : fallback
