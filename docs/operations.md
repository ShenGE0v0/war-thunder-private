# 控制面运维手册（docs/operations.md）

本文档描述 `scripts/wt.ps1` 的精确接口、行为、配置字段、数据安全边界、故障排查和当前验证状态。总体定位与许可声明见仓库根 [README](../README.md)。

## 1. 适用范围与架构

- 目标客户端：`E:\WarThunder`（原版 2.63.0.13，未修改）。
- 上游基线：官方开放 PR #8 工作树（分支 `feat/war-thunder-2.63`，head `bb0d4852fb5482810baa11847ada00836844697b`，base `755f9844f44ca561da462b5686e417d11bcf597f`；截至 2026-12-17 **待合并/尚未合并**），位于 `upstream/WT-Offline-official`（工作树无 `.git`，来源记录在其 `.upstream-source.json`：fork `https://git.wto-project.net/Jiabailisan/WT-Offline`，PR `https://git.wto-project.net/Sh3ll_in_Sh3ll/WT-Offline/pulls/8`）。
- 最终补丁集：`compat/patches-263`，已同步官方 PR #8 的 `patches/`（`patches/versions/2.63.0.11.jsonc`、`2.63.0.13.jsonc` 均已存在；官方 `checkPatchSet` 实测 exe 14 / GUI 50 / native 23）。本控制面只读使用 `compat/patches-263`，不写入。
- 主流程：`build` 预检通过 → 用 `wt-copy-game.mjs` 生成独立完整副本（默认主要资源硬链接，实际写入只涉及非白名单文件）→ 调用**官方上游 `scripts/build-game-copy.ts`** 把修改写入副本 → 校验原版核心哈希与产物端口 → `start` 启动**官方上游 `apps/server/src/cli.ts`** → `stop` 停止受管进程。
- 本机定位为单机离线（玩家 + AI）本地服务，不提供联机、公网暴露、隧道、端口转发、hosts/DNS/代理修改或防火墙修改。

## 2. 环境前置

| 项目 | 要求 / 当前值 | 说明 |
|---|---|---|
| 操作系统 | Windows x64 | 依赖 NTFS 硬链接（默认模式）、Windows 进程与 TCP 查询 |
| PowerShell | 7.0+；实测 7.7.0 | 脚本使用 PowerShell 7 的 `ConvertFrom-Json -AsHashtable` 与 .NET `ArgumentList`；请用 `pwsh` 调用 |
| Node.js | ≥24；实测 v26.7.0 | 由 `paths.nodeExecutable` 解析；运行上游 TypeScript 源码与构建脚本 |
| 上游依赖 | `upstream/WT-Offline-official/node_modules` 已安装 | 缺失时 doctor FAIL、build 阻塞 |
| 原生钩子库 | `upstream/WT-Offline-official/build/native/wto_ws.dll` 非空 | `doctor` 记录字节数与 SHA-256；缺失时阻塞 |
| 原版客户端 | `E:\WarThunder` 2.63.0.13，四个核心哈希匹配 | 哈希与版本均在 `config/wt-private.json` 的 `client` 段固定 |
| 磁盘余量 | 默认最低 4 GiB（`build.minimumFreeSpaceGiB`） | `build` 实际复制时还会按需检查实际复制字节 + `copyReserveMiB`；C 盘较满时保持全部数据/日志/备份在 E 盘 |
| Python/wtotools | 本控制面不调用 | 预检直接使用官方 Node 包 `@wto/patcher` 的 `checkPatchSet`/`checkGameBuild` |

## 3. 命令接口

```powershell
pwsh -NoProfile -File .\scripts\wt.ps1 <command> [options]
```

命令别名：`check` 等同 `doctor`（输出里的 `command` 仍为 `doctor`）。

| 命令 | 作用 | 关键行为 |
|---|---|---|
| `doctor` / `check` | 只读环境与兼容性体检 | 不写文件；检查 PowerShell/Windows/Node/上游/依赖/原生 DLL/原版哈希与版本/补丁定义数量/全量补丁命中/磁盘/端口/服务状态/副本状态/更新器进程；有 FAIL 返回 1，全部通过返回 0，配置/用法错误返回 2 |
| `build` | 预检并构建独立副本 | 任一门禁失败返回 3 且不创建副本；通过后准备完整副本并调用官方构建脚本；失败返回 1；成功后返回 0 |
| `start` | 启动受管本地服务 | 必须已有有效受管副本且副本端口与启动端口一致；启动后轮询 `/_wto/health` 与监听地址，最长 `startupTimeoutSeconds`；成功 0，前置阻塞 3，运行失败 1；已健康运行时返回 0 且 `alreadyRunning=true` |
| `stop` | 停止受管本地服务 | 校验 PID+启动时间+命令行后停止，并按状态文件记录的受管端口做停后检查（无须再传 `-Port`）；已停止返回 0；无受管状态时幂等返回 0，若当前配置端口上有未受管 `wto-server` 则附带 `unmanagedDetected=true` 警告且不结束它；状态损坏/身份不符返回 1 且不结束该进程 |
| `status` | 查看当前状态 | `running`（0，健康且仅回环）/`stopped`（3）/`unhealthy`、`unmanaged`（1）；状态由健康响应、状态文件、进程身份、TCP 监听表综合判定 |
| `backup` | 备份数据目录 | 要求服务已停止且数据目录存在；生成带 `manifest.json` 的 zip；满足条件返回 0，否则 1，用法/路径错误 2 |
| `restore` | 从 zip 恢复数据 | 必须 `-BackupPath <zip>` 与 `-Force`；要求服务已停止；先解到同级暂存并防 zip-slip，再自动备份当前数据，最后替换数据目录；成功 0，失败 1，缺参数/缺 `-Force` 2 |
| `reset` | 重置数据目录为空 | 必须 `-Force`；要求服务已停止；若存在可备份数据先自动做 `pre-reset-*.zip`，再清空并重建数据目录；成功 0，失败 1，缺 `-Force` 2 |

### 3.1 选项

