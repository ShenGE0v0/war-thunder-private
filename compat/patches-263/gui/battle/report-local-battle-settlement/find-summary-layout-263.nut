function topBarLayout(visible) {
  let isSingleRow = visible < 3
  let gapMax = 1.0 * (isSingleRow ? 3 : DEBR_MYSTATS_TOP_BAR_GAP_MAX)
