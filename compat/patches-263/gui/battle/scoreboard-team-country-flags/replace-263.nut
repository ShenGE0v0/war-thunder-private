    let country = useOperatorFlagsInBattle ? unit.getOperatorCountry() : getCountryOverride(getUnitCountry(unit))
    u.appendOnce(getCountryFlagSubstitute(country), countries, true)
  }
  if (countries.len() == 0) {
    let roomKey = team == Team.B ? "country_axis" : "country_allies"
    foreach (flagCountry in getSessionLobbyPublicParam(roomKey, []))
      u.appendOnce(getCountryFlagSubstitute(getCountryOverride(flagCountry)), countries, true)
  }
  return countries
}
