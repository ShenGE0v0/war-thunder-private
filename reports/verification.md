# 战争雷霆本机离线部署独立验证报告（task-4）

| 项目 | 内容 |
|---|---|
| 报告角色 | task-4 独立验证：protocol-scout |
| 报告时点 | 2026-12-17 19:34 +08:00（自动全链路运行于 19:18:52–19:22:05；OBS-6 证据复核更新于 19:31；隔离验证工作根按 Lead 指示于 19:34 清理完毕） |
| 最终结论 | **PASS（独立自动验证 44/44 项通过，退出码 0）**；另有人工 P8 文档/归属/交付审查通过。存在若干非阻断观察与未覆盖项，见第 5、6 节 |
| 最终基线 | 官方开放 PR #8：branch feat/war-thunder-2.63，head bb0d4852fb5482810baa11847ada00836844697b，base 755f9844f44ca561da462b5686e417d11bcf597f；PR #8 截至报告时点为开放/尚未合并状态 |
| 验证对象 | upstream/WT-Offline-official + compat/patches-263（已同步 PR patches）+ scripts/ + config/wt-private.json + README.md + docs/operations.md + 本机 E:/WarThunder 2.63.0.13 |
| 原版客户端 | E:/WarThunder，PE 版本 2.63.0.13；win64/aces.exe SHA-256: 8D611A766DAED57562F81C5EC3FEBBD5A83C1B87229B78008B9D17654D7C74DD |
| 隔离运行环境 | 临时配置 2 个随机空闲端口：配置默认 55713、命令覆盖 55714；工作根 <VERIFY_TMP>（验证结束后已按 Lead 指示清理，含大副本全部删除）；验证仅写 reports/、tools/verify/ 与该临时工作根，未触碰默认服务 27015 |
| 主证据 | reports/verify-artifacts/e2e-summary.json（SHA-256 8FB0B170FDE64F0F283F68F2C017120F44E7CB7292D22DBA056B5CCA74195A21，exitCode=0，checkCount=44，failedCount=0）、e2e-transcript.log、各阶段 e2e-*.stdout/stderr.txt、server-logs/、server-state/、tools/verify/ |

## 1. 结论摘要

1. **独立自动验证全部通过：** 使用最新控制面脚本、官方 PR #8 上游工作树与同步后的补丁集，以官方检查库、隔离构建副本、随机端口和独立 HTTP/TCP 探测复跑，44 项检查全部 PASS，脚本退出码 0。覆盖补丁命中、doctor 预检、真实 build、start/health/status、注册/登录 API、tuning 端口覆盖、停止/重启持久化、备份、恢复、重置及重置后回滚。
2. **核心结果：** 官方补丁定义 14 EXE / 50 GUI / 23 native 全部命中，2.63.0.13 版本记录存在且与实时 checkGameBuild 结果一致；真实构建 exit 0、6 个关键产物非空；受管服务在随机覆盖端口 55714 上只监听 127.0.0.1，健康响应 PID 与监听 PID 一致；本地注册/登录、重启、恢复与回滚行为均符合预期；E:/WarThunder 四个核心文件哈希在补丁检查、构建及全流程结束后保持不变。
3. **默认服务全程未受影响：** Lead 的最终默认服务 PID 16368 在验证前后均监听 127.0.0.1:27015；验证后只读探测 health 返回 200、{"app":"wto-server","pid":16368}。验证器没有向默认端口发送启动/停止/维护命令。
4. **实机证据与验证员操作分开标注：** 游戏 UI 登录与进入机库由 Lead 在另一实机副本执行，验证员未亲自操作游戏界面；其证据见第 4 节。验证员亲自执行的是本报告第 2、3 节的控制面、服务 API 与构建验证。完整 AI 对战、结算、ATGM/核弹等游戏内行为未由验证员实机验收。
5. **非阻断观察：** 官方 wtotools CLI 存在缺失模块的 ImportError；官方 gui_check 的 from-import 续行解析对 5 个 stock 符号误报（修正解析后 37/37 COMPILED）；local_mp_nuke.shell_launch 出现多变体按 2.63.0.11 优先提示；备份 zip 未加密且包含 tls/server.key、账号哈希等敏感文件；证据归档曾受异常关机影响，Lead 已恢复归档并经独立复核：机库 WebP 截图可解码（2560×1440）、登录 PNG 截图可解码、请求日志 69 行且 0 个 NUL 字节，OBS-6 已关闭。

## 2. 最终基线与 provenance 核验

