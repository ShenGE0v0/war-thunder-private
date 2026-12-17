# 2.63.0.13 GUI 补丁适配发现

日期：2026-12-17。范围：`compat/patches-263/gui` 中 2.63 失配的 6 项。目标客户端 `E:/WarThunder`（2.63.0.13）全程只读；官方源码以 `upstream/WT-Offline-official`（755f9844）为准。未启动游戏，未提交 Git。

## 结论

六项全部成功适配：原 `2.61.0.37` variant 原样保留；每项追加 `written_for: "2.63.0.13"` variant。官方 `@wto/patcher` 的 `rebuildGuiPack` 实测应用 **50/50 个 GUI 补丁、0 failures、触及 37 个 `.nut`**，六个新增 variant 全部命中且各自只有 1 个 variant 适用。Quirrel `sq.exe` 对重建后 37 个脚本做完整字节码编译：37/37 `COMPILED`。**没有失败站点**；运行时界面尚未实机验证（见末尾限制）。

目标 `gui.vromfs.bin` SHA-256：`e9ac449f51caa75e4d2e308491e19f0be512b33d50b73f75013411874c27b0a1`。官方重建验证产物 SHA-256：`3d3662c1c25e79901120e6c903a5554051b3baff7a44df95778a084ab1376f3b`（仅保存在 `tools/agents/gui/out/`，未部署）。

## 六项对照

| 补丁 id | 原失配点 | 2.63.0.13 目标脚本 | 2.63 变化与适配 |
| --- | --- | --- | --- |
| `battle/open-replay-from-battle-log` | `userlog.nut` edit 2：`this.curPage = page` 命中 2 次 | `scripts/userlog/userlog.nut` | 新增响应式 `BattleUserLog.initPage` 与菜单 `UserLogHandler.initPage` 同前缀；新片段以 `getUserLogsList(this.curPage)` 消歧，仍只改 `UserLogHandler`。 |
| `battle/pass-spawn-modifications-blk` | `respawn.nut` edit 2：原 `requestAircraftAndWeapon` 整段找不到 | `scripts/respawn/respawn.nut` | 出生请求函数新增 `aircraftCallbackPending` 与 `.bindenv(this)`；新片段保留这些状态，并用新 `find-263`/`replace-263` 承载原 LocalMP `enabledMods`/`disabledMods`/`wtoBackup` 逻辑。其余四组旧片段仍唯一命中。 |
| `battle/quit-local-host-to-debriefing` | `flightmenu.nut` edit 1 找不到 | `scripts/flightmenu/flightmenulogic.nut` | 退出函数迁到 `flightmenulogic.nut`，成为顶层函数并增加 `owner` 参数；新片段以 `owner` 透传，保留 host 分支与 `HudBattleLog` 保护。 |
| `battle/report-local-battle-settlement` | `debriefingmodal.nut` edit 1 找不到（原函数定义变 lambda） | `scripts/debriefing/debriefingmodal.nut` | `guiStartDebriefingFull` 改为第 309 行单行 lambda；新片段替换该单行并保留整套结算流程。`topBarLayout` 提取为模块级函数，不能再用 `this`；改为显式 `wtoSettled` 参数并在调用处传 `this.debriefingResult?.wtoSettled == true`。 |
| `battle/scoreboard-team-country-flags` | `mpstatistics.nut` edit 1 找不到 | `scripts/statistics/mpstatisticsmodel.nut` | `getCountriesByTeam` 从 `mpstatistics.nut` 迁到 model，`getTeamFlags` 以 `.call(this, team)` 调用；新片段直接补在 model 中（缩进为 4 空格），沿用已导入的 `u`、`Team`、`getSessionLobbyPublicParam`、旗帜辅助函数。 |
| `battle/stabilize-respawn-countdown-button` | `respawn.nut` edit 1 找不到（旧 `mainButtonsId` 循环消失） | `scripts/respawn/respawn.nut` | 2.63 出生界面改为响应式：`updateApplyText` 写 `this.selectBtnText = this.applyText` 并由 `updateSelectButton()` 发布。新片段在赋值前按相同条件追加 `get_mp_respawn_countdown()` 秒数文本，不再依赖旧按钮循环。 |

