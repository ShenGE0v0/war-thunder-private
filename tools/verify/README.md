# 独立验证工具（task-4）

这些脚本只读原版客户端 `E:/WarThunder`、官方上游 `upstream/WT-Offline-official` 与补丁集 `compat/patches-263`，并把证据写入 `reports/verify-artifacts/`。需要 PowerShell 7、Node 24+ 与仓库的 `.venv/Scripts/python.exe`。

| 脚本 | 作用 | 典型命令 |
|---|---|---|
| `check-patchset.mjs` | 调用官方 `@wto/patcher` 的 `checkGameBuild`，核对 EXE/GUI/native 命中、essential 阻断与 2.63.0.13 版本记录是否与实时结果一致 | `node tools/verify/check-patchset.mjs --game E:/WarThunder --patches compat/patches-263 --expect-version 2.63.0.13 --require-record` |
| `check-wt-exe-gui.py` | 直接调用官方 `wtotools.exepatch` 与 `wtotools.gui_check` 做独立 EXE/GUI 编译复核；保留官方检查器的原始输出，记录其 from-import 续行解析误报，并在仅修正解析后续行后重跑同一官方重建/编译流程 | `.venv/Scripts/python.exe tools/verify/check-wt-exe-gui.py --game E:/WarThunder --patches compat/patches-263 --sq build/quirrel-cli/bin/Release/sq.exe` |
| `read-tuning.mjs` | 用官方 `loadTuning` 验证 `tuning/new-profile.jsonc` 覆盖或非法字段被拒 | `node tools/verify/read-tuning.mjs --data <数据目录> --upstream upstream/WT-Offline-official` |
| `verify-deployment.ps1` | 生成隔离验证配置与 `E:/wt-verifier-e2e-<时间戳>` 工作目录，调用 `scripts/wt.ps1` 执行补丁检查、doctor、build、start、独立 TCP/health 校验、注册/登录 API、配置覆盖、停止/重启、备份/恢复/重置/回滚与原件哈希复核，并归档证据 | `pwsh -NoProfile -File tools/verify/verify-deployment.ps1` |

说明：

- 完整验证脚本默认清理它自己创建的 `E:/wt-verifier-e2e-*` 工作目录（失败时保留便于排查）；加 `-KeepWorkRoot` 可保留。
- 结果在 `reports/verify-artifacts/e2e-summary.json`、`e2e-transcript.log`、各阶段 stdout/stderr 与服务日志副本；最终结论见 `reports/verification.md`。
- 已知官方工具问题：commit 755f9844 的 `tools/src/wtotools/cli/__init__.py` 导入了不存在的 `log_commands`，因此直接运行 `wtotools` CLI 会 ImportError；脚本改为直接调用模块 API。`wtotools.gui_check` 的 from-import 正则漏识别行尾逗号续行，对 2.63 stock 的 5 个符号产生误报；证据与修正验证见 `reports/verification.md`。
