// Simulator stand-in for the engine's Ballistics module: the low firing angle that brings a shell
// at `speed` from `from` to `to` under gravity, without drag.
options indenting = 2
module Ballistics shared public

require math

let private GRAVITY = 9.81

def calculate_arc_low_start_dir(from : float3; var to : float3&; speed : float; var outDir : float3&) : bool
  let delta = to - from
  let horiz = sqrt(delta.x * delta.x + delta.z * delta.z)
  if horiz < 1.0e-3 || speed <= 0.0
    return false
  let v2 = speed * speed
  let disc = v2 * v2 - GRAVITY * (GRAVITY * horiz * horiz + 2.0 * delta.y * v2)
  if disc < 0.0
    return false
  let tanA = (v2 - sqrt(disc)) / (GRAVITY * horiz)
  let cosA = 1.0 / sqrt(1.0 + tanA * tanA)
  outDir = float3(delta.x / horiz * cosA, tanA * cosA, delta.z / horiz * cosA)
  return true