## 逐项细节

### 1. open-replay-from-battle-log

- 2.63 `userlog.nut` 同时保留菜单 `UserLogHandler`（`:68-369`）并新增战斗内响应式 `BattleUserLog`（`:433-543`）。两者 `initPage` 的前 4 行完全相同，旧 `find-refresh.nut` 因此出现 2 次。
- 新文件 `find-refresh-263.nut` / `replace-refresh-263.nut` 用 `UserLogHandler.initPage` 独有的下一行 `this.fullLogs = getUserLogsList(this.curPage)` 定界；在 `this.curPage = page` 后插入/恢复 `this.localBattleReplays = null`。其余原有片段 `find-state`、`find-row-link`、`find-click` 与对应 replace 均在 2.63 原版脚本各命中 1 次，无需语义更改。
- 依赖的 `replayScreen.nut` 本地回放接口（`getLocalBattleReplays`/`viewLocalBattleReplay`）由同批已 ready 的 `play-local-battle-replay` 提供；`checkedNewFlight`、`gui_start_mainmenu`、`loadHandler`/`get_gui_handler` 在 2.63 仍存在。
- **已知覆盖范围**：新增 variant 保护的是菜单 `UserLogHandler` 中的战报条目；2.63 新加的“战斗内 Darg 用户日志浮层” `BattleUserLog`/`reactivegui/userlog/userlogwnd.nut` 没有加入本地回放链接（原补丁也不覆盖新浮层）。没有在第 7 个补丁中扩展它。

### 2. pass-spawn-modifications-blk

- 2.63 原版 `respawn.nut:2331-2377` 请求函数相对 2.61 的变化：进入/失败时设置/清除 `aircraftCallbackPending`；进度框回调由 `function() { this.requestInProgress = false }` 改为 `.bindenv(this)`；错误分支用大括号。新 `find-263.nut` 记录完整新片段；`replace-263.nut` 继续提供 `sendWtoAircraftAndWeaponRequest`、`getWtoBackupSourceForRequest`/`getWtoBackupToken` 与替换后的两个请求函数。
- 新 `replace-263.nut` 的 `requestAircraftAndWeapon` 与 `requestChangeUnitSilent` 在调用 `sendWtoAircraftAndWeaponRequest` 前后保留 `this.aircraftCallbackPending = true/false`，成功回调仍由原版 `aircraftAcceptedCb`/`silentAircraftAcceptedCb` 清理。如果 `_taskId < 0`，仍清空 `set_aircraft_accepted_cb(null, null)`。
- 其余四组沿用原片段并均在 2.63 唯一命中：`find-backup-field.nut`（增加 `wtoLastBackup = null`）；`find-backup-choice.nut` 前缀及 replace（`openRespawnSpareWndIfNeeded` 新尾部 `spareChoice` 响应式逻辑保持原版，旧替换前缀拼接后继续使用）；`find-confirm-spawn.nut`（`doRespawn` 开头插入 token 复核）；`find-used-item.nut`（仅 stock `spareUid` 分支内标记已用物品时增加 `wtoLastBackup == null` 条件）。
- 目标 `win64/aces.exe` 中仍能检出原生接口字符串 `requestAircraftAndWeaponWithSlots`（文件偏移 `0x76d12fa`，SHA-256 `8d611a766daed57562f81c5ec3febbd5a83c1b87229b78008b9d17654d7c74dd`）。这只是二进制存在性证据；真实发送/服务器消费需实机验证。

### 3. quit-local-host-to-debriefing