| 选项 | 适用命令 | 说明 |
|---|---|---|
| `-ConfigPath <路径>` | 全部 | 配置文件路径；缺省为仓库根 `config\wt-private.json`；相对路径相对调用者当前目录解析 |
| `-Port <1..65535>` | `doctor`、`build`、`start`、`status` | 覆盖配置中的 `server.port`；`build -Port` 把端口写入副本；`start -Port` 必须与副本 `win64\wto_ws.cfg` 中端口一致，不一致返回 3 并提示先 `build -Port` |
| `-Json` | 全部 | stdout 仅输出单个 JSON 对象（UTF-8）；错误也输出 JSON；人类提示被抑制 |
| `-BackupPath <zip>` | `backup`、`restore` | `backup`：目标 zip，可省略（默认在 `backupsDir` 生成 `wt-data-yyyyMMdd-HHmmss.zip`）；如指向已存在目录则在该目录生成默认文件名。`restore`：必需，来源 zip |
| `-Force` | `restore`、`reset` | 必需显式确认，否则退出码 2；其它命令不需要 |

`-ConfigPath` 与 `-BackupPath` 的相对路径相对**调用时当前目录**；配置 JSON 内的相对路径相对**仓库根目录**解析。未知参数、未知命令、端口越界、配置非法均返回 2。

### 3.2 JSON 输出字段

- `doctor -Json`：`command`、`ok`、`exitCode`、`ready`、`timestamp`、`effectivePort`、`host`、`healthUrl`、`configPath`、`checks[]`、`compatibility`、`errors[]`、`warnings[]`。
  - `checks[]` 每项：`id`、`status`（`ok|fail|warn|info`）、`message`、`details`。
  - `compatibility`：`ready`、`checked`、`gameVersion`、`patchTotals{exe,gui,native}`、`applied{exe,gui,native}`、`unavailableCount`、`unavailable{补丁ID:原因}`、`essentialBlockers[]`、`error`。
- `status -Json`：`command`、`ok`、`exitCode`、`state`（`running|stopped|unhealthy|unmanaged`）、`running`、`healthy`、`pid`、`port`、`healthUrl`、`loopbackOnly`、`listeners[]`、`stateFile`、`health{...}`、`message`。
- `build -Json`：成功含 `ok:true`、`gameCopy`、`dataDir`、`port`、`copyMode`、`reusedCopy`、`copy{totalFiles,totalBytes,copiedFiles,copiedBytes,linkedFiles,linkedBytes}`、`sourceHashes`、`buildLog`、`buildState`、`markerPath`、`upstreamCommit`、`applied`、`patchTotals`；阻塞含 `ok:false`、`blocked:true`、`blockers[]`、`compatibility`；失败含 `ok:false`、`message`、`buildLog`。
- `start -Json`：成功含 `ok:true`、`pid`、`port`、`healthUrl`、`health{app,pid,statusCode,...}`、`listeners[]`、`loopbackOnly:true`、`stdoutLog`、`stderrLog`、`stateFile`、`alreadyRunning`；失败含 `ok:false`、`exitCode`、`message` 与日志路径。
- `stop -Json`：`ok`、`stopped`、`alreadyStopped`、`pid`、`port`（停后为状态文件记录的受管端口，无状态时若探测到未受管服务则有 `unmanagedDetected:true`）、`message` 等。
- `backup -Json`：`ok`、`backupPath`、`bytes`、`sourceBytes`、`fileCount`、`includedRoots[]`、`excludedRoots[]`、`createdAt`。
- `restore -Json`：`ok`、`backupPath`、`dataDir`、`restoredFileCount`、`safetyBackupPath`（如有）、`restoredAt`。
- `reset -Json`：`ok`、`dataDir`、`preResetBackupPath`（如有）、`resetAt`。

## 4. 构建预检与门禁

`doctor` 与 `build` 共用 `scripts/wt-preflight.mjs`（只读、不写文件），调用上游 `packages/patcher/src/index.ts` 的 `checkPatchSet`、`checkGameBuild`、`patchFeatures`、`ESSENTIAL_FEATURES`。

| 门禁 | 检查内容 | 失败时表现 |
|---|---|---|
| 上游基线 | `.upstream-source.json` 的 commit 与 `upstream.expectedCommit` 匹配；`package.json`、`scripts/build-game-copy.ts`、`apps/server/src/cli.ts`、`packages/patcher/src/index.ts`、`node_modules` 存在 | doctor FAIL；build 阻塞并列出 `upstream-*`/`node-modules-missing` |
| 原生钩子 | `paths.nativeDir\wto_ws.dll` 存在且非空 | doctor FAIL；build 阻塞 `native-hook-*` |
| 原版版本与完整性 | 四个核心文件存在且 SHA-256 等于 `client.coreSha256`；`win64/aces.exe` PE 版本等于 `client.expectedVersion` | doctor `client` FAIL；build 阻塞 `core-*` / `client-version-mismatch` |
| 补丁集定义 | `exe/`、`gui/`、`native/`、`versions/` 存在；`checkPatchSet` 可解析；exe/GUI/native 定义数量等于 `upstream.expectedPatchCounts`（当前 14/50/23） | doctor `patches` FAIL；build 阻塞 `patch-folder-*` / `patch-count-mismatch` / `patch-check-failed` |
| 全量补丁命中 | `checkGameBuild` 对当前 `win64/aces.exe` 与 `gui.vromfs.bin` 跑 exe、GUI、native 全部定义；要求 `unavailable` 为空 | doctor `compatibility` FAIL；build 阻塞 `patch-unavailable`（逐条列出补丁 ID 与原因），退出码 3，**不写游戏副本** |
| 版本记录（信息项） | `patches/versions/<expectedVersion>.jsonc` 是否存在 | 仅 warning `no-target-version-record`，不单独阻塞；便于区分“补丁命中”与“已有核对记录/游戏内验收” |
| 端口 | 有效端口（配置或 `-Port`）在 TCP 监听表中无占用 | doctor `port` FAIL；build 阻塞端口冲突；start 阻塞（退出 3） |
| 磁盘 | `gameCopy`/`dataDir` 所在卷剩余不低于 `build.minimumFreeSpaceGiB` | doctor `disk` FAIL；build 阻塞；复制助手还会核对实际需复制字节 + 预留 |
| 副本目标 | `gameCopy` 不得等于/位于原版内或 Steam `steamapps` 内；若已有受管副本，其 `.wt-private-copy.json` 记录的来源路径/版本必须与当前配置一致；非空且无标记的目录不覆盖 | 配置路径问题返回 2；目标冲突在 build 预检阶段作为阻塞返回 3 |