| 核验项 | 结果 | 证据 |
|---|---|---|
| 上游来源锁 | commit bb0d4852fb5482810baa11847ada00836844697b 与 upstream/WT-Offline-official/.upstream-source.json 一致；来源 https://git.wto-project.net/Jiabailisan/WT-Offline；PR https://git.wto-project.net/Sh3ll_in_Sh3ll/WT-Offline/pulls/8；base 755f9844...；PR 标记为开放/待合并 | P0-1 PASS；.upstream-source.json；README 第 3、5、87 行 |
| 补丁集同步 | compat/patches-263 与官方 PR patches 同步；定义数量 EXE 14、GUI 50、native 23；versions 含 2.63.0.11.jsonc 与 2.63.0.13.jsonc | P0-4 PASS；目录清点 |
| 版本记录一致性 | Node checkGameBuild 实时结果与 compat/patches-263/versions/2.63.0.13.jsonc 的 exe_patches、gui_patches、native_modules、native_values、unavailable、可执行文件与 GUI 包哈希全部一致；unavailable=0 | P1-1 PASS；reports/verify-artifacts/e2e-patchset.json |
| 原版核心文件 | E:/WarThunder 2.63.0.13；win64/aces.exe、gui.vromfs.bin、char.vromfs.bin、aces.vromfs.bin 四哈希与 config client.coreSha256 一致；验证前后逐一相等 | P0-1b 共 4 次 PASS；e2e-summary.json stockBefore/stockAfter |
| 工具链 | Windows x64；PowerShell 7.7.0；Node v26.7.0；Python 3.12.10；sq.exe 可用且 SHA-256 C54BF6628BADE0AB1AE54154059DC9668FA828673928A566B15495C63C173DC1 | 报告时点实测；README 第 12 行 |
| 文档与许可存在性 | README.md、docs/operations.md、上游 LICENSE（AGPLv3 文本）、MinHook BSD-2 许可文件均存在；README/docs 明确 AGPL-3.0-or-later、来源分支/PR/commit、与 Gaijin 无关联、PR 尚未合并 | P0-7 PASS；人工 P8 审查 |

## 3. 独立自动验证结果（44/44 PASS）

运行命令（验证员实际执行）：

    pwsh -NoProfile -File tools/verify/verify-deployment.ps1 -KeepWorkRoot

自动脚本以 -ConfigPath 使用隔离验证配置（路径全部在临时工作根，server.port 为随机 55713），并对命令传 -Port 55714 测试覆盖；构建与启动均在 <VERIFY_TMP> 内完成。44 条检查逐条证据在 e2e-summary.json 与各 e2e-*.stdout/stderr.txt。

### 3.1 P0/P1 基线与补丁命中

| 检查 ID | 结果 | 实测摘要 |
|---|---|---|
| P0-0、P0-7、P0-1、P0-4 | PASS | 控制面关键文件、README/docs、上游锁与补丁数量/记录均存在且匹配；EXE 14/14、GUI 50/50、native 23/23、record=True |
| P1-1 官方 Node checkGameBuild | PASS | exit=0；version=2.63.0.13；EXE 14/14、GUI 50/50、native 23/23；unavailable=0；essentialUnavailable=0；recordMatches=True |
| P1-2/3 独立 Python wtotools 复核 | PASS | EXE plan 14/14、sourceProblems=0；GUI 修正续行解析后 37 个改动 .nut 文件各自 COMPILED、errors=0（原始官方 6 条误报见第 5 节） |
| P1-4 控制面 doctor 预检 | PASS | exit=0；ready=True；effectivePort=55714；gameVersion=2.63.0.13；unavailableCount=0 |
| P0-1b 原版哈希不变 | PASS | 补丁检查后、构建后、全流程结束后核心哈希均与初始一致 |

### 3.2 P2 真实隔离构建

| 项目 | 结果 | 实测摘要 |
|---|---|---|
| 控制面 build | PASS | exit=0、ok=True、blocked=False、stderr 为空；stdout JSON 已归档 e2e-build.stdout.txt |
| 产物完整性 | PASS | 副本中 char.vromfs.bin、aces.vromfs.bin、gui.vromfs.bin、win64/aces.exe、win64/wto_ws.dll、win64/wto_ws.cfg 均存在且非空 |
| 已打补丁可区分 | PASS | 副本 aces.exe SHA-256 C1DF559D77E7A37EA7589C94440695D2C062D4F425A16EDE4342A602E4D736FA，与原版 8D611A76... 不同 |
| 隔离与原版只读 | PASS | 构建输入 E:/WarThunder 核心哈希在构建前后相同；工作根不在原版或 Steam 库内；E:/WarThunder 下未出现 wto_ws.cfg |
| 耗时与日志 | 通过 | 构建阶段约 45 秒（流程 19:18:52 起始，build 结果于 19:19:38 落盘）；官方脚本 stdout 显示 EXE 14 ready/0 unavailable、GUI 50 ready/0 unavailable、native 23 ready/0 unavailable；stderr 空；构建日志已复制到 reports/verify-artifacts/server-logs/build-20261217-191918-375.log |

### 3.3 P3 启动、健康、回环监听

