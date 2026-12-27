// Simulator stand-in for the engine's FlightModelWrap module: the rough launch velocity setter
// used by stock drone_launcher.das and the interceptor module (compile check only).
options indenting = 2
module FlightModelWrap shared public

[safe_when_uninitialized]
struct FlightModelState
  vel : float3 = float3(0.0, 0.0, 0.0)

def flight_model_setVelocityRough(var state : FlightModelState; vel : float3)
  state.vel = vel
