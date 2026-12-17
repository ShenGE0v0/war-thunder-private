# 战争雷霆本机离线控制面（WTOffline 2.63 / 官方 PR #8 基线）

本目录提供的是一套**面向单机离线游玩的本地部署与运维控制面**：把上游 `WTOffline` 的**官方开放 PR #8（待合并/尚未合并）**工作树与同步后的 `compat/patches-263` 补丁集封装成 PowerShell 命令，便于在本机用原版客户端生成独立副本、启动仅监听 `127.0.0.1` 的本地服务，并完成自检、备份、恢复和重置。

- 当前上游工作树：`upstream/WT-Offline-official`，分支 `feat/war-thunder-2.63`，提交 `891f36b37f104fcc4713a1d85710b34dfb14ed1c`（支持 2.63.0.15；此前验证基线为 `bb0d4852`），基线 `755f9844f44ca561da462b5686e417d11bcf597f`。来源分支 `https://git.wto-project.net/Jiabailisan/WT-Offline`，PR 地址 `https://git.wto-project.net/Sh3ll_in_Sh3ll/WT-Offline/pulls/8`；基线信息见上游 `.upstream-source.json`（工作树不含 `.git`）。
- `compat/patches-263` 已同步为该 PR 的 `patches/`，是唯一的最终补丁集路径。
- **2026-12-17 22:45 最新状态（完整客户端）**：已通过 Steam 将 War Thunder **2.63.0.15** 完整客户端（app 236390，`SizeOnDisk≈99.1GB`，含 `content.hq` 56.94GB、`sound` 2.80GB）安装到 `E:\SteamLibrary\steamapps\common\War Thunder`。控制面 `paths.stockGame` 已指向该目录，`paths.gameCopy` 已重建为完整离线副本 `<GAME_COPY>`（升级到官方 PR #8 提交 `891f36b3`，补丁 EXE 14 / GUI 50 / native 23，完整 `content.hq` 56.94GB）。本地服务 `127.0.0.1:27015` 运行中；`runtime/data` 账户、存档与 `tuning/ground-ai.jsonc`（`spaa=0.55`）保留。用户已实机确认完整客户端显示通过。下方“当前状态（19:32 快照）”为 2.63.0.13 历史部署记录。

> **范围声明**：上游 WTOffline 的定位是单机离线（玩家 + AI），不提供局域网或公网多人联机；本控制面沿用该边界，仅用于本机单机环境，不是可对外运营的多人私服。本工具与 Gaijin Entertainment 无关联、未获其认可。

## 当前状态（2026-12-17 19:32 +08:00 快照）