| 检查 ID | 结果 | 实测摘要 |
|---|---|---|
| P3-1 start | PASS | exit=0；ok=True；pid=14764；port=55714；state=running；healthy=True；listeners=["127.0.0.1:55714"] |
| P3-2a status | PASS | exit=0；state=running；healthy=True；loopbackOnly=True；port=55714 |
| P3-2b 独立 TCP 表 | PASS | 仅 127.0.0.1:55714，单一 PID 14764；无 0.0.0.0 或 [::] 监听 |
| P3-3 两次 health | PASS | 间隔 1 秒两次 GET http://127.0.0.1:55714/_wto/health 均 HTTP 200，body={"app":"wto-server","pid":14764}；PID 与监听进程一致 |
| P3-5 幂等 start | PASS | 已运行状态再次 start exit=0；健康响应 PID 仍为 14764 |
| 首启时长 | 通过 | 首次启动服务包含从副本提取静态数据，实测约 24 秒（19:19:44–19:20:08），小于默认 120 秒超时上限 |

### 3.4 P4 注册/登录 API（真实服务，无游戏 UI）

| 检查 ID | 结果 | 实测摘要 |
|---|---|---|
| P4-1 注册成功 | PASS | POST /_wto/register（Content-Type application/json，Origin http://127.0.0.1:55714）返回 HTTP 201，body={"userId":"100000001","nick":"Verifier"} |
| P4-2 注册校验 | PASS | 非法 Origin 返回 403 {"error":"origin"}；错误 Content-Type 返回 400 {"error":"invalid-input"}；缺字段返回 400；重复注册返回 409 {"error":"already-registered"} |
| P4-3 登录成功 | PASS | POST /login.php（表单 login/password/v=2）返回 HTTP 200，status=OK；user_id=100000001；token 长度 32；JWT 三段；token_exp 为未来 Unix 秒 |
| P4-4 登录失败 | PASS | 错误口令、未知账号、空登录名均返回 HTTP 200 且 status=LOGINERROR，不带 token/jwt |
| P4-5 持久化与口令保护 | PASS | 数据目录 accounts.json 包含 userId=100000001、nick=Verifier 与 passwordHash；文件内未出现测试明文口令；随后 stop/start/restore 后该账号仍可成功登录 |

说明：登录字段实际使用 token_exp（官方 LoginService 协议字段）；P4-3 同时兼容读取 token_exp/expires，并在成功响应中核验未过期的未来时间戳。

### 3.5 P5 配置覆盖与校验

| 检查 ID | 结果 | 实测摘要 |
|---|---|---|
| P5-1 端口/路径覆盖 | PASS | 隔离配置 server.port=55713、工作根 dataDir/gameCopy 均位于临时目录；命令行 -Port 55714 覆盖生效：state/server.json 的 port=55714、dataDir 与 gameCopy 为临时绝对路径，configDefaultPort=55713 与 override 不同；管理器实际只监听 55714 |
| P5-2 tuning 覆盖 | PASS | 在临时数据目录放入 tuning/new-profile.jsonc（silverLions=424242、goldenEagles=777、gjn=0）；用官方 apps/server/src/tuning/tuning.ts 的 loadTuning 读取，返回 startingBalance.silverLions=424242、goldenEagles=777；服务使用该数据目录启动并健康 |
| P5-3a 非法端口配置 | PASS | 将临时配置 server.port 设为 70000 后执行 status，退出码 2，输出端口范围错误（1..65535） |
| P5-3b 非法 tuning 字段 | PASS | 负 silverLions 与错误类型 goldenEagles 的临时 tuning 由官方 loadTuning 拦截，非零退出并报 "silverLions must be at least 0 (found -1)" |

### 3.6 P6 停止与重启

| 检查 ID | 结果 | 实测摘要 |
|---|---|---|
| P6-1 首次 stop | PASS | exit=0、ok=True、stopped=True、pid=14764；等待后监听 55714 行数为 0，PID 14764 进程不存在；随后二次 stop 返回 exit=0（幂等） |
| P6-1b 幂等 stop | PASS | 无状态/已停止时再次 stop exit=0 |
| P7-1b 备份后重启 | PASS | stop 后执行 backup；以同一隔离配置再次 start 返回 exit=0，可继续注册账号 C（userId 100000002、nick VerifierC） |
| P6-2 重启持久化 | PASS | 经过 backup→新增 C→stop→restore→start 后，账号 A（100000001）仍可登录且 status=OK；说明重启与备份恢复后账号数据持久化正常 |
| P6-FINAL 最终清理 | PASS | 自动化流程结束前最终 stop exit=0；验证后独立确认 55714 无监听、PID 14764 不存在；默认端口 27015 的 PID 16368 保持运行 |

### 3.7 P7 备份、恢复、重置与回滚

