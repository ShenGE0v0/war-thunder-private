// Simulator stand-in for the engine's app module: the compile-check stubs have no running app.
options indenting = 2
module app shared public

[safe_when_uninitialized]
struct App
  usefulTotalTime : float = 0.0
  isMultiplayerGame : bool = false

def get_app() : App?
  return null

def is_app_in_flight() : bool
  return false