`build` 遇到任何阻塞时不创建 `gameCopy`、不写数据目录、不生成新日志，仅输出阻塞列表；JSON 的 `blockers[]` 包含每条 `code: message`，`compatibility.unavailable` 提供逐补丁原因。

## 5. 构建实现细节

1. 预检全部通过后，创建 `dataDir/logsDir/stateDir/tmpDir`。
2. 若尚无受管 `gameCopy`（或仅有空目录）：在同卷同级目录创建暂存目录 `<gameCopy>.staging-<时间戳>`，运行 `scripts/wt-copy-game.mjs`：
   - 只读 `stockGame`，不写入原版；拒绝 `gameCopy` 在原版内/包含原版/位于 `steamapps`。
   - 排除原版顶层玩家数据与日志目录：`.game_logs`、`cache`、`replays`、`screenshots`、`usermissions`、`userskins`、`usersights`、`.gaijin_updater_logs`、`.launcher_log`、`.obsolete`、`.start_app_logs`、`warthundercdk`、`wtoffline`；跳过含 `WTOffline Launcher.exe` 的内嵌启动器目录；不跟随符号链接/联接。
   - `copyMode=hardlink`（默认）：仅对上游 `isHardlinkableResource` 白名单（`content/`、`content.hq/` 下后缀 `.dxp.bin`、`.grp`）创建 NTFS 硬链接；其余文件实际复制。要求原版与目标父目录同卷；空间预检按实际复制字节 + `copyReserveMiB`。
   - `copyMode=copy`：全部文件实际复制（占用约 26+ GiB，适合不同卷或硬链接不可用时手工切换配置）。
   - 复制失败时清理未完成暂存目录；非空目标或硬链接失败不静默降级。
3. 调用官方上游脚本（`WorkingDirectory=upstream`，使用当前 `node`）：
   `node scripts/build-game-copy.ts --game <stockGame> --out <构建目录> --data <dataDir> --port <port> --patches <patches> --native <nativeDir> --verbose`
4. 保存完整 stdout/stderr 至 `logsDir/build-<yyyyMMdd-HHmmss-fff>.log`。官方脚本退出非 0 时清理本次暂存副本并返回 1。
5. 构建成功后复核原版四个核心文件 SHA-256 仍全部等于配置期望值；若发生变化（如官方更新器同时改写），本次构建判失败并报告不匹配文件。
6. 读取构建目录 `win64/wto_ws.cfg` 校验 `port=<有效端口>`；缺失或不符则失败。
7. 将托管标记 `.wt-private-copy.json` 写入构建目录（含来源、版本、端口、上游 commit、补丁数量、原生 DLL 哈希、构建时间），随后将暂存目录移动为最终 `gameCopy`；写入 `stateDir/build.json`。
8. 若已有受管副本且来源/版本匹配，则复用已有 `gameCopy`，直接调用官方脚本在原副本上原子重写修改文件（不再重新复制资源）；目标目录须先处于可写状态。

构建不会复制或修改 `E:\WarThunder` 的玩家数据；独立副本保留完整原始目录布局。构建日志中的 `wrote ...` 行是官方脚本写入的最终文件路径。

## 6. 服务启动、健康与停止

- 状态文件：`stateDir/server.json`，字段含 `pid`、`processStartTimeUtcTicks`、`startedAt`、`port`、`host`、`healthUrl`、`gameCopy`、`dataDir`、`upstream`、`cliScript`、`nodeExecutable`、`stdoutLog`、`stderrLog`、`configPath`。
- 启动：`start` 检查受管副本标记、关键产物、副本配置端口、TCP 端口占用、Node 版本、上游 CLI；随后调用 `wt-launch-server.mjs` 以分离进程启动 `node apps/server/src/cli.ts --game <gameCopy> --data <dataDir> --port <port>`，stdout/stderr 写 `logsDir/server-<时间>.out.log` / `.err.log`。
- 就绪轮询：使用不走代理的 .NET `HttpClient` 请求 `http://127.0.0.1:<port>/_wto/health`，要求 HTTP 200 JSON `{"app":"wto-server","pid":<受管PID>}`；同时查询该 PID 在目标端口的 TCP 监听地址全部为回环（127.0.0.1/::1）。首次数据提取通常 15–20 秒，默认最多等 120 秒；超时或进程提前退出会尝试清理受管进程、移除状态文件并输出日志尾部。
- 幂等：`start` 在受管服务已健康时直接返回 0（`alreadyRunning=true`），不重复拉起；`stop` 在已停止时返回 0（`alreadyStopped=true`）。
- `status` 判定：`running`=状态 PID 存活+启动时间与命令行匹配+健康 PID 一致+该 PID 监听全部回环；`stopped`=无状态文件且健康端点未响应；`unmanaged`=无状态但端口上有 `wto-server`；其它/陈旧状态/健康异常= `unhealthy`。
- `stop`：核对状态 PID 的启动时间与 Win32_Process 命令行（包含 `apps/server/src/cli.ts`、当前 dataDir、port）后调用强制结束并等待退出；停后健康探测与 TCP 监听检查使用**状态文件 `server.json` 中的 `port`**，因此 `start -Port N` 之后直接 `stop`（不传 `-Port`）即可。无受管状态文件时幂等返回 0；若当前配置端口上仍有未受管 `wto-server`，只报告 `unmanagedDetected=true`，不结束它。状态损坏/身份不符返回 1 且不结束任何进程，也不误杀 PID 复用的无关进程。上游服务按请求写盘，停止前仍建议先确认无正在进行的本地操作。当前最终默认服务运行在 27015，停止/重新启动命令见 README；日常仅需查看时使用只读 `status -Json`。

## 7. 数据备份、恢复与重置

数据目录默认 `runtime/data`，其中可能包含 `accounts.json`、`saves/`、`clans.json`、`tuning/`、`asset-pack/`、`cache/`、`logs/` 等。本控制面管理用户数据，不把账号或存档写入仓库源码。

### 7.1 备份（backup）