| 检查 ID | 结果 | 实测摘要 |
|---|---|---|
| P7-1 备份 | PASS | stop 状态下执行 backup -BackupPath <workRoot>/verify-backup.zip 返回 exit=0；zip 6 个条目：accounts.json、clans.json、manifest.json、tls/server.crt、tls/server.key、tuning/new-profile.jsonc；zip SHA-256 E011706CC7183385576F4285EBB23C4C71B2F25E19F4061A77C22E04EE6081DA；缓存 cache/ 与 logs/ 未进入 zip |
| P7-1b、P4-5b、P7-1c | PASS | 备份后重启服务，新增账号 C 返回 201（userId 100000002、nick VerifierC），随后 stop exit=0 且端口释放 |
| P7-2a/P7-2b 恢复 | PASS | restore -BackupPath verify-backup.zip -Force exit=0，restoredFileCount=5，自动生成 pre-restore-20261217-192036.zip；重启后 health=200，账号 A 登录 OK，账号 C 返回 LOGINERROR（备份后新增状态被恢复移除） |
| P7-3a reset 保护 | PASS | 未带 -Force 的 reset 被阻断，exit=2，stdout JSON 含 exitCode=2 与必须显式提供 -Force 的提示 |
| P7-3b reset 执行 | PASS | reset -Force exit=0；数据目录 accounts.json 不再存在；自动生成 pre-reset-20261217-192108.zip |
| P7-3c reset 后启动 | PASS | start exit=0、health=200；原账号 A 登录返回 LOGINERROR；随后 stop exit=0 |
| P7-4 回滚 | PASS | 在 reset 清空后执行 restore -BackupPath verify-backup.zip -Force（以 reset 前备份回滚）exit=0；start exit=0、health=200、账号 A 再次登录 OK；随后最终 stop exit=0 |
| P7-5 自动安全备份 | PASS | backupsDir 实际存在 3 份：pre-restore-20261217-192036.zip、pre-restore-20261217-192136.zip、pre-reset-20261217-192108.zip |

回滚语义说明：当前控制面没有名为 rollback 的单独命令；文档明确将“停止状态下 restore 一份先前备份”定义为回滚路径。本次既验证了普通 restore（移除新增 C），也验证了 reset 清空后用 restore 回滚（A 账号恢复可登录），同时验证原版与副本核心文件未被破坏。

## 4. Lead 实机证据（由 Lead 执行；验证员未亲自操作 UI）

以下内容来自 Lead 的记录与环境侧归档材料，不属于验证员亲自操作的自动化结果，单独列示：

| 项 | 记录摘要 | 本报告核查情况 |
|---|---|---|
| 实机副本 | <SMOKE_GAME_COPY>/game-copy 使用 PR #8 构建；Lead 指向的机库截图原路径 tools/pr8-hangar-clean.png 经恢复并归档为 docs/evidence/hangar-2.63.0.13.webp | 验证员只读确认 <SMOKE_GAME_COPY>/game-copy/win64/aces.exe 存在（138,341,968 字节，SHA-256 C1DF559D...E4D736FA）；归档 WebP 截图独立解码结果见下行 |
| 实机构建日志 | Lead 记录 pr8-build.log 显示 exe 14 ready/0 unavailable、GUI 50 ready/0 unavailable、native 23 ready/0 unavailable，写出 char/aces/gui/game vromfs 及 win64/aces.exe、wto_ws.dll、wto_ws.cfg；包含一行 local_mp_nuke.shell_launch 多变体按 2.63.0.11 优先提示 | 归档文件 docs/evidence/pr8-build.log（31,916 字节，SHA-256 C7075B60...FAD）可读，标记与记录一致；详见第 5 节版本选择提示 |
| 实机登录/机库 | Lead 记录：2026-12-17 18:03 启动本地服（node CLI，data=runtime/data-pr8，port=27015）；18:04 登录界面显示版本 2.63.0.13；本地账号 localtester 成功登录、同意离线声明、选择陆军后进入机库（LocalTester、15,000 SL、500 GE、三号坦克 E 型） | 归档请求日志 docs/evidence/pr8-requests.jsonl 已截断尾部异常关机产生的 NUL，独立复核为 28,163 字节、69 行、0 个 NUL 字节、SHA-256 82a158e1e9c815923ab96a3979ba6ffac377a550b64a3636974a8babd1f37614；含 /_wto/register、auth.gaijinent.com/login.php、char 请求 15 次、mlogin.login（authenticated user 100000001 LocalTester）与 wtmm_static.fetch_game_modes_* 记录，支持本地前端流程确曾到达匹配/模式查询阶段。docs/manual-smoke-2.63.0.13.md 已同步更新（5,245 字节，SHA-256 2A75386B2CB9BD83A28CC5860FA2177E43D1DEB188C2368AFEF20BAECFCD087D） |
| 实机截图可复核性 | Lead 恢复并更新了归档截图：docs/evidence/hangar-2.63.0.13.webp（554,574 字节，RIFF/WEBP 文件头 52-49-46-46-46-76-08-00-57-45-42-50 56-50-38-58，SHA-256 2431FA5085D172E78EEF4B41E440C016C0424B8942F0FE984BBEC0074ADBAB33）与 docs/evidence/login-2.63.0.13.png（5,953,067 字节，PNG 文件头 89-50-4E-47-0D-0A-1A-0A，SHA-256 806E6EEDF3A385935C647FC17E00355F5F005D424DA32E97EDA963D13F1D8F9D） | **验证员独立读取并实际解码两张截图，均显示 2560×1440 完整图像，复核通过。** 机库 WebP 画面可见：右上角“游戏版本 2.63.0.13”、顶部昵称 LocalTester、15,000 银狮、500 金鹰、德军科技树“三号坦克 E 型”、顶部模式“陆战·街机娱乐（1.0 权重）”，与 Lead 操作记录一致；登录 PNG 画面可见 War Thunder 登录面板与左侧“游戏版本 2.63.0.13”，密码框为空且尚无已登录角色。截图属于 Lead 实机操作产物，验证员未亲自操作游戏 UI，仅独立完成字节/哈希/解码/画面内容核对 |
| 当前默认服务 | Lead 最终默认服务于 19:18 +08:00 在 port 27015 启动；后消息确认 PID 16368 仅监听 127.0.0.1:27015，要求验证期间不要停止 | 验证前（19:17）与验证结束时（19:22）均见 127.0.0.1:27015/PID 16368 存活；19:22 独立 GET http://127.0.0.1:27015/_wto/health 返回 HTTP 200、{"app":"wto-server","pid":16368} |

