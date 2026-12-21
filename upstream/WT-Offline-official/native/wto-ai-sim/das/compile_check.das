// Compile-only check of the ground AI code the simulator's own battle loop does not load: the
// live weak-point selector and the live game runtime (wto_ai_runtime.das with all of its module
// dependencies). It runs through the simulator's project map, so the simulator's engine
// stand-ins must match the game's signatures; a clean exit means the scripts type-check against
// those stand-ins, not that they behave like the game.
//
//   build\daslang\bin\daslang.exe -v1syntax -no-module-cache -project native\wto-ai-sim\das\sim.das_project ^
//     native\wto-ai-sim\das\compile_check.das
//
// Run it from build\ . -no-module-cache avoids daslang's AST writeback cache: this daScript
// revision crashes in its serializer (SerializeVisitor::serializeField) on the stub modules.
options indenting = 2

require wto_sim
require %appGame.wtoai.wto_ai_weak_point_live
require %appGame.wtoai.wto_ai_aim_pick_common
require %appGame.wtoai.wto_ai_split_sam_common
require %appGame.wtoai.wto_ai_runtime

[export]
def main
  print("WTO_COMPILE_CHECK|OK|weak_point+split_sam+runtime\n")
