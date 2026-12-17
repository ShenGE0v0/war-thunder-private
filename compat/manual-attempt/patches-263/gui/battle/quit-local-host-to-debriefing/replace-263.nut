function quitToDebriefing(owner) {
  disableOrders()
  quit_to_debriefing()
  interrupt_multiplayer(true)
  // The LocalMP debriefing can still show this log after the host has stopped.
  if (require("nestdb").ndbTryRead(["wto", "activeBattle"]) == null)
    HudBattleLog.reset()
  resumeFlightMenuRaw(owner)
}

function sendDisconnectMessage(owner) {
  broadcastEvent("PlayerQuitMission")
  if (is_multiplayer() && !is_mplayer_host()) {
    leave_mp_session()
    resumeFlightMenuRaw(owner)
  }
  else
    quitToDebriefing(owner)
}

function onQuitMission(owner) {
  if (is_offline_version() && !ludeo?.is_running())
    return restart_mission()

  if (is_replay_playing()) {
    quitToDebriefing(owner)
  }
  else if (get_mission_status() == MISSION_STATUS_RUNNING) {
    local text = ""
    if (is_mplayer_host() && get_game_mode() != GM_DOMINATION)
      text = loc("flightmenu/questionQuitMissionHost")