- 要求服务已停止：仅由受管状态文件与进程身份校验确认受管进程仍存活时返回 1，提示先 `stop`。未受管 `wto-server`（无本控制面状态文件）不属于受管服务，备份/恢复前请自行确认其归属；避免配置默认端口上的无关服务干扰以 `-Port` 启动的受管服务维护命令。
- 包含数据目录根下除 `backup.exclude` 外的所有条目；默认排除 `cache`、`logs`（可从游戏重建的缓存与服务流量日志），包含 `accounts.json`、`saves/`、`clans.json`、`tuning/`、`asset-pack/` 等其余内容。
- 生成 zip 根目录包含 `manifest.json`（`app=wt-private`、`kind=data-backup`、`schemaVersion=1`、时间、源目录、包含/排除根名称、文件数、源字节数）及实际数据条目；不覆写已存在的目标 zip。
- 备份包可能包含本地账号哈希、存档以及本地服务器生成的 TLS 私钥（例如 `tls/server.key`；实测独立验证备份中包含），应视为敏感数据妥善保管，不提交 Git、不公开分发。
- 指定 `-BackupPath` 不得位于 `dataDir`、原版目录或 `gameCopy` 内；父目录自动创建。

### 7.2 恢复（restore）

- 必须 `-BackupPath <zip> -Force`，且服务已停止。
- 校验 `manifest.json` 与所有条目路径：拒绝绝对路径、盘符、`..` 或规范化后超出暂存目录的条目（zip-slip），校验失败保持现数据不变。
- 先将备份解到 `dataDir` 同级的 `<dataDir>.restore-<时间>-<短ID>` 暂存目录；若当前 `dataDir` 有可备份数据，先自动生成 `backupsDir/pre-restore-<时间>.zip`（同一排除规则）作为安全点；随后将旧数据目录改名保留、把暂存移入 `dataDir`，确认成功后清理旧目录。失败时清理暂存并尝试回滚原目录。
- 恢复是整目录替换：备份之后新增的账号/存档/调参文件会被移除，回到备份时状态；恢复后首次 `start` 由服务重新校验并加载数据。

### 7.3 重置（reset）

- 必须 `-Force`，且服务已停止；不需要 `-BackupPath`。
- 若 `dataDir` 存在可备份内容，先自动生成 `backupsDir/pre-reset-<时间>.zip`；随后删除并重建空的 `dataDir`（`cache/`、`logs/` 也一起清空，但安全备份默认不包含它们）。
- 仅操作 `dataDir`；不删除 `gameCopy`、原版、`stateDir`、`logsDir`（控制面服务日志/构建日志）或 `backupsDir` 中既有备份。
- 回滚：`stop` 状态下执行 `restore -BackupPath <pre-reset-或曾有备份.zip> -Force` 即可恢复账号/存档；`start` 后重新初始化本地运行数据。

## 8. 配置参考（config/wt-private.json）

| 字段 | 默认值 | 说明 |
|---|---|---|
| `schemaVersion` | `1` | 必须为 1 |
| `paths.upstream` | `upstream/WT-Offline-official` | 官方上游只读快照根目录 |
| `paths.patches` | `compat/patches-263` | 2.63 适配补丁集（含 `exe/`、`gui/`、`native/`、`versions/`） |
| `paths.stockGame` | `E:\WarThunder` | 原版客户端目录，只读 |
| `paths.gameCopy` | `<GAME_COPY>` | 独立完整副本输出目录；不得在原版内、含原版、位于 `steamapps`；不得与 `dataDir` 重叠 |
| `paths.dataDir` | `runtime/data` | 本地服务数据目录；不得为仓库/上游/补丁/原版/`gameCopy` 的祖先，不能包含 `backupsDir`/`stateDir`/`logsDir`/`tmpDir` |
| `paths.backupsDir` | `runtime/backups` | 默认备份输出目录及自动安全备份目录 |
| `paths.stateDir` | `runtime/state` | `server.json` 运行状态与 `build.json` 构建记录 |
| `paths.logsDir` | `runtime/logs` | 构建日志与受管服务 stdout/stderr 日志 |
| `paths.tmpDir` | `runtime/tmp` | 启动助手结果文件与备份/恢复临时区域 |
| `paths.nativeDir` | `upstream/WT-Offline-official/build/native` | `wto_ws.dll` 所在目录，传给上游构建 `--native` |
| `paths.nodeExecutable` | `node` | 命令名或路径；相对路径相对仓库根；可用绝对路径锁定具体 Node |
| `upstream.expectedCommit` | `bb0d4852fb5482810baa11847ada00836844697b` | `.upstream-source.json` 的 commit 必须匹配（支持前缀匹配）；对应官方开放 PR #8（base `755f9844...`，待合并/尚未合并） |
| `upstream.minimumNodeMajor` | `24` | doctor/start 的最低 Node 主版本 |
| `upstream.expectedPatchCounts.exe/gui/native` | `14 / 50 / 23` | 补丁集定义数量门禁；如上游或适配补丁集有意增删定义需同步更新此配置 |
| `client.expectedVersion` | `2.63.0.13` | 原版 PE 文件版本；同时用于受管标记校验 |
| `client.coreSha256.<相对路径>` | 四个核心文件哈希 | `win64/aces.exe`、`gui.vromfs.bin`、`char.vromfs.bin`、`aces.vromfs.bin` 的期望 SHA-256（小写十六进制）；原版更新后需重新核对适配并更新 |
| `server.host` | `127.0.0.1` | 校验为固定回环值，其它值配置错误（退出 2） |
| `server.port` | `27015` | 默认服务/构建端口；可被命令行 `-Port` 覆盖 |
| `server.startupTimeoutSeconds` | `120` | `start` 轮询健康的最长秒数 |
| `server.stopTimeoutSeconds` | `15` | `stop` 等待进程退出的最长秒数 |
| `server.healthTimeoutMilliseconds` | `1500` | 单次健康 HTTP 探测超时（毫秒） |
| `build.copyMode` | `hardlink` | `hardlink`（白名单静态资源硬链接，其余复制；要求同卷）或 `copy`（全部复制） |
| `build.minimumFreeSpaceGiB` | `4` | doctor/build 预检的最低剩余空间（GiB） |
| `build.copyReserveMiB` | `256` | 复制助手预检额外预留空间（MiB） |
| `backup.exclude` | `["cache","logs"]` | 备份排除的数据目录顶层名称，仅允许简单名称 |
| `backup.compression` | `Optimal` | zip 压缩：`Optimal`、`Fastest`、`NoCompression` |