| 项目 | 当前实测/说明 |
|---|---|
| 原版客户端 | `E:\WarThunder`，PE 版本 **2.63.0.13**；`win64\aces.exe`、`gui.vromfs.bin`、`char.vromfs.bin`、`aces.vromfs.bin` 四个核心文件 SHA-256 与 `config/wt-private.json` 期望值全部一致；构建/启停后复算仍全部一致 |
| 上游与工具链 | 官方 PR #8 工作树 commit `bb0d4852...`（待合并/尚未合并；base `755f9844...`）；Node 依赖已安装，`build/native/wto_ws.dll` 为 428,544 字节；`patches/versions/2.63.0.11.jsonc` 与 `2.63.0.13.jsonc` 均已存在；`compat/patches-263` 同步后同样含该记录 |
| 2.63.0.13 补丁预检 | 官方 `checkPatchSet` 实测补丁定义：EXE **14**、GUI **50**、native **23**；2026-12-17 18:01 `doctor` 实测退出 **0**：EXE **14/14**、GUI **50/50**、native **23/23**，`unavailableCount=0`，无 `no-target-version-record` 警告 |
| 最终默认部署（当前运行中） | Lead 于 2026-12-17 19:18 +08:00 用本控制面在默认配置完成最终 `build` 与 `start`：`gameCopy=<GAME_COPY>`（托管标记与 `runtime/state/build.json` 19:18:12 更新）、`dataDir=runtime/data`、状态 `runtime/state/server.json`（19:18:30 启动，port 27015）、日志 `runtime/logs/server-20261217-191830-676.out.log`。19:19–19:20 环境侧只读复核：最终服务 PID **16368**、仅监听 `127.0.0.1:27015`；`GET /_wto/health` 返回 `{"app":"wto-server","pid":16368}`；`status -Json` 退出 **0**（`running`/`healthy`/`loopbackOnly=true`）；`doctor -Json` 退出 **0**（14 项 ok、1 项 warn 更新器进程，补丁 14/50/23、unavailable 0）。**最终服务当前保持运行，未停止** |
| 控制面真实链路 | 2026-12-17 18:04–18:06 使用隔离配置（端口 **27443**、隔离 `gameCopy` 与数据目录，避开并行 PR8 烟测占用的 27015）跑通：`build` 退出 0（官方脚本输出 exe 14 ready/0 unavailable、GUI 50 ready/0 unavailable、native 23 ready/0 unavailable；副本 6 个核心产物非空、`wto_ws.cfg` 首行 `port=27443`）；`start` 退出 0（首次数据集提取，健康检查 PID 一致）；`status` 退出 0（`running`/`healthy`/`loopbackOnly=true`）；`stop` 退出 0（PID 退出、端口释放、状态清理，随后 `status` 退出 3/`stopped`） |
| 证据位置 | 隔离真实冒烟使用的临时副本（`<SMOKE_GAME_COPY>\game-copy`）与临时配置根 `wt-control-smoke-8de067` 均已清理；默认配置的最终产物现位于 `<GAME_COPY>`、`runtime/data`、`runtime/state`、`runtime/logs`（交付运行产物，勿清理） |
| Lead 实机冒烟（非独立验证） | 2026-12-17 18:02–18:05 由 **Lead 实机执行**：在官方 PR #8 基线上注册本地账号 `localtester`、启动 2.63.0.13 副本、20/20 LocalMP 模块安装、登录、离线声明并进入陆战街机机库。记录见 [manual-smoke-2.63.0.13.md](docs/manual-smoke-2.63.0.13.md)。**证据已恢复并经环境侧独立复核可读/可解码，OBS-6 已关闭**（详见下表后证据摘要与 [operations.md](docs/operations.md) §10.2）。覆盖边界：未在界面中完成整场战斗/结算/回放。Lead 已在最终默认 `runtime/data` 注册本地账号 `localtester`，当前默认服务运行中；历史冒烟路径 `<SMOKE_GAME_COPY>` 与 `runtime/data-pr8` 已归档/清理，不属于最终交付路径。 |
| 独立全链路验证 | **PASS**：[verification.md](reports/verification.md)（protocol-scout，2026-12-17 19:34 清理修订，33,409 字节，SHA-256 `2E33860F61A3F7A9D02021E5B0AAA91FB8005D6D72242EBB4F2A4881E7FDB387`）——独立自动验证 **44/44 项通过、exitCode=0**，另有 P8 文档/归属/交付人工审查通过（2026-12-17 19:18:52–19:22:05，隔离端口 55713/55714，默认 PID 16368 未动）。实测覆盖：补丁 14/50/23 全命中且版本记录一致、真实隔离 build/产物/原版哈希不变、只回环监听与两次 health PID 对齐、注册/登录成功与失败校验、tuning 覆盖生效与非法值拦截、幂等 start/stop、重启持久化、备份恢复（移除 C 保留 A）、reset 保护/执行与 restore 回滚；详见 [operations.md](docs/operations.md) §10.2。非阻断观察：上游 wtotools CLI ImportError、gui_check 对 5 个导入续行的误报（修正解析后 37/37 编译通过）、`local_mp_nuke.shell_launch` 按 2.63.0.11 优先提示、备份 zip 未加密含 `tls/server.key`；报告 OBS-6 证据完整性问题已由 Lead 恢复证据并经环境侧独立复核关闭（见下）。**未覆盖**：验证员未亲自操作游戏 UI，完整 AI 对局/战后结算/回放及 ATGM/核弹等模块游戏内行为未实机验收；PR #8 尚未合并，后续修订需重跑验证 |

**实机证据复核（2026-12-17 19:30 恢复后，环境侧独立验证）**：机库截图 `docs/evidence/hangar-2.63.0.13.webp` 为有效 WebP，2560×1440、554,574 字节、可解码，SHA-256 `2431FA5085D172E78EEF4B41E440C016C0424B8942F0FE984BBEC0074ADBAB33`；登录截图 `docs/evidence/login-2.63.0.13.png` 为有效 PNG，2560×1440、5,953,067 字节、可解码，SHA-256 `806E6EEDF3A385935C647FC17E00355F5F005D424DA32E97EDA963D13F1D8F9D`；`docs/evidence/pr8-requests.jsonl` 为 28,163 字节、69 行且 69/69 为有效 JSON、0 个 NUL 字节，SHA-256 `82a158e1e9c815923ab96a3979ba6ffac377a550b64a3636974a8babd1f37614`。两张截图可正常解码；机库画面可见 `LocalTester`、`15,000` 银狮、`500` 金鹰、三号坦克 E 型与游戏版本 2.63.0.13，登录画面可见游戏版本 2.63.0.13。

