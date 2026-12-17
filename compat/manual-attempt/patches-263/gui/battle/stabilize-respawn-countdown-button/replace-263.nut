    local mainBtnText = this.applyText
    if (!this.stayOnRespScreen && this.readyForRespawn && this.isApplyPressed) {
      let countdown = get_mp_respawn_countdown()
      if (countdown > 0)
        mainBtnText = "".concat(mainBtnText, loc("ui/parentheses/space", { text = "".concat(countdown, loc("mainmenu/seconds")) }))
    }
    this.selectBtnText = mainBtnText
    this.updateSelectButton()
    setRespawnSlotbarFields({ spawnButton = crew == null || !this.canChangeAircraft ? null