优先级：内置默认配置 → `-ConfigPath` 指定的完整 JSON → 命令行 `-Port` 覆盖端口。没有隐式环境变量覆盖。所有相对路径（配置内）相对脚本所在仓库根；显式 `-ConfigPath`/`-BackupPath` 相对调用者当前目录。修改端口后必须 `build -Port <新端口>` 再 `start -Port <新端口>`；修改 `dataDir` 后建议重新 `build`，以确保商店包 GUID 等与构建时读取的调参目录一致。

## 9. 故障排查

| 现象 | 原因与处理 |
|---|---|
| `doctor` 返回 1，`compatibility` FAIL，`build` 返回 3 | 2.63 适配尚未全部完成，或补丁集缺少定义/数量不符。按 `doctor` 输出的 `未命中/依赖缺失明细` 处理；不要跳过预检。也可查看 `doctor -Json` 的 `compatibility.unavailable`、`essentialBlockers` |
| 提示 `core-hash-mismatch` / `client-version-mismatch` | 原版客户端被更新或不是锁定版本；核对版本并等适配完成后更新配置/补丁，不要用错误版本强行继续 |
| 提示 `no-target-version-record` | 只是警告：目标版本记录缺失。当前 PR #8 基线下 `patches/versions/2.63.0.13.jsonc` 已存在，正常 `doctor` 不会出现该警告；若更换补丁集后出现，应补齐对照记录后再做最终验收 |
| 端口被占用 | `doctor`/`status` 会给出地址与 PID/进程名；若是外部服务，先自行确认并停止或换端口：`build -Port <新端口>` + `start -Port <新端口>`。脚本不会结束未受管进程 |
| 启动被阻止：`副本构建端口为 X，与当前启动端口 Y 不一致` | 重跑 `build -Port Y`，或在 `start` 使用 X；构建时端口写入副本网络地址与 `wto_ws.cfg`，两处必须一致 |
| 启动失败/超时 | 查看 `runtime/logs/server-*.out.log` 与 `.err.log`；首次静态数据提取需 15–20 秒，确认 `startupTimeoutSeconds` 足够、数据目录可写、磁盘余量充足；排查端口/杀毒拦截 |
| `status` 显示 `unmanaged` | 端口上存在 `wto-server`，但没有当前配置的状态文件；可能是其它配置启动的服务。先找到 PID/来源，不要用本控制面的 `stop` 结束它 |
| `status` 显示 `unhealthy` 或 `stop` 提示身份不符 | 状态文件与进程不一致/损坏；检查 `stateDir/server.json`、对应 PID 命令行与日志，确认后人工处理，脚本不会结束不匹配的进程 |
| `gameCopy 已存在但缺少有效托管标记` / 来源版本不匹配 | 控制面只覆盖自己生成的受管副本。请换一个新的 `paths.gameCopy`，或人工确认后迁移旧目录；不会删除/覆盖未知目录 |
| 提示 `hardlink 或同卷部署不可用` | `gameCopy` 与原版不在同一卷或文件系统不支持硬链接。把 `gameCopy` 放到原版同卷（例如 `<GAME_COPY>`），或在配置中设置 `build.copyMode = "copy"`（需约 26+ GiB 空间） |
| `build` 后原版完整性复核失败 | 构建期间官方启动器/更新器改写了原版（如 `gjagent` 在运行）。先正常退出官方启动器/更新进程，核对客户端版本与适配后重新构建；脚本已报告不匹配且未把该次暂存副本作为成功结果发布 |
| 备份返回 1“受管服务进程仍在运行” | 先 `stop` 再备份；恢复/重置同样要求受管服务停止。只读状态或历史未受管服务请用 `status -Json` 确认；`stop` 不会结束未受管进程 |
| `restore` 报备份缺少 manifest、类型不受支持、非法路径 | 只接受本控制面 `backup` 生成的带 manifest 的 zip；异常包会被拒绝且不改动现有数据 |
| `reset -Force` 后启动没看到旧账号 | 重置设计为清空数据目录；用 `reset -Json` 返回的 `preResetBackupPath` 或 `backupsDir/pre-reset-*.zip` 执行 `restore ... -Force` 回滚 |
| Node/上游检查失败 | 确认 `node --version` ≥24；如果 PATH 首选版本不符合，可在配置 `paths.nodeExecutable` 指向目标 Node；确认上游 `node_modules`、`build/native/wto_ws.dll` 存在 |

## 10. 验证记录与已知限制

### 10.0 最终基线与验证口径

- 截至 2026-12-17 18:06 +08:00，最终基线切换为官方开放 **PR #8** 工作树（commit `bb0d4852fb5482810baa11847ada00836844697b`，base `755f9844...`；PR 地址 `https://git.wto-project.net/Sh3ll_in_Sh3ll/WT-Offline/pulls/8`，**待合并/尚未合并**）。
- `compat/patches-263` 已同步 PR 的 `patches/`；`checkPatchSet` 实测 exe **14** / GUI **50** / native **23**，`versions/2.63.0.11.jsonc` 与 `versions/2.63.0.13.jsonc` 均存在。本控制面只读使用该最终补丁集，不写入。 
- 原版 `E:\WarThunder` 版本 2.63.0.13；四个核心文件 SHA-256 在 doctor、真实构建与启停后复核一致：`win64/aces.exe` `8d611a76…c74dd`、`gui.vromfs.bin` `e9ac449f…6b0a1`、`char.vromfs.bin` `dbfe796f…4f2ef`、`aces.vromfs.bin` `89287767…5bee`。
- 下列 10.1 是 task-3 控制面自身在 PR #8 基线上的真实验证与隔离夹具自测；10.2 是 task-4 独立验证状态。两者不互相替代，最终验收结论以验证负责人的 `reports/verification.md` 为准。

### 10.1 已完成的控制面验证（task-3，2026-12-17）