- 2.63 `flightmenu.nut` 只剩路由/菜单壳；`sendDisconnectMessage`、`quitToDebriefing`、`onQuitMission` 改为 `flightmenulogic.nut:160-189` 的模块级函数，均带 `owner`，飞行菜单按钮由 `onFlightMenuButton(owner,id)` 分发。
- 新 `find-263.nut` / `replace-263.nut`（顶层函数无缩进）做三处等价改写：`quitToDebriefing(owner)` 在 `HudBattleLog.reset()` 前查询 `nestdb` 的 `wto.activeBattle`；`sendDisconnectMessage(owner)` 仅对非 host 调用 `leave_mp_session()`；`onQuitMission(owner)` 的 host 提示条件加上 `&& get_game_mode() != GM_DOMINATION`。其余流程与旧版一致，继续 `resumeFlightMenuRaw(owner)`。

### 4. report-local-battle-settlement

- 2.63 将 `guiStartDebriefingFull` 从函数定义改成 `let guiStartDebriefingFull = @(params = {}) loadHandler(get_gui_handler("DebriefingModal"), params)`（`:309`）。新 `find-263.nut` 精确匹配该行；`replace-263.nut` 以函数定义替换，包含 `buildWtoBattleReport`、`applyWtoSettledDebriefing`、`settleWtoBattleAndOpen` 和新的 `guiStartDebriefingFull`。
- 结算流程保留 `cln_wto_finish_battle` 上报、`wto.settled` 注入、`gatherDebriefingResult()` 后开窗。适配新 `tasker.nut:67-91` 的选项名，把旧 `showErrorMsgBox = true` 写为新版认可的 `showErrorMessageBox = true`。服务端官方 `apps/server/src/battle/battle-report.ts` 的 `cln_wto_finish_battle` 字段契约与上报内容逐项一致（sessionId/outcome/localTeam/scores/session 时间/lives/feed/events/players/strikes/spares）。
- 单行布局的旧修改 `let isSingleRow = this.debriefingResult?.wtoSettled == true || visible < 3` 在 2.63 不能放回模块级 `topBarLayout`（无 `this`）。新 `find-layout-263.nut`/`replace-layout-263.nut` 将其改为 `topBarLayout(visible, wtoSettled = false)`、`let isSingleRow = wtoSettled || visible < 3`；新 `find-layout-call-263.nut`/`replace-layout-call-263.nut` 将调用处改为传 `this.debriefingResult?.wtoSettled == true`。
- 与已 ready 的 `use-settled-debriefing-stats`、`match-settled-battle-room-logs`、`record-local-battle-awards` 的接口不变；新 `debriefingfull.nut` 的 gathered 结果仍能由 settled patch 覆盖 `debriefingResult.wtoSettled`。未实机验证 Darg 结算布局。

### 5. scoreboard-team-country-flags

- 2.63 `scripts/statistics/mpstatistics.nut` 只保留薄壳，`getTeamFlags = mpStatisticsModel.getTeamFlags`；实际 `getCountriesByTeam` 迁到 `scripts/statistics/mpstatisticsmodel.nut:127-143`，在 `getTeamFlags` 中通过 `.call(this, team)` 调用。旧 variant 对旧路径失配；新 variant 指向 model。
- 新 `find-263.nut`/`replace-263.nut` 使用与 model 一致的 4 空格缩进；空 `countries` 时按 `Team.B` 选择 `country_axis`、否则 `country_allies`，从 `getSessionLobbyPublicParam` 取国家并走原版 `getCountryFlagSubstitute(getCountryOverride(country))`。

### 6. stabilize-respawn-countdown-button

- 2.63 出生界面为响应式（`reactivegui/respawn/respawnscreen.nut`），`respawn.nut` 不再有 `mainButtonsId` / `setColoredDoubleTextToButton` / `updateApplyText` 内旧按钮循环。按钮文本经 `this.selectBtnText` → `updateSelectButton()` → `setRespawnField("selectButton", ...)` 发布；`updateCountdown`（`:3102-3126`）每帧重建倒计时文本，而 `updateApplyText` 会把它重置成 `this.applyText`。
- 新 `find-263.nut`/`replace-263.nut` 在 `updateApplyText` 的 `this.selectBtnText = this.applyText` 前插入旧逻辑的等价实现（相同条件 `!this.stayOnRespScreen && this.readyForRespawn && this.isApplyPressed` 与 `get_mp_respawn_countdown() > 0`），把倒计时追加到局部 `mainBtnText` 后再发布，同时保留后一行 `setRespawnSlotbarFields({ spawnButton = ... })` 不变。