当前默认配置的最终服务正由 Lead 于 19:18 启动并保持运行（采集时 PID 16368，`127.0.0.1:27015`）。**仅查看**用只读命令 `pwsh -NoProfile -File .\scripts\wt.ps1 status -Json`；**停止**用 `pwsh -NoProfile -File .\scripts\wt.ps1 stop`（读取 `runtime/state/server.json` 的受管端口做停后校验，不需要额外传 `-Port`；只结束经 PID/启动时间/命令行核对的受管进程）；**重新启动**用 `pwsh -NoProfile -File .\scripts\wt.ps1 start`。另需注意：18:03 起并行的 PR8 烟测曾占用 27015，因此 18:04 的控制面隔离冒烟改用端口 27443；19:18 后 27015 已由最终默认服务占用。若将来端口被其它进程占用，`doctor`/`status` 会报告占用，`build`/`start` 会给出提示；可确认并停止冲突进程或换用空闲 `-Port`（构建与启动端口必须一致）。

## 快速开始

全程建议使用 PowerShell 7（`pwsh`），在仓库根目录 `<REPO_ROOT>` 执行。首次数据集提取实测约 40 秒（当时有并行负载），`start` 默认最多等待 120 秒。

> **当前最终服务已在运行**：如只需确认状态，请运行只读的 `status -Json`；如需停止/重新启动，分别运行 `stop` / `start`。进行隔离测试或独立验证时请使用独立的 `-ConfigPath` 临时配置与空闲端口，避免停止或覆盖默认最终服务及其 `runtime/`/`<RUNTIME_ROOT>` 产物。

| 目的 | 命令 |
|---|---|
| 只读体检（人读） | `pwsh -NoProfile -File .\scripts\wt.ps1 doctor` |
| 只读体检（机器 JSON） | `pwsh -NoProfile -File .\scripts\wt.ps1 doctor -Json` |
| 预检通过后构建独立副本 | `pwsh -NoProfile -File .\scripts\wt.ps1 build` |
| 使用自定义端口构建 | `pwsh -NoProfile -File .\scripts\wt.ps1 build -Port 27115`（随后 `start -Port 27115`；端口必须一致） |
| 启动本地服务 | `pwsh -NoProfile -File .\scripts\wt.ps1 start` |
| 查看状态 | `pwsh -NoProfile -File .\scripts\wt.ps1 status -Json` |
| 停止本地服务 | `pwsh -NoProfile -File .\scripts\wt.ps1 stop` |
| 停止后备份数据 | `pwsh -NoProfile -File .\scripts\wt.ps1 backup` |
| 指定备份文件 | `pwsh -NoProfile -File .\scripts\wt.ps1 backup -BackupPath .\runtime\backups\before-change.zip` |
| 从备份恢复 | `pwsh -NoProfile -File .\scripts\wt.ps1 restore -BackupPath .\runtime\backups\before-change.zip -Force` |
| 清空并重置数据 | `pwsh -NoProfile -File .\scripts\wt.ps1 reset -Force`（自动做重置前备份） |
| 使用其它配置文件 | `pwsh -NoProfile -File .\scripts\wt.ps1 doctor -ConfigPath .\config\my.json` |

建议流程：`doctor` → `build` → `start` → `status` → 离线使用 → `stop` → `backup`。备份、恢复、重置、重建副本前先 `stop`；脚本在服务运行时执行备份会返回 1 并提示先停止。

## 退出码约定

| 退出码 | 含义 |
|---|---|
| `0` | 成功/健康：doctor 全部通过、build 成功、start 健康、status 运行中且健康、stop 已停止、backup/restore/reset 成功 |
| `1` | 检查或操作失败：doctor 有 FAIL、status 不健康/不一致/unmanaged、build 通过预检后执行失败、start 超时或未健康、stop/备份/恢复/重置失败 |
| `2` | 用法或配置错误：未知命令、额外参数、非法端口、host 非 `127.0.0.1`、路径重叠、restore/reset 缺少 `-Force` 等 |
| `3` | 前置阻塞或干净停止：build 预检未通过；start 未构建/端口与副本不一致/端口被占等；status 为 `stopped` |

`start` 在服务已健康运行时幂等返回 0（`alreadyRunning=true`）；`stop` 在服务已停止时幂等返回 0。所有命令均支持 `-Json`，stdout 仅输出单个 JSON 对象。

## 目录与文件