| 场景 | 结果 | 证据摘要 |
|---|---|---|
| `doctor`（官方 PR #8 基线） | **通过，退出 0** | 18:01 快照默认配置、27015 当时空闲：`ready=true`、`doctor -Json` 纯 JSON、stderr 0 字节；15 项检查中 12 项 ok（powershell/os/node/upstream/node-dependencies/native-hook/client/patches/compatibility/paths/disk/port）、2 项 info（服务停止/未构建）与 1 项 warn（检测到更新器/游戏进程）；核心计数 exe **14/14**、GUI **50/50**、native **23/23**、`unavailableCount=0`；`patches/versions/2.63.0.13.jsonc` 存在，无版本记录警告；上游 commit `bb0d4852...` 匹配、`wto_ws.dll` 428,544 字节；Node v26.7.0。 |
| 真实 `build`（官方 PR #8 构建脚本 + 同步后的 `compat/patches-263`） | **通过，退出 0** | 18:04 +08:00，隔离配置端口 **27443**、临时 `gameCopy=<SMOKE_GAME_COPY>\game-copy`、数据/状态/日志在临时目录 `wt-control-smoke-8de067`（避开并行烟测占用的 27015；临时副本与临时目录均在取证后清理）。硬链接模式：总计 4,120 文件、28,518,515,294 字节；硬链接 3,401 文件、20,431,346,976 字节；实际复制 719 文件、8,087,168,318 字节。官方 stdout：`exe: 14 patch(es) ready, 0 unavailable`；`network.blk: 200 address(es) now point to 127.0.0.1:27443`；`settings.blk: 3 address(es)`；`gui.vromfs.bin: 50 GUI patch(es) ready, 0 unavailable`；`wto_ws.cfg: 23 native module(s) ready, 0 unavailable`；写出 `char.vromfs.bin`、`aces.vromfs.bin`、`gui.vromfs.bin`、`win64/aces.exe`、`win64/wto_ws.dll`、`win64/wto_ws.cfg`、`game.vromfs.bin` 共 7 个文件，exitCode=0。产物检查：六项核心产物均非空（aces.exe 138,341,968；wto_ws.dll 428,544；wto_ws.cfg 15,266；char 1,291,267；aces 20,647,553；gui 4,576,910 字节），`wto_ws.cfg` 首行 `port=27443`，托管标记存在；构建后原版四核心哈希未变。 |
| 真实 `start`（隔离配置，上游真实服务） | **通过，退出 0** | 18:05:25 启动，约 39.9 秒完成首次数据提取与就绪（当时有并行负载，仍远低于 120 秒超时）；受管 PID **41460**；`GET http://127.0.0.1:27443/_wto/health` 返回 `{"app":"wto-server","pid":41460}`；`Get-NetTCPConnection` 仅 `127.0.0.1:27443` 绑定 PID 41460；`loopbackOnly=true`；stdout 日志尾部包含数据集提取行、`local server listening on 127.0.0.1:27443`、流量日志路径；stderr 日志 0 字节；数据目录创建了 `cache/`、`logs/`、`tls/`、`clans.json` 等，状态文件与 `build.json` 位于配置的 `stateDir`。 |
| 真实 `status` / `stop` | **通过，退出 0 / 0** | `status -Json`：`state=running`、`running=true`、`healthy=true`、`loopbackOnly=true`、PID 41460、port 27443；独立健康探测与监听表一致。`stop -Json` 约 5.79 秒返回 `ok=true, stopped=true, pid=41460, stateFileRemoved=true`；随后 PID 41460 不存在、27443 监听数 0、状态文件不存在，再次 `status` 返回退出 **3**、`state=stopped`。 |
| 隔离假 CLI 生命周期夹具 | 通过 | 中文+空格临时路径：`status` stopped=3；`start`=0 且 PID/health 对齐、仅 `127.0.0.1:27931`；重复 `start` 幂等 0；运行中 `backup` 被阻止返回 1；`stop`=0 进程退出并清状态；重复 `stop`=0；`-Port` 与副本不一致时 `start`=3 阻断。 |
| 备份/恢复/重置（隔离数据夹具） | 通过 | `backup` zip 含 `manifest.json`/accounts/saves/clans/tuning，默认排除 cache/logs；显式 `-BackupPath` 生效且不覆盖已有文件；restore/reset 缺 `-Force` 返回 2；`restore -Force` 恢复中文存档并自动生成安全备份；`reset -Force` 自动 pre-reset 备份并清空；恶意 `../escape.txt` zip 被拒且现有数据不变。 |
| 副本准备（隔离小文件夹具） | 通过 | 硬链接模式仅白名单 `content/*.dxp.bin` 与源共享 inode，`win64/aces.exe`、`levels/a.bin` 等独立复制，排除 `cache`/`.game_logs`；`copy` 模式全部独立复制；非空目标被阻止；原版文件保持不变。 |
| 最终默认部署（Lead 执行，环境侧只读复核） | **运行中且健康** | 19:18 +08:00 Lead 用本控制面在默认配置完成最终 `build` 与 `start`：`gameCopy=<GAME_COPY>`（`.wt-private-copy.json` 与 `runtime/state/build.json` 19:18:12 更新；构建日志 `runtime/logs/build-20261217-191748-626.log`，EXE 14/0 unavailable、GUI 50/0、native 23/0、exitCode 0）、`dataDir=runtime/data`、`runtime/state/server.json`（startedAt 19:18:30，`port=27015`）、服务日志 `runtime/logs/server-20261217-191830-676.out.log`。19:19–19:20 环境侧只读复核：受管 PID **16368**；`status -Json` 退出 0、`running/healthy/loopbackOnly=true`、监听仅 `127.0.0.1:27015`；独立健康响应 `{"app":"wto-server","pid":16368}`；`doctor -Json` 退出 0（14 项 ok、1 项 warn 更新器进程；补丁 14/50/23、unavailable 0）。最终服务未停止。 |
| `stop` 端口缺陷修复与回归（task-4 首轮 P6-1 发现） | 已修复并通过隔离回归 | 首轮验证中，验证器以 `-Port <override>` 启动受管服务，但随后 `stop -ConfigPath` 未再传 `-Port`；旧实现停后检查误用配置默认端口 27015，受管 PID 已退出却因 27015 上有并行探针而返回退出 1。修复：`stop` 及维护检查以状态文件记录的受管端口为准；无受管状态时 `stop` 幂等返回 0（未受管端口只警告 `unmanagedDetected=true`，不结束它）；备份/恢复的受管进程检查不再受无关默认端口服务影响。隔离双端口回归（中文+空格路径，默认配置端口 27941 上运行外源假 `wto-server`，受管服务 start `-Port 27942`）：`start`=0、运行中 `backup`=1、`stop`（不传 `-Port`）=0 且受管 PID 退出/27942 释放、外源 PID 存活、再次 `stop`=0 且 `alreadyStopped=true, unmanagedDetected=true, foreignAlive=true`、外源占用默认端口时 `backup`=0、最终默认 PID 16368 未受影响。 |

