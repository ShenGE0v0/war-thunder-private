// Runs one simulated ground battle from a scenario file (sim/sim_scenario.das) and writes its trace
// to standard output. From the worktree's build folder:
//   daslang\bin\daslang.exe -v1syntax -project ..\native\wto-ai-sim\das\sim.das_project
//     ..\native\wto-ai-sim\das\run_battle.das -- --scenario <file.json> > battle.simlog
// The scenario names the folders of the map data: "maps" holds <level>.pois.json and
// <level>.wtonav, "geo" holds <level>.wtogeo. native\wto-ai-sim\run-battle.ps1 does this.
options indenting = 2

require %wtosim.sim_scenario
require %wtosim.sim_level
require %wtosim.sim_runner

def private arg_value(args : array<string>; name, fallback : string) : string
  for i in range(length(args) - 1)
    if args[i] == name
      return args[i + 1]
  return fallback

[export]
def main
  let args <- get_command_line_arguments()
  var sc : SimScenario
  var error = sim_scenario_load(arg_value(args, "--scenario", ""), sc)
  var lvl : SimLevel
  if error == ""
    error = sim_level_load(sc.maps, sc.geo, sc.level, sc.mission, sc.tag, lvl)
  if error != ""
    print("WTO_SIM|FAILED|reason={error}\n")
    return
  print("WTO_SIM|BATTLE|level={sc.level}|mission={sc.mission}|variant={sc.tag}|caps={length(lvl.caps)}|spawns={length(lvl.spawns1)}/{length(lvl.spawns2)}|vehicles={length(sc.vehicles)}|seed={sc.seed}\n")
  sim_run_battle(sc, lvl)
