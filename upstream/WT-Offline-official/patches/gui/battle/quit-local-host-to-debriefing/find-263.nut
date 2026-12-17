function quitToDebriefing(owner) {
  disableOrders()
  quit_to_debriefing()
  interrupt_multiplayer(true)
  HudBattleLog.reset()
  resumeFlightMenuRaw(owner)
}

function sendDisconnectMessage(owner) {
  broadcastEvent("PlayerQuitMission")
  if (is_multiplayer()) {
    leave_mp_session()
    resumeFlightMenuRaw(owner)
  }
  else
    quitToDebriefing(owner)
}