## 验证证据

| 检查 | 实际结果 | 证据 |
| --- | --- | --- |
| 官方 `rebuildGuiPack`（官方最新源码，2.63 stock） | `appliedCount=50`，`failures=[]`；六个 id 的 `written_for` 均为 `2.63.0.13`，编辑数 4/5/1/3/1/1；37 个文件改变 | `compat/evidence/gui/rebuild-report.json` |
| variant/逐 edit 唯一性审计 | 六项旧 variant 全不适用；新 variant 适用；命中序列分别 `1,1,1,1`、`1,1,1,1,1`、`1`、`1,1,1`、`1`、`1` | `compat/evidence/gui/variant-audit.json` |
| `sq.exe`（Quirrel 4.41.0）字节码编译 | 修正旧工具 import 解析后，重建归档 37 个已修改 `.nut` 全部 `COMPILED`，exit 0 | `compat/evidence/gui/compile-check.log` |
| 旧 `.venv` `wtotools check-gui` | 50 patch 全部应用，但旧解析器报 5 个原版导入 `Unknown variable`，exit 1；已确认非本次引入 | `compat/evidence/gui/legacy-checker-false-positives.md`、`legacy-wtotools-check-gui.log` |
| 重建后脚本差异 | 五个受影响脚本的 unified diff 已保存；`respawn.nut` 完整 diff 同时含上一批 ready 的机场延迟逻辑 | `compat/evidence/gui/diffs/` |

### 旧 check-gui 五条提示的定性

`.venv` 的旧 wtotools 的 `from ... import` 正则只识别“下一行以逗号开头”的续行，漏掉 2.63 原版“上一行行尾逗号”的多行导入：`getMpKickCountdown`（`mpstatisticsutil.nut:137` 定义；`respawn.nut:33-34` 导入、原版 `:2865` 已有调用）、`setFlightMenuDefaultButton`（`flightmenuscreenstate.nut:11` 定义；`flightmenulogic.nut:7-8` 导入、原版 `:96` 调用）、`AwardGroupId`（`debriefscreenstate.nut:4` enum；`debriefingmodal.nut:21-22` 导入、原版 `:392,401,412` 使用）、`getCaptureZoneName`（`guiRespawn` 原生导出；`respawnbases.nut:9-10` 导入、原版 `:61,217,225` 使用）、`getPrizeImageByConfig`（`prizesview.nut:1010` 定义；`userlogviewdata.nut:42-43` 导入、原版 `:218` 使用）。五个符号均为 stock 原有；本次六项替换仅 `stabilize` 新片段调用 `getMpKickCountdown()`，其导入与调用在 stock 已存在。复用旧 wtotools 的 sq.exe harness、只修续行解析后 37/37 编译通过；未改动上游或 `.venv`。

## 未验证项与边界

- 按要求未启动游戏、未执行 UI 点击/对局，因此只完成“原版文本适配 + 官方重建应用 + 唯一命中 + Quirrel 字节码编译”。实际 2.63 菜单退出、Darg 战报链接、LocalMP 出生改装回传、结算弹窗和倒计时显示仍需实机验收。
- 新 `BattleUserLog`（战斗内响应式日志浮层）未被 `open-replay-from-battle-log` 覆盖；该补丁修复针对原菜单 `UserLogHandler`。
- 只修改 `compat/patches-263/gui/` 下六项补丁定义/片段、`compat/findings/gui.md`、`compat/evidence/gui/` 与 `tools/agents/gui/` 临时脚本/日志；原版客户端、官方上游、旧 fork、`.venv` 均未改写；未提交 Git。