## 5. 缺陷、修复回归与非阻断观察

| 编号 | 严重度 | 观察/事实 | 处置与回归 |
|---|---|---|---|
| OBS-1 | 已修复（首轮 P6-1 失败） | 18:09 首轮验证中，受管服务通过 start -Port 53138 启动后，stop -ConfigPath（未传 -Port）已使 PID 43912 退出且 53138 释放，但控制面旧实现在停后检查时使用调用配置默认端口 27015；当时 27015 恰有并行探针，导致 stop 返回 exit=1（PID 已退出，但端口 27015 仍有监听）。这是控制面端口上下文缺陷，不是验证器伪造结果 | environment-scout 修复：stop 状态存在时按 state/server.json 的 port 校验停后端口；Test-WtMaintenanceActive 优先使用受管状态端口；无状态 stop 幂等且不会终止默认端口上的未受管服务。当前脚本 WtPrivate.Operations.ps1 更新时间 19:18:16 已包含修复；本次 19:18–19:22 最终运行 P6-1、P6-1b 均为 PASS（stop exit=0、PID/端口释放），并由 environment-scout 独立回归。docs operations 第 39、114、218 行已记录该修复 |
| OBS-2 | 上游工具缺陷（非阻断） | 官方 PR #8 的 tools/src/wtotools/cli/__init__.py 导入 log_commands，但该目录不存在对应文件；直接运行 wtotools CLI 或 python -m wtotools.cli 报 ImportError；.venv 中 wtotools 可编辑安装还指向旧 upstream/WT-Offline-latest/tools | 验证器绕开 CLI，直接调用官方 wtotools.exepatch 模块和 Node @wto/patcher API；证据与复现写入 tools/verify/README.md、reports/verification-checklist.md。官方本 PR 工具缺陷建议后续修复 |
| OBS-3 | 上游工具误报（非阻断） | 官方 wtotools.gui_check 的 from-import 正则只接受“下一行以逗号开头”的续行，2.63 stock 有 5 处“上一行行尾逗号、下行续名”的原版导入，导致 6 条原始错误：getMpKickCountdown（respawn.nut，stock 定义于 mpStatisticsUtil.nut 且原版 2865 行已调用）、setFlightMenuDefaultButton（flightmenulogic.nut，原版 96 行已调用）、AwardGroupId（debriefingmodal.nut，原版 392/401/412 行已使用）、getCaptureZoneName（respawnbases.nut，原版 61/217/225 行已使用）、getPrizeImageByConfig（userlogviewdata.nut，原版 218 行已使用），以及一条“Quirrel compiler did not confirm bytecode compilation for every modified script”的连带错误 | 验证员直接检查原版 gui.vromfs.bin 对应导入块/使用行，并用 tools/verify/check-wt-exe-gui.py 保留原始官方输出，仅在 from-import 续行解析同时支持两种写法后重跑同一官方重建与 sq.exe 编译流程：37 个改动脚本全部 COMPILED、errors=0，原始错误均落在已知误报集合内。因此判定为官方检查器误报，未发现补丁引入未绑定符号；工具缺陷本身建议反馈上游 |
| OBS-4 | 提示/非阻断 | PR #8 构建 stderr 出现“multiple variants apply for local_mp_nuke.shell_launch; using 2.63.0.11 by version preference”。本次官方构建退出 0、native 23/23 ready、版本记录与实时 checkGameBuild 一致 | 属于上游补丁包含 2.63.0.11 与 2.63.0.13 两个变体时的版本优先选择提示，并非匹配失败。由于 PR #8 尚未合并，后续若重排变体或版本记录需重跑 doctor 与构建核验；当前不影响通过结论 |
| OBS-5 | 备份敏感数据提示 | 备份 zip 未加密，本次解包条目包含 tls/server.key、tls/server.crt、accounts.json（本机口令哈希）、clans.json、tuning/new-profile.jsonc；README/docs 已说明“备份包可能包含本地账号哈希与存档，应视为敏感数据妥善保管”，并说明 zip 未加密 | 属已知限制。建议在 README/运维中进一步醒目标注 zip 内含 TLS 私钥；用户应把备份与运行目录放在受控权限位置，避免公开分发。本次不将此列为功能失败 |
| OBS-6 | 已关闭（Lead 修复，验证员 19:31 独立复核） | 2026-12-17 约 18:12 电脑异常关机曾使首个验证工作根的状态文件与旧验证产物全零损坏；旧归档机库/登录 PNG 与请求日志尾部也曾受损。当前 reports/verify-artifacts/e2e-* 已由异常恢复后 19:18–19:22 的干净 PASS 运行重新生成且可读 | Lead 已恢复并更新实机证据，验证员独立复核：1) docs/evidence/hangar-2.63.0.13.webp 为 554,574 字节、RIFF/WEBP 头、SHA-256 2431FA5085D172E78EEF4B41E440C016C0424B8942F0FE984BBEC0074ADBAB33，read_image 实际解码 2560×1440，画面显示版本 2.63.0.13、LocalTester、15,000 SL、500 GE、三号坦克 E 型与陆战·街机娱乐（1.0 权重），与 Lead 操作记录一致；2) docs/evidence/login-2.63.0.13.png 为 5,953,067 字节、PNG 头、SHA-256 806E6EEDF3A385935C647FC17E00355F5F005D424DA32E97EDA963D13F1D8F9D，read_image 实际解码 2560×1440，显示版本 2.63.0.13 登录面板；3) docs/evidence/pr8-requests.jsonl 为 28,163 字节、69 行、0 NUL、SHA-256 82a158e1e9c815923ab96a3979ba6ffac377a550b64a3636974a8babd1f37614，关键 register/login/char/matching 请求仍可读；4) docs/manual-smoke-2.63.0.13.md 已更新。该证据完整性阻塞项关闭，结论仍 PASS；实机 UI 操作归属 Lead，验证员独立完成文件校验、截图解码与画面内容核对 |
| OBS-7 | 已知限制 | 本次未执行游戏客户端 UI，未完成整场 AI 对战、战后结算、ATGM、核弹等对局内行为验收；控制面自测与验证员的 API/服务链路验证均不替代这些实机玩法验证 | 在结论与第 6 节列为未覆盖项；Lead 已另行报告登录并进入机库的实机成功证据（第 4 节），其范围限于登录/同意声明/选择陆军/进入机库 |
| OBS-8 | 已知限制（文档披露） | 默认 build.copyMode=hardlink 对上游白名单静态资源使用 NTFS 硬链接，若外部程序写入副本内这些静态资源，可能影响原版同 inode 文件；stop 对受管 Node 进程是核对身份后的强制结束而非 Ctrl+C 优雅关闭；PR #8 未合并，后续修订可能改变补丁 | 文档 10.3、README 第 75–83、90 行及本报告建议：保持原版只读、不在副本内原地改写硬链接资源、升级上游后重跑 doctor 与独立验证；维护/构建前先 stop。均不构成本次当前基线功能失败 |

