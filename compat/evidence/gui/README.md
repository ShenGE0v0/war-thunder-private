# GUI 适配证据目录（2.63.0.13）

所有结果均为 Windows PowerShell、Node v26、Python `.venv`（pefile/capstone/keystone/zstandard）实际执行；Node 使用官方 `upstream/WT-Offline-official`（755f9844）的 `rebuildGuiPack`。目标 `E:/WarThunder` 只读，未启动游戏，未提交 Git。

| 文件 | 内容 |
| --- | --- |
| `rebuild-report.json` | 官方 `rebuildGuiPack` 输出：50 applied / 0 failures / 37 changed files；六个 patch 都选中 `2.63.0.13`；stock 与 rebuilt SHA-256。 |
| `variant-audit.json` | 六个 patch 的逐变体适用性与每个 edit 的顺序命中次数；旧 2.61 variant 均不适用，新 2.63 variant 每片恰好 1 次。 |
| `compile-check.log` | 修正旧检查器多行 import 解析后，sq.exe 对重建归档内 37 个已修改脚本的完整字节码编译：37 COMPILED + COMPILATION_COMPLETE，exit 0。 |
| `legacy-wtotools-check-gui.log` | 旧 `.venv` wtotools 的原始输出；仅 5 条原版 import 被漏绑的 Unknown variable。 |
| `legacy-checker-false-positives.md` | 上述 5 条误报的符号定义、导入、原版使用行号与根因。 |
| `diffs/` | 原版与官方重建后目标脚本的统一 diff（respawn.nut 同时包含上一批已 ready 的 local-airfield-delay 改动，用于核对上下文，不是本次新增）。 |

复现命令（仓库根目录）：
```powershell
node tools/agents/gui/extract-gui.mjs                       # 只读解出 gui.vromfs.bin 的 .nut 到 tools/agents/gui/stock
node tools/agents/gui/verify-gui.mjs                        # 官方 rebuildGuiPack；写 tools/agents/gui/out/
node tools/agents/gui/audit-variants.mjs                   # 逐变体、逐 edit 命中审计
.venv\Scripts\python.exe tools/agents/gui/compile-check.py # sq.exe 全量字节码编译，37/37 PASS
.venv\Scripts\wtotools.exe check-gui --gui E:\WarThunder\gui.vromfs.bin --patches compat/patches-263/gui --sq build\quirrel-cli\bin\Release\sq.exe  # 旧解析器会报 5 条误报
```

`tools/agents/gui/out/gui.rebuilt.vromfs.bin` 是仅在任务临时区保存的重建验证产物，没有部署到游戏目录或任何运行副本。
