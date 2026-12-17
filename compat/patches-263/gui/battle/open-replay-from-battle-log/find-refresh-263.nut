  function initPage(page) {
    if (!page)
      return
    this.curPage = page

    this.fullLogs = getUserLogsList(this.curPage)