## 6. 文档、许可、交付审查与未覆盖项

### 6.1 文档与许可审查（人工）

| 审查点 | 结论 | 证据 |
|---|---|---|
| 单机离线定位与不夸大 | 通过 | README 第 3、8、90 行明确仅单机离线（玩家+AI），本机自用，不是可对外运营的多人私服；docs §10.3 同样声明不实现多人同步、公网鉴权、远程主机或官方账号登录；调研报告 research/protocol-and-options.md 的结论与此一致（公网多人没有现成实现，当前路线为单机离线） |
| 官方 PR #8 归属与开放状态 | 通过 | README 第 5、15、87、90 行写明 branch feat/war-thunder-2.63、head bb0d4852...、base 755f9844...、来源仓库 https://git.wto-project.net/Jiabailisan/WT-Offline、PR #8 地址，并反复标注“待合并/尚未合并”；未将其表述为官方已合并发布 |
| 许可与第三方声明 | 通过 | README 第 85–90 行与 docs §11 明确 AGPL-3.0-or-later、上游 LICENSE 原文路径、MinHook BSD-2、无 Gaijin 关联/认可声明；交付包保留 upstream/WT-Offline-official/LICENSE 与 native/third_party/minhook/LICENSE.txt。工作区根目录无单独 LICENSE，控制面脚本许可依赖 README 归属说明；不阻断，建议后续分发整包时保留上游 LICENSE 与第三方声明 |
| 未验证项诚实性 | 通过（验证报告前时点） | README 第 20 行在本报告写入前明确写“task-4 独立全链路验证...最终真实结论以 reports/verification.md 为准；在本快照时点，该独立报告尚未写入，本 README 不将其记为通过”；docs §10.2 同样写待执行且未将未完成验证记为通过；环境负责人将在本报告后据实同步 docs §10.2/README。本次验证员未发现其宣称虚假游戏内验收或虚假自动验证通过 |
| 命令与接口文档一致性 | 通过 | README 命令表、docs §3 的 doctor/build/start/stop/status/backup/restore/reset、退出码 0/1/2/3、-ConfigPath/-Port/-Json/-BackupPath/-Force 与实测 wt.ps1 行为一致；本次实测 9 个命令均按记录返回退出码与 JSON 字段；docs §3.1 对 -Port 的说明注明用于 doctor/build/start/status，而脚本实际也接受其他命令的 -Port；验证器为隔离起见对全部受管命令传 -Port，修复后 stop 也无需再传，文档与行为可重现 |
| 构建/运维手册可复现性 | 通过 | README 第 10–28 行状态、临时隔离命令、构建与启停流程、docs §4–§8 的预检项、备份排除 cache/logs、恢复/重置自动备份、zip 路径校验、硬链接/复制模式、故障排查均与脚本源码和本次证据对应；README 第 20 行与 docs §10.2 待环境负责人用本报告结果收尾同步（本报告写出后应更新，以免最终交付仍显示独立验证未完成） |

