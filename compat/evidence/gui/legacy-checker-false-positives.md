# check-gui 五个 Unknown variable 的基线诊断（2.63.0.13）

结论：这五条是旧 `wtotools check-gui`（`.venv` 指向 `upstream/WT-Offline-latest/tools`）的导入解析器漏绑原版符号，**不是**本次新增的 2.63 GUI 替换片段引入。它们全部是 2.63 原版脚本已有、已被原版代码引用的导入符号；本次改动没有新增任何未绑定的全局名。

旧 `wtotools/gui_check.py` 的 `from ... import` 正则只接受“下一行以逗号开头”的续行；2.63 的新写法是“上一行行尾有逗号、下一行直接继续列名字”。因此旧检查器丢掉第二行及之后的导入名字。`tools/agents/gui/compile-check.py` 复用同一套 sq.exe 字节码 harness，只修复该续行解析后，官方重建结果的 37 个已修改 `.nut` 全部 `COMPILED`。

| 旧检查器 Unknown variable | 原版定义/来源 | 原版导入（被旧正则漏掉） | 原版既有使用点 |
| --- | --- | --- | --- |
| `getMpKickCountdown` | `scripts/statistics/mpstatisticsutil.nut:137` 定义，`:983` 导出 | `scripts/respawn/respawn.nut:33-34`（第 33 行尾逗号续行） | `respawn.nut:2865` |
| `setFlightMenuDefaultButton` | `globals/flightmenu/flightmenuscreenstate.nut:11` 定义，`:22` 导出 | `scripts/flightmenu/flightmenulogic.nut:7-8`（第 7 行尾逗号续行） | `flightmenulogic.nut:96` |
| `AwardGroupId` | `globals/debriefing/debriefscreenstate.nut:4` enum，`:75` 导出 | `scripts/debriefing/debriefingmodal.nut:21-22`（第 21 行尾逗号续行） | `debriefingmodal.nut:392,401,412` |
| `getCaptureZoneName` | `guiRespawn` 原生导出 | `scripts/respawn/respawnbases.nut:9-10`（第 9 行尾逗号续行） | `respawnbases.nut:61,217,225` |
| `getPrizeImageByConfig` | `scripts/items/prizesview.nut:1010` 定义，`:1800` 导出 | `scripts/userlog/userlogviewdata.nut:42-43`（第 42 行尾逗号续行） | `userlogviewdata.nut:218` |

补充：本次六个补丁中只有 `stabilize-respawn-countdown-button` 的替换片段调用了 `getMpKickCountdown()`；`respawn.nut` 原版第 34 行已经导入、第 2865 行已经调用同一符号。其余四个符号不在本次任何替换片段中，它们来自原版或已有补丁文件的编译上下文。

- 原始证据：`compat/evidence/gui/legacy-wtotools-check-gui.log`（旧命令原始输出，exit 1，仅这 5 条）。
- 修复解析后的 sq.exe 全量字节码结果：`compat/evidence/gui/compile-check.log`（37/37 COMPILED，RESULT PASS）。
- 判定脚本：`tools/agents/gui/compile-check.py`。