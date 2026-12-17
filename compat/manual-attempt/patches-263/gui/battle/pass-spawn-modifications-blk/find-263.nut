  function requestAircraftAndWeapon(requestData) {
    if (this.requestInProgress)
      return

    this.aircraftCallbackPending = true
    set_aircraft_accepted_cb(this, this.aircraftAcceptedCb);
    let _taskId = requestAircraftAndWeaponWithSpare(requestData, requestData.idInCountry,
      requestData.respBaseId, requestData.spareUid)
    if (_taskId < 0) {
      set_aircraft_accepted_cb(null, null)
      this.aircraftCallbackPending = false
    }
    else {
      this.requestInProgress = true
      this.showTaskProgressBox(loc("charServer/purchase0"), function() { this.requestInProgress = false }.bindenv(this))

      this.lastRequestData = requestData
    }
  }

  function requestChangeUnitSilent() {
    let unit = this.getCurSlotUnit()
    if (!unit?.isHuman() || !this.canChangeAircraft || this.isApplyPressed) {
      this.isSilentRequestPending = false
      return
    }
    this.isSilentRequestPending = this.requestInProgress || !canRequestAircraftNow()
    if (this.isSilentRequestPending)
      return

    let requestData = this.getSelectedRequestData(true)
    if (!requestData)
      return

    this.aircraftCallbackPending = true
    set_aircraft_accepted_cb(this, this.silentAircraftAcceptedCb);
    let _taskId = requestAircraftAndWeaponWithSpare(requestData, requestData.idInCountry,
      requestData.respBaseId, requestData.spareUid)
    if (_taskId < 0) {
      set_aircraft_accepted_cb(null, null)
      this.aircraftCallbackPending = false
    }
    else {
      this.requestInProgress = true
      this.lastRequestData = requestData
    }
  }