### 6.2 交付与工作区观察

- **交付物与运行产物分离：** README 第 72、89 行明确 runtime/、<GAME_COPY>、备份包不属于源码交付；本报告所在仓库当前包含 .venv、build/、upstream/.../node_modules、runtime/、tools/agents、legacy-backup 等开发/运行产物，打源码包或交付时应按 README 清单排除运行数据、备份、账号存档、TLS 私钥、游戏副本与依赖缓存，只保留 scripts、config、docs、reports、research、tools/verify 与上游源码/许可（以及必要的构建说明）。本次验证未把游戏本体、vromfs、账号存档或密钥复制进 reports/tools/verify/。
- **默认服务保持运行：** 验证员未停止 Lead 的默认服务 PID 16368（27015）；验证用工作根 <VERIFY_TMP> 已按 Lead 指示清理完毕：清理前确认没有服务进程引用该工作根、55713/55714 均无监听，随后整体删除大副本，清理后确认默认 PID 16368 在 27015 仍存活。证据完整保留在 reports/verify-artifacts/（含 server-logs、server-state 与全部 e2e 输出）。
- **上游工具缺陷建议：** 后续修复 PR #8 的 wtotools CLI 缺失 log_commands 与 gui_check from-import 续行解析，提升第三方复现体验；本次验证使用模块 API + 已记录误报白名单完成独立复核。

### 6.3 明确未覆盖项

| 未覆盖项 | 原因/边界 |
|---|---|
| 验证员亲自操作游戏 UI | 本次 task-4 范围为独立自动验证与控制面/服务 API 审查，未由验证员启动或操作 aces.exe；UI 登录与机库证据由 Lead 提供，见第 4 节 |
| 完整 AI 对局、出生/重生、结算、研发变化落盘、回放等游戏内流程 | 仅确认补丁命中、GUI 编译、native 23/23 配置与本地服务 API；未在游戏内打完整场或验收战后经济 |
| ATGM 发射、核弹判胜、地面 AI、伤害通知、计分击杀等各 LocalMP native 模块实机行为 | 已验证全部 native 站点命中与版本记录一致，但未在客户端内逐模块触发验证；适配证据见 compat/evidence 与上游 PR |
| 公网/局域网多人同步、公网鉴权、反作弊重构 | 上游与调研明确不在本项目范围；本机服务仅回环监听，单机离线定位；research/protocol-and-options.md 已评估不具现成公网多人实现 |
| 新版本或其他客户端构建兼容性 | 本次只在 E:/WarThunder 2.63.0.13 与 PR #8 的 2.63.0.11/0.13 补丁集核验；版本记录之外的新客户端构建及后续 PR 修订需重跑 doctor/build/独立验证 |
| 备份 zip 加密与权限隔离 | 当前实现未加密且包含 TLS 私钥等敏感文件，文档已警告；本次仅验证功能正确与条目内容，未评估加密/访问控制增强 |

