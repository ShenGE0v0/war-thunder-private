  function initPage(page) {
    if (!page)
      return
    this.curPage = page
    this.localBattleReplays = null

    this.fullLogs = getUserLogsList(this.curPage)