真实构建备注：官方 PR #8 的构建 stderr 包含一行 `multiple variants apply for local_mp_nuke.shell_launch; using 2.63.0.11 by version preference`（上游补丁多变体按版本优先选择），本次官方脚本 exitCode=0、native 23/23 全部 ready；该提示来自上游补丁定义，供独立验证/源码审查参考。

### 10.2 实机冒烟与独立全链路验证

#### Lead 实机冒烟（非独立验证，2026-12-17 18:02–18:05）

- 原始记录：[manual-smoke-2.63.0.13.md](manual-smoke-2.63.0.13.md)（记录人 Lead，已更新恢复后的证据索引），证据位于 `docs/evidence/`。**OBS-6 已关闭（恢复后的证据经环境侧独立复核）**：`hangar-2.63.0.13.webp` 为有效 WebP、2560×1440、554,574 字节、可正常解码，SHA-256 `2431fa5085d172e78eef4b41e440c016c0424b8942f0fe984bbec0074adbab33`；`login-2.63.0.13.png` 为有效 PNG、2560×1440、5,953,067 字节、可正常解码，SHA-256 `806e6eedf3a385935c647fc17e00355f5f005d424da32e97eda963d13f1d8f9d`；`pr8-requests.jsonl` 为 28,163 字节、69 行、69/69 行均为有效 JSON、0 个 NUL 字节、以换行结尾，SHA-256 `82a158e1e9c815923ab96a3979ba6ffac377a550b64a3636974a8babd1f37614`（含本地注册/登录、char 与匹配/模式查询请求）；`pr8-build.log` 31,916 字节可读。环境侧已用 Pillow 解码并核对尺寸，机库截图可见 `LocalTester`、15,000 银狮、500 金鹰、三号坦克 E 型与游戏版本 2.63.0.13，登录截图可见游戏版本 2.63.0.13。`reports/verification.md` 已于 2026-12-17 19:34 清理修订（OBS-6 于 19:31 复核关闭），确认恢复后的 WebP/PNG 可解码、请求日志 69 行且 0 NUL 字节；当前状态以本段、手册证据与更新后的报告为准。
- 覆盖结果（由 **Lead 实机执行**，验证员未操作游戏 UI）：官方 PR #8 基线，2.63.0.13 副本构建 exit 0（EXE 14/14、GUI 50/50、native 23/23），启动本地服并注册本地账号 `localtester`，游戏内 `wto_ws.log` 记录 20/20 LocalMP 模块安装，界面登录、离线声明并进入陆战街机机库（顶部显示 `LocalTester`、15,000 银狮、500 金鹰、三号坦克 E 型）。
- 边界：未在界面中完成整场战斗/结算/回放，未验证 ATGM 实机发射、步兵/地图包或启动器自更新。当时使用历史冒烟副本 `<SMOKE_GAME_COPY>\game-copy` 与数据目录 `runtime/data-pr8`；二者为**历史归档路径，不属于最终交付路径，均已清理**。Lead 已在最终默认 `runtime/data` 注册本地账号 `localtester`，最终默认服务正在运行（详见 10.1）。

#### 独立全链路验证（task-4，protocol-scout，正式报告已落盘）

- 正式报告：[verification.md](../reports/verification.md)（33,409 字节，2026-12-17 19:34 清理修订；SHA-256 `2E33860F61A3F7A9D02021E5B0AAA91FB8005D6D72242EBB4F2A4881E7FDB387`）。**正式结论：PASS**——独立自动验证 **44/44 项通过、exitCode=0**，另有 P8 文档/归属/交付人工审查通过；报告同时列出非阻断观察与未覆盖项。
- 自动验证运行于 2026-12-17 19:18:52–19:22:05 +08:00，使用隔离配置（默认端口 55713、命令行覆盖受管端口 55714）与独立工作根 `<VERIFY_TMP>`（验证完成后已清理，证据保存在 reports/verify-artifacts）；全程未触碰默认最终服务 PID 16368（27015）。主证据 `reports/verify-artifacts/e2e-summary.json`（`exitCode=0`、`checkCount=44`、`failedCount=0`）及各阶段 `e2e-*.stdout/stderr.txt`、`server-logs/`、`server-state/` 已归档。

| 独立验证域 | 真实结果（摘自报告与 e2e-summary） |
|---|---|
| 基线/补丁/原版 | PASS。官方 Node `checkGameBuild`：2.63.0.13、EXE 14/14、GUI 50/50、native 23/23、unavailable=0，实时结果与 `versions/2.63.0.13.jsonc` 一致；官方 Python `wtotools.exepatch` EXE 14/14；修正 from-import 续行解析后 37 个改动 `.nut` 全部编译通过、errors=0（原始误报见下）；原版四核心文件在补丁检查、构建与全流程结束后均未变化。 |
| 真实隔离构建 | PASS。`build` exit 0、ok=true、stderr 为空，阶段约 45 秒；6 个关键产物非空；副本 `aces.exe` SHA-256 `C1DF559D77E7A37EA7589C94440695D2C062D4F425A16EDE4342A602E4D736FA` 与原版不同；官方日志 EXE 14 ready/0 unavailable、GUI 50 ready/0 unavailable、native 23 ready/0 unavailable；未在 `E:\WarThunder` 写入 `wto_ws.cfg` 或改写核心文件。 |
| 启动/健康/回环 | PASS。`start` exit 0（首次静态数据提取约 24 秒），受管 PID 14764；`status` exit 0（running/healthy/loopbackOnly=true）；独立 TCP 表仅 `127.0.0.1:55714`、单一 PID；间隔 1 秒两次 `GET /_wto/health` 均 HTTP 200、`{"app":"wto-server","pid":14764}`；重复 `start` exit 0 且 PID 不变。 |
| 注册/登录 API（真实服务，无游戏 UI） | PASS。`POST /_wto/register` 成功 201（userId 100000001、nick Verifier）；非法 Origin 403、错误 Content-Type/缺字段 400、重复注册 409；`POST /login.php` 成功 200、status=OK、token 长 32、JWT 三段且未过期；错误口令/未知账号/空登录均 200+LOGINERROR 无 token；`accounts.json` 保存哈希、未出现测试明文口令。 |
| 配置覆盖与校验 | PASS。`server.port=55713` + `-Port 55714` 覆盖生效，状态文件记录 port=55714 且数据/副本均位于隔离工作根；`tuning/new-profile.jsonc` 覆盖被官方 `loadTuning` 接受（silverLions=424242、goldenEagles=777）；非法端口 70000 执行 `status` 退出 2 并报范围错误；负 silverLions/错误类型的非法 tuning 被官方加载器拦截。 |
| 停止/重启持久化 | PASS。`stop` exit 0、ok=true、PID 14764 退出、55714 监听数 0；二次 `stop`（无 `-Port`）exit 0 幂等；重启后账号 A（100000001）仍可登录（status=OK）；最终 `stop` exit 0、无残留进程。**首轮 OBS-1 端口上下文缺陷已修复并在本轮回归通过。** |
| 备份/恢复/重置/回滚 | PASS。备份 zip 含 `manifest.json`、`accounts.json`、`clans.json`、`tls/server.crt`、`tls/server.key`、`tuning/new-profile.jsonc`，排除 `cache/`、`logs/`；备份后重启新增账号 C 201，`restore -Force` 后 health=200、A 仍 OK、C 变 LOGINERROR，并自动生成 `pre-restore-20261217-192036.zip`；`reset` 缺 `-Force` 退出 2，`reset -Force` exit 0、自动生成 `pre-reset-20261217-192108.zip`、重启后旧 A LOGINERROR；再 `restore` 回滚后启动 health=200、A 再次 OK；共生成 3 份自动安全备份。 |