## 7. 最终交付判定与建议

**task-4 判定：PASS。**

- 独立自动验证：44/44 项通过，exitCode=0；主证据为 reports/verify-artifacts/e2e-summary.json（生成于 2026-12-17T19:22:05+08:00）。
- 自动验证覆盖：官方 PR #8 上游锁、2.63.0.13 版本与核心哈希、EXE/GUI/native 全量命中、2.63.0.13 版本记录一致、官方 doctor 就绪、隔离真实 build 与产物完整性、随机覆盖端口 55714 仅回环监听、两次 health PID 对齐、幂等 start/stop、注册成功/校验/重复、登录成功/失败、accounts.json 哈希持久化、tuning 覆盖生效与非法值拦截、非法端口配置、停止后释放、重启持久化、备份 zip manifest/条目、恢复移除新增 C 且保留 A、reset 保护与执行、reset 后 startup 与旧账号消失、reset 后 restore 回滚 A 恢复登录、自动安全备份与最终清理，以及全程原版四核心哈希不变。
- 实机登录/机库证据由 Lead 单独提供与执行，验证员未亲自操作 UI；Lead 已恢复归档证据，验证员独立校验并解码机库 WebP 与登录 PNG（均 2560×1440，与原版版本/账号/机库内容记录一致），请求日志 28,163 字节/69 行/0 NUL/哈希匹配，OBS-6 已关闭。完整对战/结算/ATGM/核弹未实机验收。
- 建议在交付前由环境负责人将本报告结论同步写入 docs §10.2 与 README 第 20 行（README/docs 当前 19:20–19:21 快照仍标注独立报告待写入）；保留 PR #8 尚未合并的说明，并在 PR 更新/合并后重新运行 doctor 与 tools/verify/verify-deployment.ps1。
- 验证员建议保留当前默认服务 PID 16368（27015）不动；隔离验证工作根 <VERIFY_TMP> 已于 19:34 按 Lead 指示清理（无遗留进程、55713/55714 无监听、默认服务仍在），不占用 E 盘空间。完整证据与原始 JSON 位于 reports/verify-artifacts/，验证脚本与用法见 tools/verify/README.md。

## 8. 证据文件索引

| 文件/路径 | 内容 |
|---|---|
| reports/verify-artifacts/e2e-summary.json | 44 项检查逐条结果、原版前后哈希、隔离端口、备份 zip 哈希与条目、最终 exitCode=0 |
| reports/verify-artifacts/e2e-transcript.log | 自动验证流程高层时间线（含工作根、异常恢复后运行） |
| reports/verify-artifacts/e2e-*.stdout.txt / e2e-*.stderr.txt | 各阶段 doctor/build/start/status/stop/backup/restore/reset/负例的真实 stdout/stderr |
| reports/verify-artifacts/e2e-patchset.json、e2e-exe-gui.json | Node 官方 checkGameBuild 与 Python 独立 EXE/GUI 复核明细（含原始 GUI 6 条误报与修正后 0 错误） |
| reports/verify-artifacts/e2e-tuning-valid.json、e2e-tuning-invalid.stderr.txt | tuning 覆盖通过结果与非法字段拦截错误 |
| reports/verify-artifacts/server-logs/、server-state/ | 隔离验证运行的服务/构建日志副本与 build.json 状态 |
| reports/verification-checklist.md | 独立验证清单与通过标准（含 PRE-1..9 预检发现） |
| tools/verify/verify-deployment.ps1、check-patchset.mjs、check-wt-exe-gui.py、read-tuning.mjs、README.md | 可复现的独立验证脚本与说明 |
| docs/evidence/pr8-build.log、docs/evidence/pr8-requests.jsonl、docs/manual-smoke-2.63.0.13.md | 归档的 Lead 实机构建日志（可读）、实机请求日志（已截断尾部 NUL：28,163 字节、69 行、0 NUL、SHA-256 C8A8D4F5...87929）与更新后的实机冒烟记录（5,245 字节，SHA-256 2A75386B...D087D） |
| docs/evidence/hangar-2.63.0.13.webp、docs/evidence/login-2.63.0.13.png | Lead 实机截图的有效归档：机库 WebP 554,574 字节、SHA-256 2431FA50...DABAB33、2560×1440 可解码；登录 PNG 5,953,067 字节、SHA-256 806E6EED...D1D8F9D、2560×1440 可解码；旧全零文件不再作为证据引用 |
| research/protocol-and-options.md | 前置调研报告：公开私服/离线服务端对比、公网多人可行性、推荐单机路线与最小交付边界 |