| 路径 | 作用 |
|---|---|
| `scripts/wt.ps1` | 控制面入口；命令路由、参数校验、统一 JSON 输出与退出码 |
| `scripts/WtPrivate.psm1` | 核心函数：配置/路径校验、进程与健康探测、端口/状态、只读预检封装 |
| `scripts/WtPrivate.Operations.ps1` | 业务命令：doctor、build、start、stop、status、backup、restore、reset |
| `scripts/wt-preflight.mjs` | 只读预检：调用上游 `checkPatchSet`/`checkGameBuild` 检查 exe+GUI+native 全量命中、版本/核心哈希、上游基线 |
| `scripts/wt-copy-game.mjs` | 准备独立游戏副本：对上游白名单静态资源用 NTFS 硬链接，其余复制；排除线上玩家数据与日志 |
| `scripts/wt-launch-server.mjs` | 以分离进程启动受管服务，日志直写文件，避免调用方管道被后台进程持有 |
| `config/wt-private.json` | 唯一默认配置：路径、端口、版本/哈希、超时、副本模式、备份排除项 |
| `docs/operations.md` | 详细运维手册：命令、预检、配置参考、备份恢复、故障排查、验证与许可 |
| `upstream/WT-Offline-official/` | 官方开放 PR #8 工作树（待合并/尚未合并；读入为只读；未改动） |
| `compat/patches-263/` | 从 PR 同步的 2.63 最终补丁集（控制面只读使用） |
| `runtime/` | 运行期状态/日志/备份与数据目录：`runtime/data`、`runtime/state`、`runtime/logs`、`runtime/backups`、`runtime/tmp`（不纳入源码交付） |
| `<GAME_COPY>` | 默认的完整独立游戏副本输出目录（原版 `E:\WarThunder` 始终只读）；真实冒烟用了隔离副本 `<SMOKE_GAME_COPY>\game-copy` |

## 安全与隔离设计

| 约束 | 实现 |
|---|---|
| 不修改原版 | 构建只读取 `E:\WarThunder`；副本写到独立 `gameCopy`（默认在 `<RUNTIME_ROOT>`，阻止位于 `steamapps` 内）；构建前后重新核对四个核心文件 SHA-256；原版目录与 `gameCopy`/`dataDir` 不得相同或互相包含 |
| 只监听 127.0.0.1 | 配置 `server.host` 固定校验为 `127.0.0.1`；上游服务实现绑定 `LOOPBACK`；`start`/`status` 同时核对健康响应 PID 与 TCP 监听地址仅回环；不提供 hosts/DNS/代理/防火墙修改，不开放隧道 |
| 补丁门禁 | `build` 先用上游 `checkGameBuild` 全量核对 exe/GUI/native；任何一项 unavailable、版本/哈希不符、数量异常、端口被占或副本目标不可信都会以退出码 3 停止，且不写副本；不暴露 `--skip-unavailable` 开关 |
| 进程边界 | `stop` 先核对 PID、进程启动时间与命令行（上游 `cli.ts` + 当前 dataDir + port），只结束本控制面启动的受管进程；遇到未受管 `wto-server` 或状态不一致只报告，不误杀 |
| 数据保护 | 备份在服务停止后生成带 `manifest.json` 的 zip（可能包含本地账号哈希、存档与本地 TLS 私钥 `tls/server.key`，zip 无加密，需妥善保管）；恢复校验 zip 条目路径阻止目录穿越；`restore`/`reset` 先自动备份现数据再操作；重置仅清空数据目录，不触碰副本与原版 |

## 许可与归属

- 上游 `WTOffline`：当前最终基线来自官方开放 PR #8（`feat/war-thunder-2.63`，head `bb0d4852fb5482810baa11847ada00836844697b`，base `755f9844f44ca561da462b5686e417d11bcf597f`；截至 2026-12-17 **待合并/尚未合并**），来源分支 `https://git.wto-project.net/Jiabailisan/WT-Offline`，PR `https://git.wto-project.net/Sh3ll_in_Sh3ll/WT-Offline/pulls/8`；许可证 **AGPL-3.0-or-later**，完整许可与第三方声明见 `upstream/WT-Offline-official/LICENSE` 及上游 README。
- 上游第三方组件 `MinHook`：BSD 2-Clause（见上游 `native/third_party/minhook/LICENSE.txt`）。
- 本目录控制面脚本为运维封装，不复制、不打包游戏本体、vromfs、数据缓存、账号存档或密钥；`runtime/`、`gameCopy`、备份包与游戏资源均留在用户本机。War Thunder 名称与素材归其各自权利人所有。
- 因上游 PR 尚未合并，后续上游修订可能改变补丁/版本记录；更新后请重跑 `doctor` 并按任务流程重新独立验证。

详细说明见 [docs/operations.md](docs/operations.md)。