**非阻断观察与上游工具问题（验证报告第 5 节）**：

- OBS-2：官方 `tools/src/wtotools/cli/__init__.py` 导入 `log_commands` 但该模块缺失，直接运行 wtotools CLI 报 ImportError；验证器改为直接调用官方 `wtotools.exepatch` 模块与 Node `@wto/patcher` API，不影响控制面与构建结果。
- OBS-3：官方 `wtotools.gui_check` 对“上一行行尾逗号、下一行续名”的 5 处原版导入产生 6 条原始误报；验证器保留原始输出并在修正 from-import 续行解析后重跑同一官方重建与 `sq.exe` 编译流程，37 个改动脚本全部 COMPILED、errors=0，未发现补丁引入未绑定符号。
- OBS-4：构建 stderr 有 `multiple variants apply for local_mp_nuke.shell_launch; using 2.63.0.11 by version preference`；属上游对 2.63.0.11/0.13 双变体的版本优先选择提示，构建 exit 0、native 23/23 ready、checkGameBuild 与版本记录一致；PR 后续变基/重排变体时应重跑核验。
- OBS-5：备份 zip 未加密且包含 `tls/server.key`、`tls/server.crt`、账号哈希与存档等敏感数据；docs/README 已醒目标注，请限制访问权限、避免提交或公开。
- OBS-6（已关闭）：验证报告 19:22 时点曾记录异常关机导致归档的两张 Lead 实机截图全零损坏、请求日志尾部补零；后续 Lead 已恢复证据为有效 WebP/PNG 与无 NUL 的完整 69 行 JSONL，环境侧独立复核哈希、尺寸、解码与逐行 JSON 均通过（详上“Lead 实机冒烟”）；当前自动验证证据仍为恢复后 19:18–19:22 新运行结果，干净可读。
- OBS-7/8：未覆盖完整 AI 对局、出生/重生、战后结算、研发落盘、回放及 ATGM/核弹/地面 AI/伤害通知等各 native 模块的游戏内逐项行为；验证员未亲自操作游戏 UI，Lead 实机范围限于登录/离线声明/选择陆军/进入机库；PR #8 尚未合并，后续修订需重跑 `doctor`、构建与独立验证。

### 10.3 已知限制

- 本控制面管理官方 WTOffline 单机离线本地服务；不实现多人同步、公网鉴权、远程对战主机或官方账号登录；上游 PR #8 仍是待合并的开放 PR，后续合并/变基可能改变补丁或版本记录，需要重跑 `doctor` 与完整独立验证。
- `stop` 在 Windows 上对受管 Node 进程执行强制结束（先核对身份），未模拟 Ctrl+C 优雅关闭；上游在每次业务操作回复前写盘，仍建议在无进行中对局/操作时停止并先备份。
- 默认硬链接模式复用官方白名单静态资源；硬链接文件与源文件共享 inode。控制面构建只原子替换非白名单核心文件；对 `gameCopy` 做人工改动时应避免原地修改硬链接文件，否则会影响原版对应静态资源。
- `backup` 的 zip 无加密且可能包含本地账号哈希、存档与本地 TLS 私钥（如 `tls/server.key`），请限制访问权限并避免提交/公开。
- 控制面自测不等同于游戏内验收；task-4 独立自动验证已 PASS（44/44），但游戏内完整 AI 对局/结算/回放、ATGM/核弹等模块行为未由验证员实机验收；Lead 实机截图已恢复并经环境侧独立解码、尺寸与哈希复核（OBS-6 关闭），实机覆盖范围仍限于 Lead 记录的登录、离线声明、选择陆军与进入机库。
- 上游工具存在非阻断缺陷（wtotools CLI ImportError、gui_check from-import 误报）；当前控制面不依赖 wtotools CLI（预检直接用 Node @wto/patcher），但若使用上游 Python 工具需按验证报告方式调用模块或修正检查器。

## 11. 许可与上游归属

- 上游 WTOffline：当前最终基线为官方开放 PR #8（`https://git.wto-project.net/Sh3ll_in_Sh3ll/WT-Offline/pulls/8`，`feat/war-thunder-2.63`，head `bb0d4852fb5482810baa11847ada00836844697b`，base `755f9844f44ca561da462b5686e417d11bcf597f`，来源分支 `https://git.wto-project.net/Jiabailisan/WT-Offline`；截至 2026-12-17 待合并/尚未合并），AGPL-3.0-or-later；许可证原文见 `upstream/WT-Offline-official/LICENSE`。本控制面只调用并封装上游与同步后的 `compat/patches-263`，未修改上游源码或补丁定义。PR 后续合并/变基后需重跑 `doctor` 并重新验证。
- 上游包含 MinHook（BSD 2-Clause，见 `upstream/WT-Offline-official/native/third_party/minhook/LICENSE.txt`）。
- 本控制面不包含游戏本体或提取数据；发行/交付时排除 `runtime/`、备份、`<GAME_COPY>` 等运行产物。
