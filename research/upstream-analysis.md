# WTOffline 上游源码与可运行边界分析

> 审计日期：2026-12-17（UTC+8）  
> 审计对象：`scr0-0ge/WT-Offline` 固定提交 `f86ab99c171b180fc3530fdf0b0d5172dccfc7c2`  
> 分析方式：只读阅读源码、GitHub API、固定提交临时克隆；未运行安装、构建、启动器或游戏，未改上游源码，未提交 Git。

## 0. 审计对象与版本谱系

| 项目 | 结论 | 证据 |
|---|---|---|
| 本地路径 | `upstream/WT-Offline`（工作树副本，无 `.git`）；对照副本为 `C:/Users/<USER>/AppData/Local/Temp/wt-offline-clone` | 当前工作区与对照副本的 README、package.json、server.ts、port-listener.ts 哈希一致 |
| 对象仓库 | `scr0-0ge/WT-Offline`，是 fork；默认分支 `main` | GitHub API（2026-12-17 查询） |
| 固定提交 | `f86ab99…`，2026-12-05T10:36:50Z，提交信息 `feat(mods): compose shared tech tree insertions` | 临时克隆 `git log` 与 GitHub API |
| 父源 | `10086-chinesemove/WT-Offline`；其 HEAD 当时为 `1c24adbd835d213ae922f7461dadf9d420874ca4`（2026-12-01T14:37:07Z） | GitHub API commits |
| 与父源关系 | GitHub compare：`status=ahead`，`ahead_by=114`、`behind_by=0`、`merge_base=1c24adbd…` | `GET /repos/scr0-0ge/WT-Offline/compare/1c24adbd…f86ab99…` |
| 新增提交跨度 | 2026-12-01T23:15:37Z 至 2026-12-05T10:36:50Z，共 114 个提交；按提交 scope 计：launcher 34、ground-ai 19、battle 14、mods 13、patcher 6、native 4、repo 4，其余为 release/docs/补丁记录/档案/服务等 | GitHub API commits 列表 |
| 源树 | 固定提交工作树（排除 `.git`）共 1040 个文件；工作区后出现的 `node_modules/`、`build/` 属生成物，不计入源树审计 | 文件清点 |
| 许可 | AGPL-3.0-or-later；MinHook 为 BSD-2-Clause | README.md:256-266；package.json:5；native/third_party/minhook/LICENSE.txt |

**关键提醒：** 本次分析针对的是比父源超前 114 个提交的 fork，而不是父源的 12 月 1 日快照。`main` 自述的合作开发、模组系统、默认完整模式陆战 AI、便携更新、R2 发版等均为 fork 新增内容；正式交付应固定到 `f86ab99…` 并保留来源与许可说明，不能把 fork 内容误称为父源原有功能。

## 1. 它是什么：单机离线，不是多人私服

| 问题 | 结论 | 证据 |
|---|---|---|
| 项目定位 | 《战争雷霆》Windows 客户端的**单人离线**项目；本地 Node.js 服务模拟 Gaijin 线上服务，所有玩家对手/队友为 AI | README.md:9-13、46、104-109、276-278 |
| 是否支持多人 | **不支持**。项目明确不为局域网或任何联机功能开发；好友、组队只保证界面不崩 | README.md:11、46、276-278；最新范围提交 `f932ef096f…` |
| 对局人数上限 | 32 个座位 = 1 名本地玩家 + 最多 31 个 AI；`maxBots = maxPlayers - 1` | apps/server/tuning/battle.jsonc:8-13；battle-matchmaker.ts:225-228 |
| 仓库内容 | 只含源码、补丁定义、脚本、文档、图标/截图；不分发游戏本体或 `aces.exe`/游戏数据包 | README.md:13；.gitignore:1-13；文件清点 |
| 运行形态 | 本地服务器与客户端同机运行，客户端副本由原版文件+补丁生成；服务器从副本读真实游戏数据，不从网上下载规则库 | README.md:50-65、76-84；packages/patcher/src/build-game-copy.ts:1-9；server.ts:104-182 |

### 1.1 分层结构（不是纯 mock）

| 层 | 做了什么 | 性质 |
|---|---|---|
| 协议/传输层 | 单端口按首字节分流：匹配二进制包、IRC 握手、TLS ClientHello、HTTP；真实解析/回包 yuplay2 登录、CHAR 二进制 BLK、库存签名 JSON、匹配加密包 | 真实逆向实现/本地服务模拟，但不是官方服务端 |
| 规则/存档层 | 本地账号、每个账号独立 `profile.blk`、研发/经济/改装/乘员/联队/战后结算 | 本地规则重实现；存档落盘在本机 |
| 数据层 | 启动时读取 `char.vromfs.bin`、`aces.vromfs.bin`、`gui.vromfs.bin`、`lang.vromfs.bin` 等提取载具、科技树、任务、价格并缓存 | 真实原版数据，不在仓库分发 |
| 客户端改造 | 改写网络地址/配置、给 EXE 打 14 项补丁、给 GUI 脚本打 50 项补丁、注入 `wto_ws.dll` 网络钩子与 LocalMP 原生钩子 | 深度二进制/脚本修改；不是只靠改返回值 |
| 对局 | 客户端进程内以 LocalMP 主机开局；服务器发任务配置并接收客户端上报的实时战斗事实/结算报告 | 混合式；**不存在独立权威战斗服** |

证据：README.md:53-65、70-109；apps/server/src/transport/port-listener.ts:33-83；实际补丁数：`patches/exe/**/patch.jsonc=14`、`patches/gui/**/patch.jsonc=50`、`patches/native/*.jsonc=17`（与 README 仍写的 13/40 不一致，文档计数滞后）。

## 2. 各协议/业务真实度与模拟边界

| 领域 | 真实实现 | 关键信任边界/局限 | 证据 |
|---|---|---|---|
| 单端口与 TLS | 所有服务共用一个 TCP 端口；TLS 连接用启动时生成的 ECDSA P-256 自签名证书（默认 20 年），解密后再分流；HTTP 端点 `/_wto/health` 返回 `{app:'wto-server', pid}` | 证书不校验客户端、未装系统信任库，补丁关了证书检查；HTTP upgrade（WebSocket）只记日志后销毁 socket，与 README 的“含 WebSocket”描述不一致 | port-listener.ts:43-73；tls-certificate.ts:29-64；http-listener.ts:15-33、52-56；patcher/network/redirect-network-config.ts:28-38 |
| 账号/登录 | 真实实现 yuplay2 `POST /login.php`：从表单读 `login/password`，校验本地账号，返回 `status=OK`、`token`、`jwt`、`user_id` 等；密码用 scrypt+每账号随机盐+恒定时间比较，本地账号须显式注册 | **无公网级会话安全**：token/JWT 只发给游戏；char 完全信任 `uidhint` 头；匹配登录只按 `user_id` 找账号；JWT 验签并不用于授权，`userIdFromJwt` 只解 payload；登录/注册无速率限制、密码策略 | login-service.ts:19-74；password.ts:1-16；session-credentials.ts:1-4、20-46；char-service.ts:4-8、47-58；matching-requests.ts:56-75；account-store.ts:49-65 |
| 账号注册/网页 | `/_wto/register` 或启动器“存档”页；注册 POST 接口校验 Host 为 localhost/127.0.0.1 且 Origin 匹配（若带 Origin）；限制 JSON 与 8 KiB | 仅注册 POST 有 Host/Origin 限制；本地账号只是本地文件，不是 Gaijin 账号，不可登录官服 | registration-service.ts:5-74；README.md:190 |
| 网络重定向 | 构建把 Gaijin URL 写成 `http://127.0.0.1:端口/<原host>/path`；`wto_ws.dll` 把非数字主机解析到 127.0.0.2，再在 connect/sendto 等钩子把标记地址及所有非环回 IPv4 改到 `127.0.0.1:端口`；外部 IPv6 被拒绝 | 目标地址硬编码本机环回；端口来自 `wto_ws.cfg`；不是可配置的远端服务器客户端 | resolver_hooks.c:1-41；redirect_rules.c:24-60；connection_hooks.c:35-100；network-hook.ts:16-27 |
| 服务器监听 | 单进程 Node.js，所有模块挂在同一个 Router；严格只监听 `127.0.0.1` | CLI 与守护都写死环回；没有账号/租户隔离、连接限流、会话过期管理、数据库或并发进程锁 | server.ts:234-291、329-333；server.ts:85；cli.ts:41-58 |
| 匹配 | 真实匹配二进制协议：首字节识别；`mlogin.login` 用本地固定 RSA 私钥解开会话密钥，后续用 AES-128-CBC 包络；实现 `wtmm_static.*`、`match.enqueue` 等 RPC；服务器根据玩家队列生成一侧完整任务，通知客户端 LocalMP 开局 | 只匹配到 AI；`mlogin.login` 用客户端提交的 `user_id` 绑定本地账号，不验证 JWT 签名与账号的真实绑定；`battle-session-store` 仅内存，重启丢失 | matching-service.ts:1-58、85-149；matching-requests.ts:44-75；session-key.ts:12-14、38-51；encrypted-envelope.ts:1-12；battle-queue-requests.ts:83-143；battle-session-store.ts:47-100 |
| CHAR/档案/规则 | 真实处理 `cln_*` / `ano_*` 动作的二进制 BLK 请求；按账号读取存档，执行研发、购买、改装、乘员、贴花、道具、联队、战斗结算等并写盘；已有大量业务模块 | 用小写 `uidhint` 直接取账号（不验 token）；未注册 action 返回 200+空 BLK，注释称是为了让客户端继续跑；跨站/伪造头即可在公开部署中冒充他人 | char-service.ts:1-13、35-58；action-table.ts:105-114；char-action.ts:5-20；README.md:32-48、70-74 |
| 库存/商店 | 真实库存签名 HTTP JSON（自签 RSA-SHA256 的 `chardContentSign`）；游戏内 `item_info.php`、`item_purchase.php`、`redeem_code.php` 与内置网页商店/交易所；GJN、金鹰、银狮只是本地存档数值；支持 `gjn` 和离线“直接获取”（`free`/无 pay 参数） | **没有真实支付**：默认支付按钮即“直接获取/Direct Claim”，不收钱、不接支付网关；交易所是“卖给系统”的本地模拟，非玩家间撮合；网页 API 的写操作只信 `body.userId`，不验证登录会话、Origin 或 CSRF；库存 `uidhint` 同样可伪造 | README.md:39、76-84、138-156；store-service.ts:16-45；yuplay-store-api.ts:1-19、76-122；store-web-api.ts:80-105；store-purchase.ts:59-66；apps/server/tuning/store.jsonc:4-6；marketplace-service.ts:109-158；tuning/marketplace.jsonc:1-8；inventory-service.ts:109-115 |
| 对局 | 服务器只生成任务/阵容/规则与通知，并结算收益；真正出生、载具控制、AI、击杀归属、占点、核弹、计分、伤害反馈由客户端 LocalMP 和 `wto_ws.dll` 原生模块处理；大厅上限为 1 人+AI；默认使用 fork 实验性陆战 AI（`full` 模式，可切 `stock`） | 战斗模拟不是独立服务端；服务器接收 `wto_battle.fact` 实时事实和 `cln_wto_finish_battle` 报告后结算，出站仅验证 session 属于该用户，**不独立校验战斗事实真实性**；客户端 ABI/偏移绑定游戏版本 | README.md:102-109、48；native/wto-net/src/local_mp_core.c:134-151；battle-actions.ts:59-89；battle-settlement.ts:62-75；battle-live-requests.ts:30-59；battle.jsonc:8-50 |
| 聊天/联队/社交 | 有本地 IRC 服务入口；联队为本地 `clans.json`、预置联队/NPC 成员和本地赛季/研发规则；好友、组队、战令、成就进度、排行榜等未实现 | 社交 UI 只维持不报错；联队不构成跨机社交；README 明示范围 | README.md:41-46；port-listener.ts:41、59、67；clans/，clan-store.ts；marketplace 等 |
| 未适配请求 | Router 未知路径 404；Match/CHAR/库存的未知请求常回“成功空数据”，不返回错误 | 这是本地推进客户端探测的兼容策略；对公网私服反而会掩盖协议缺口和异常，必须改成显式错误/审计 | router.ts:19-29；char-service.ts:10-13；matching-service.ts:9-12；inventory-service.ts:51-52 |

**结论：** 它比“客户端补丁/纯 mock”强得多：账号、登录格式、匹配加密、CHAR BLK、库存签名、存档与结算均有真实代码，确实能撑起单机玩法；但**网络层、认证层、战斗权威层和真实交易层都不具备私服安全/联机语义**。

## 3. 运行依赖与本机游戏版本要求

| 类别 | 要求 | 证据 |
|---|---|---|
| 平台 | Windows x64；目标是 Steam 版客户端，未列入核对记录的版本不保证正确 | README.md:19-24、162-168；scripts/build-windows-installer.ts:127 |
| 运行 Node | Node.js **24 或更高**（root `engines.node >=24`；server 直接运行 `.ts` 源码，依赖 Node 24 类型剥离） | package.json:14-16；README.md:164-168；apps/server/src/cli.ts:1-7 |
| 原生编译 | Visual Studio 或 Build Tools，含 x64 C++ 工具（`build.ps1` 找 vswhere 后调 `vcvars64.bat`/`cl`，静态 `/MT`，从本地 C 源码+MinHook 编译 `wto_ws.dll`） | native/wto-net/build.ps1:1-35；scripts/build-windows-installer.ts:53-59 |
| Python 工具 | Python ≥3.12；`wtotools` 依赖 `pefile>=2024.8.26`、`capstone>=5.0`、`keystone-engine>=0.9.2`、`zstandard>=0.22`；仅补丁检查/版本适配需要；GUI 编译核对还需要未随仓库分发的 Quirrel `sq.exe` | tools/pyproject.toml:5-18；README.md:165-168、220-230 |
| Node 依赖 | 根 devDependencies：`@types/node ^24.19.2`、`electron-builder 26.15.3`、`typescript 5.9`；启动器含 Electron `^43.2.0`（package-lock 实际锁到 `43.8.13`）、React 19、Vite 7、electron-vite 5、zod、fflate、marked、i18next 等；server 运行时只依赖工作区包和 Node 内建 | package.json:17-21；apps/launcher/package.json:15-34；package-lock.json:2937-2954、3204-3210 等 |
| 游戏本体 | 仓库不含任何游戏文件；必须自备可用的原版 Windows x64 安装，补丁构建时读取其 `char.vromfs.bin`、`aces.vromfs.bin`、`gui.vromfs.bin`、`win64/aces.exe` 等 | README.md:13、168；scripts/build-game-copy.ts:1-20；apps/server/src/game-data/game-files.ts:9-17 |

### 3.1 已核对游戏版本

| 游戏版本 | 证据 | 说明 |
|---|---|---|
| `2.61.0.37` | patches/versions/2.61.0.37.jsonc:3 | 最早核对记录 |
| `2.61.0.43` | patches/versions/2.61.0.43.jsonc:3 | 已核对 |
| `2.61.0.55` | patches/versions/2.61.0.55.jsonc:3 | 已核对 |
| `2.61.0.58` | patches/versions/2.61.0.58.jsonc:3 | 已核对；版本记录由 `scripts/record-game-version.ts` 生成 |
| `2.61.0.64` | patches/versions/2.61.0.64.jsonc:3-5（EXE SHA-256 `f6252e…2455`、GUI SHA-256 `c3d2d4…58e5`） | fork 提交 `ebc36aef99…` 新增；提交说明只证明补丁可应用、GUI 可编译、副本可构建、本地服健康，未给出我方实机验收 |

⚠️ README.md:24 声称每条核对记录都已在游戏中验证，但 fork 多个提交明确写 `In-game acceptance pending` / `Pending in-game acceptance`。因此上表应理解为“自动检查/构建记录存在”，不能替代我们自己的实机端到端验收。

另外，最新 `v0.1.5` 发版说明列出的验证版本仍是 .37/.43/.55/.58（.60 仅静态与构建核对），当前树随后加入了 .64 记录；部署验收应在实际机器上确认客户端 SHA 与版本。

## 4. Windows 启动、构建与打包命令

以下均来自 README/package/workflow，**本次审计未执行**。默认需要联网下载 npm 包及 Electron runtime。

| 阶段 | 命令（PowerShell，仓库根目录） | 证据 |
|---|---|---|
| 安装依赖 | `npm install` | README.md:174-176；package.json:17-21 |
| 编译网络钩子 DLL | `powershell -NoProfile -File .\native\wto-net\build.ps1`（或加 `-ExecutionPolicy Bypass`）；默认输出 `build/native/wto_ws.dll` | native/wto-net/build.ps1:4-9、30-35；README.md:176 |
| 下载 Electron runtime | `node node_modules/electron/install.js` | README.md:177；.github/workflows/launcher-release.yml:49-50 |
| 开发运行启动器 | `npm run dev --workspace "@wto/launcher"` | README.md:178；apps/launcher/package.json:10 |
| 从原版生成可运行副本 | `node scripts/build-game-copy.ts --game "<原版目录>" --out "<副本目录>" --data "<数据目录>" --port 27015` | README.md:183-187；scripts/build-game-copy.ts:4-20、48-50 |
| 启动本地服务器 | `node apps/server/src/cli.ts --game "<副本目录>" --data "<数据目录>" --port 27015`（两命令端口与数据目录一致） | README.md:186-190；apps/server/src/cli.ts:24-59 |
| 健康检查 | `GET http://127.0.0.1:27015/_wto/health`，期望 JSON `{"app":"wto-server","pid":<pid>}` | http-listener.ts:15-16、29-33；launcher local-server.ts:11-33 |
| 类型检查/构建 | `npm run typecheck`；`npm run typecheck --workspace "@wto/launcher"`；`npm run build --workspace "@wto/launcher"` | README.md:212-218；package.json:11-13；apps/launcher/package.json:11-13 |
| Windows 打包（安装器+便携 zip） | `npm --workspace "@wto/launcher" run package:win`；内部先 `npm run build`，再 `node ../../scripts/build-windows-installer.ts` | apps/launcher/package.json:12；scripts/build-windows-installer.ts:137-177、203-225；.github/workflows/launcher-release.yml:71-72 |
| 发布/适配包（可选） | 适配包：`node scripts/build-patch-pack.ts --version <YYYY.MM.DD[.N]> --out <目录>`（需 `PATCH_SIGNING_KEY`）；启动器发布：CI 用 `node scripts/sign-launcher-release.ts` 签名产物清单 | scripts/build-patch-pack.ts:1-18、46-105；scripts/sign-launcher-release.ts:14-60；.github/workflows/*.yml |
| 调参/存档工具（可选） | `node apps/server/src/save-cli.ts --game "<副本>" --data "<数据>" --player <登录名> --silver 1000000`；`node apps/server/src/asset-pack-cli.ts --data "<数据>"`（后者会联网抓公开图片） | README.md:202-210；asset-pack-cli.ts:1-51 |

**打包细节/限制：**

- `package:win` 生成 NSIS 安装器与便携 ZIP；构建脚本把 `win.signExecutable` 设为 `false`，仓库/发布工作流中未见 Authenticode 证书或签名步骤，工作流只用 `PATCH_SIGNING_KEY` 给发布清单/适配包做 Ed25519 签名。可理解为“清单签名+自更新校验”，不能当作 Windows 可执行文件的代码签名。
- 启动器普通启动路径在源码中已接线：`runOrdinaryLaunch` 用 Electron `utilityProcess.fork` 起本地服务，再 `runGameProcess` 拉起副本游戏并监控健康；README 状态表仍写“从启动器启动服务器和游戏仍在开发”，属文档滞后。开发模式 (`settings.developerMode`) 会走 `tools/lab/Start-LabTest.ps1` 的外部实验室封装，当前提交未包含 `tools/lab`，因此普通/打包启动路径的源码完整，但仍需实机验收。（ordinary-launch.ts:45-79；launch-controller.ts:155-177；lab-handoff.ts:31-58、83-96）
- 实际非 ASCII 工作路径（如 `<REPO_ROOT>`）已在本会话引发 Git 配置锁失败；部署脚本和文档应优先使用纯 ASCII 路径。

### 4.1 联网与外部依赖

| 场景 | 是否联网 | 证据/影响 |
|---|---|---|
| `npm install` / `npm ci` | 是，默认访问 registry.npmjs.org | package-lock 的 `resolved` 均指向 registry.npmjs.org（仅 8 个工作区条目是本仓相对路径） |
| Electron runtime | 是，`node node_modules/electron/install.js` 下载 Electron；属于官方 npm 包流程 | README.md:177；workflow:49-50；package-lock:2937-2954 |
| 核心本地服/战斗 | 设计上不依赖外网；服务器只监听环回，数据从本机游戏副本提取 | server.ts:329-333；README.md:70-74 |
| 启动器更新/适配包 | 会访问 `https://dl.wto-project.net`，失败后回退 GitHub；HTTPS 资产、大小限制、Ed25519 清单签名、SHA-256 校验后才安装 | packages/patcher/tuning/release-channels.jsonc:1-18；release-feed.ts:76-130；release-assets.ts:1-63；app-update.ts:88-112、165-198 |
| 可选美术素材 | 启动器背景壁纸、`asset-pack-cli` 下载公开的 Gaijin 静态图片；不下载游戏本体 | official-wallpapers.ts:11-18、146-149；asset-pack-cli.ts:37、51；web-ui/web/official-store-media.json:2 |
| 站点可用性（审计时实测） | `https://wto-project.net/` 返回 522；`https://dl.wto-project.net/` 与 `/releases` 返回 200（JSON）；GitHub 仓库 API 当时返回 403 且响应头为 `rate limit exceeded`（Remaining=0），不等同于仓库下线 | `curl -I/GET` 审计日观测；发布源主地址可用是当前实测，不能保证长期 |

## 5. fork 相对父源多出的内容（114 个提交）

| 方向 | 新增/变化 | 关键提交与本地证据 |
|---|---|---|
| 启动器从 0.1.0 到 0.1.5 | 客户端诊断与日志 ZIP、便携版签名原地更新、客户端来源标记与安全移除/还原、增量复制/UHQ 残缺包拦截、自动探测贴花缓存、Mods 页、Bot 参数页、更新源切换、Markdown 发版说明、单列替换多客户端等 | 34 个 launcher scope 提交；apps/launcher/package.json:4；.github/release-notes/v0.1.1–v0.1.5.md；app-update/、portable-update.ts、client-marker.ts、ModsPage.tsx、BotTuningPanel.tsx |
| 实验性陆战 AI（默认 full） | 28 个 `game-ai/ground/*.das` 模块、`tuning/ground-ai.jsonc`、原生/打包接线；默认从 stock 改为 full；含指挥/感知/开火门/车体状态机/掩体装填/双弹种/寻路等；可切回 `stock` | 19 个 ground-ai scope 提交；`0af4183cb1…` 合并；apps/server/tuning/ground-ai.jsonc；README v0.1.4 发版说明；launcher Bot 参数页；native/wto-net/src/local_mp_ground_ai.c；battle-matchmaker.ts:179-181、193 |
| 模组系统（试验 API） | `packages/mods`、`mod-dev-docs/` 双语手册、官方选图模板、服务端 JS/TS 动态 import 运行时、CHAR/Matching 包装与 HTTP 路由、隔离 mod 存储、声明式 BLK/CSV 补丁与共享科技树插入 | 13 个 mods scope 提交；packages/mods/src/manifest.ts；apps/server/src/mods/server-mod-runtime.ts:1-111；server-mod-runtime.ts:118-176；mod-storage.ts:1-24；mod-dev-docs/zh-CN/06-server-scripting-api.md:1-13 |
| 兼容与补丁 | 新增 2.61.0.64 记录、游戏版本变体、更多 native/exe/GUI 补丁；当前实际 14 EXE / 50 GUI / 17 native 定义 | patches/versions/2.61.0.64.jsonc；`ebc36aef99…`；README 的 13/40 已过时 |
| 战斗/档案/联队修复 | 核战冲突与空战 ARC 修复、备用载具、伤害反馈、空战基地分、改装件 RESEARCHED、教程完成与奖励、载具外观/挂载持久化、修改件超过 65535 分块、联队赛季与 2 万研发上限、商店默认“直接获取”文案等 | 14 个 battle scope 及其他 fix 提交；battle-actions、battle-matchmaker、battle-spares、clan-season、profile-modifications 等；`12a573a333…` 的 store tuning 变更 |
| 发布/分发基础设施 | 适配包签名+发布、启动器签名+自动更新、R2 兼容发布页与 S3 SigV4 上载脚本、`primary_source=dl.wto-project.net` + GitHub fallback | 4 个 repo scope + release 提交；scripts/publish-r2-releases.ts:1-24、308-370；release-channels.jsonc；.github/workflows/*.yml |
| 范围声明 | 明确写入“不制作包括局域网联机在内的任何联机功能” | README.md:11、46；`f932ef096f…` 仅改 README |

**fork 风险评估：** 114 个提交没有经由父源合并审查记录；其中包含实验性模组运行时、实验性陆战 AI、自更新与大量 native 钩子，复杂度显著高于父源。未见恶意外传迹象，但其可信度只能靠固定 commit、哈希、审阅与隔离验证保证。

## 6. 第三方二进制、脚本、密钥与可疑行为审计

| 检查项 | 结果 | 证据 |
|---|---|---|
| 是否藏有预编译二进制/安装包 | **未发现** `.exe/.dll/.zip/.msi/.node/.wasm/.dat/.bin` 等；固定提交源树只发现图标/截图位图与 3 个 PEM。`native/third_party/minhook` 只有 BSD-2 许可的 C 源码/头文件，无预编译 lib | 全树扩展名/大小清点；native/third_party/minhook；.gitattributes 无 LFS |
| npm 安装脚本 | `package-lock` 为 lockfileVersion 3，457 个 packages 条目；仅 4 条标 `hasInstallScript`：`electron-winstaller@5.4.0`、`esbuild@0.25.12`、`vite 内嵌 esbuild@0.28.2`、可选 macOS `fsevents@2.3.3`；所有 `resolved` 都来自 registry.npmjs.org（工作区包除外）；root/其他包无自定义 postinstall | package-lock.json:3、2937-2954、3050-3055、3204-3210、3404-3412、5983-5988；各 package.json scripts |
| 手动下载 Electron | `node node_modules/electron/install.js` 是 Electron 官方包入口，但仍是“安装期执行下载的二进制”的供应链风险；应锁定依赖、校验 lockfile、在受控环境安装 | README.md:177；workflow:49-50；package-lock:2937-2954 |
| 原生构建脚本 | `build.ps1` 只调用本机 vswhere/vcvars64.bat/cl 编译本地 C 源码，无下载、无混淆、无注册表/计划任务 | native/wto-net/build.ps1:1-35 |
| 自定义 PowerShell/进程调用 | 自定义源码中仅见：构建安装器时编译 native DLL + `Compress-Archive`；便携更新启动/重启 `powershell.exe Start-Process`；开发实验室启动；`git status/ls-files`；均无明显 base64/远程下载/隐藏持久化代码 | 自定义源码扫描（排除 node_modules/docs）：scripts/build-windows-installer.ts:56-59、217-220；portable-update.ts:10-20、133、295-316；lab-handoff.ts:92-96；build-patch-pack.ts:127-129 |
| 运行期自更新 | 使用 HTTPS、重定向校验、大小上限；更新清单与签名清单用 Ed25519 验证；资产校验 SHA-256 后才传给安装器；便携更新跑 PowerShell Start-Process 并退出 | release-feed.ts:76-130；release-assets.ts:15-63；app-update.ts:88-112、165-198、209-236；installer-integrity.ts:5-24 |
| 发布密钥 | 发布私钥 `PATCH_SIGNING_KEY` 只在环境变量/GitHub secret 使用，**不在仓库**；提交的 `packages/patcher/keys/patch-pack-signing.pub.pem` 是公钥；脚本禁止把新私钥写进仓库 | signature.ts:1-8、15、31-45；generate-patch-signing-key.ts:7-12、32-50；build-patch-pack.ts:60-64；sign-launcher-release.ts:19-32 |
| 仓库内两把私钥 | `local-matching-server.key.pem` 是匹配协议固定本地 RSA 密钥（注释明确“本地两端同机，不保护秘密”）；`local-inventory-content.key.pem` 是本地库存响应签名密钥，配套替换客户端公钥。它们不是发布签名密钥，但也可看出这是本地信任模型 | session-key.ts:12-14、26-29；content-signature.ts:1-16、28-42；inventory/content-sign/local-inventory-content.key.pem |
| R2 发布脚本 | `publish-r2-releases.ts` 读取 `R2_ENDPOINT/R2_BUCKET/R2_ACCESS_KEY_ID/R2_SECRET_ACCESS_KEY` 或 gitignored `.env.r2.local`；仅在 `--upload` 时用 SigV4 上传已验证发布物。具备高权限，审计中未运行；无凭证被提交 | publish-r2-releases.ts:1-24、88-149、308-370、414-442；.gitignore:31-35 |
| 二进制补丁/反作弊相关行为 | 会跳过数据包签名检查、禁用 BattlEye 加载/崩溃上传、阻止拉起官方启动器、加载 DLL 钩住 WIN32 网络与游戏函数。这是项目显式设计，不是隐藏恶意行为，但极易触发 AV/EDR 并造成游戏崩溃/版本失效；只能在隔离副本中使用 | README.md:68-109、111-113；patch 定义列表；connection_hooks.c/resolver_hooks.c/local_mp_*.c |
| 服务器外联/分析追踪 | 复核的自定义 TS 服务端代码未见遥测、上传玩家数据或隐藏下载；网络抓取只见可选 asset-pack CLI 的公开图片下载；启动器网络仅更新/壁纸等已有功能 | 自定义源码 URL/网络调用扫描；apps/server/src/asset-pack-cli.ts:37-51；launcher official-wallpapers.ts:146-149；release-feed.ts:194；release-assets.ts:34 |
| 本地数据/日志 | 数据目录含 `accounts.json`、`saves/`、`clans.json`、`cache/`、`logs/`、`tuning/`、`asset-pack/`；密码只存 scrypt 哈希；但服务器未实现文件系统/数据目录加密或进程锁 | README.md:124-136；account-store.ts:44-74；password.ts:6-16；save-editor.ts 等 |
| 测试/CI | 根脚本只有 `typecheck`；仅见两个发布工作流，无常规安全扫描/测试工作流；有少量 `*.test.ts` 但仓库无 root test script，功能覆盖面不能按“全自动验证”理解 | package.json:11-21；.github/workflows 仅 launcher-release.yml、patch-pack.yml；全树 glob |

### 6.1 安全审查结论（针对单机与公开部署两类）

- **默认单机模型：** 监听 `127.0.0.1`、客户端全部钩到环回、账号/存档在本机、无真实付款；这是代码有意采用的“本机即信任边界”模型，不能把它直接升级成多租户公网服务。
- **一旦暴露到局域网/公网（即使只开 HTTP/商店）：** 至少存在以下高危设计：`uidhint` 可任意指定、token/JWT 解码不验签、匹配 `user_id` 直接绑定、Web API `body.userId` 可任意选账号、写接口无会话/CSRF/Origin 防护、注册与登录无限速、HTTP 明文端口与自签 TLS、未处理 RPC 回成功。攻击者可在已知端口时读取账号列表、篡改他人存档、免费获取物品，甚至伪造战斗结算。**在完成身份重构前，不应将当前服务直接暴露到不可信网络。**
- **更新链：** 清单 Ed25519 + 资产 SHA-256 设计合理，但构建脚本将 `signExecutable` 设为 `false`，仓库与发布工作流未见 Authenticode 签名步骤，且依赖外站与 Electron 下载；若要给玩家分发，应自行掌控发布源/签名密钥/哈希并在部署侧复核产物。

## 7. 改为局域网/公网私服的真正缺口与工程工作量

### 7.1 路线对比（估算为等效熟练工程师工作量的数量级，不是承诺）

| 路线 | 可交付结果 | 必须补齐 | 粗估工作量 | 判断 |
|---|---|---|---|---|
| A. 当前单机离线部署 | 一台 Windows x64 机器上的单人离线游戏、AI 对局、本地存档/economy | 依赖安装、原版客户端副本构建、版本校验、启动/回滚封装（Lead/task-3/4） | 当前已有；封装约 3–5 人日 | **唯一与当前代码能力匹配的近期交付** |
| B. “远端账号/大厅/商店”或单用户远程托管（不含真人同局战斗） | 远程单用户可管理账号/大厅/模拟商店；可以通过 VPN/SSH 本机端口转发把客户端环回钩子接到远端单用户服，不必先改客户端 | 公网场景需可配置监听地址/反向代理、真实 TLS、重做身份/会话/授权/CSRF/限速、数据目录锁定与备份、严格拒绝未适配 RPC；仅 SSH/VPN 单用户可由传输层兜底身份 | 约 3–5 人周（服务端加固与隧道/部署）；若改客户端直连还需另做网络钩子配置与证书信任，约 +2–4 人周 | 可以做“远程单人”，**仍不是真人多人** |
| C. 局域网/局域网联机战斗原型（2 人起同局） | 两台客户端在房间内共同进同一任务、同步实体/伤害/得分/结算、可靠重连 | 上述 A/B 身份与服务化；重构客户端钩子到局域网主机；设计服务器权威或主机权威的房间/状态同步；逆向并补齐 War Thunder 缺失的服务端战斗逻辑；处理 AI 与人类玩家混编、胜负、反作弊、版本差异 | 约 3–6 人月探索性原型（建议 2–4 名资深逆向/网络/后端并行）；稳定可玩版本约 6–12+ 人月 | **高风险、不可按现有代码“改个监听地址”实现** |
| D. 公网私服（多租户、稳定运营、可扩展） | 公共账号、房间匹配、稳定战斗、存档/回滚、监控、反滥用、发布 | C 的全部 + 多租户数据库/会话、匹配与战斗服编排、权威反作弊、分布式/持久化房间、容量与 DDoS/限流、审计、SLA、合法合规与版权审阅、持续游戏版本适配 | 在 C 上再叠加约 6–18+ 人月；整体通常需 **1.5–3+ 人年**，功能对等无上限 | 不是本仓库的合理近期目标；应评估其他多人在研项目或官方方案 |

### 7.2 关键缺口分解

| 缺口 | 现状 | 私服所需改造 | 证据 |
|---|---|---|---|
| 网络可达性 | 服务端硬编码 `127.0.0.1`；客户端钩子把所有外网 IPv4 改回本机环回；端口写入副本与 `wto_ws.cfg` | 服务端可配置绑定/反向代理；客户端需明确“远端地址模式”，或本机代理转发；开启 TLS 证书校验；去除客户端对官服地址的唯一环回假设 | server.ts:284-291、329-333；redirect_rules.c:24-60；resolver_hooks.c:24-41；network-hook.ts:16-27 |
| 认证/身份 | `uidhint` 信任、JWT 不验签/不解绑定、匹配只查 user_id、Web 写接口用 body.userId、无速率限制 | 引入真实会话语料（签名/短期 token+刷新/撤销）、所有入口统一鉴权与账号归属校验；密码策略、登录/注册限流、CSRF/CORS/Origin、防止枚举、审计 | char-service.ts:4-8、47-58；matching-requests.ts:56-75；session-credentials.ts:1-4、36-45；store-web-api.ts:80-105；web-helpers.ts:82-89；registration-service.ts:35-49 |
| 支付/经济 | 本地虚拟币+“Direct Claim”；无订单/支付/退款/对账；市场是系统性模拟 | 若只要单机，可保留；若要真实付费，需全新支付/订单/账务/风控体系，不可用现有 `free` 路径冒充 | store.jsonc:4-6；store-purchase.ts:59-66；marketplace-service.ts:109-131；new-profile.jsonc:1-6 |
| 战斗权威 | 客户端 LocalMP 自行模拟，native 模块决定击杀/占点/核弹/奖励；服务器信任上报事实与结算报告；房间只存在内存 | 要么实现真正的权威战斗服务（状态机/同步/反作弊/重连），要么明确只做“主机权威”P2P/局域网并接受作弊与迁移问题；都需要深度 RE 与协议设计 | README.md:102-109；battle-actions.ts:59-89；battle-settlement.ts:62-75；battle-live-requests.ts:30-59；battle-session-store.ts:47-100；native/local_mp_core.c:134-151 |
| 会话/持久化并发 | `BattleSessionStore` 内存态；账号/存档文件原子写但无跨进程锁；CLI 单进程；数据目录共享 | 持久化房间/会话、数据库、乐观锁/单写者、备份恢复、多用户隔离、灰测迁移；评测多实例 | battle-session-store.ts；account-store.ts；mod-storage.ts；README.md:124-136 |
| 协议完整度 | 未知 RPC 回成功空数据；WebSocket upgrade 不实现；全真/自定义战斗/单人任务/世界大战/战令/成就/排行榜等 README 明列未实现 | 逐服务补齐协议与错误码；联机需要新增房间/成员/同步 RPC；对未知请求显式拒绝并监控 | README.md:46；char-service.ts:10-13；matching-service.ts:9-12；http-listener.ts:52-56 |
| 版本/客户端耦合 | 14 EXE、50 GUI、17 native 定义依赖特征码、RVA/结构偏移；对未记录版本不保证；不是跨平台 | 每次游戏更新做定位/回归/实机验收；测试矩阵、灰度与回滚；公网服需长期跟进 | README.md:24、117-122；patches/versions/*.jsonc；native/local_mp_core.c:1-10、128-170 |
| 模组/插件安全 | fork 直接 `import()` 启用模组的 `.ts/.mjs/.js`，拥有服务进程权限与文件系统访问；API 标注实验性、无兼容承诺 | 私服若开放创意工坊/多人模组，需沙箱/白名单/签名/权限隔离；不要加载未审查模组到公网 | server-mod-runtime.ts:1-7、72-111；mod-dev-docs/zh-CN/06-server-scripting-api.md:3-13；manifest.ts:46-85 |
| 发布与运维 | 自签 TLS、无登录审计/指标、两发布工作流、无常规测试流水线；主站 522 风险 | 生产级证书/代理、指标/告警/备份、依赖锁定与签名、版本发布权限、容量测试、事故回滚 | server.ts:329-333；.github/workflows；release-channels.jsonc |

### 7.3 工程判断

1. **短期可落地目标应缩小为单机离线**：把依赖预检、ASCII 路径、版本核对、构建副本、启停/健康检查、存档备份/重置、中文说明做好（task-3/4），不要在验收承诺里写“局域网/联机/公网私服”。
2. 若业务方坚持“私服”，先区分是“远程单人”还是“真人同局”。前者可用不破坏上游核心的部署/隧道/加固在数周内试点；后者必须另立逆向与战斗同步研发项目，并先核对已有宣称多人的周边项目证据（task-2），不要基于当前 LocalMP 代码给出乐观估计。
3. 任何对外暴露版本必须完成身份重构、绑定限制、TLS/代理、关闭/移除免费浏览器付款入口、禁用未审查模组，并做独立渗透/代码审计。

## 8. 关键文件索引与证据定位

| 主题 | 路径:行号 | 要点 |
|---|---|---|
| 范围/状态/功能/架构 | README.md:9-24、30-48、50-113 | 单机定位、模块功能、LocalMP、EXE/GUI/native 修改、隔离；含过时计数/状态说明 |
| 依赖/启动/构建/检查/目录/许可 | README.md:158-232、232-266 | Windows x64、Node 24、VS、Python 3.12、命令、工具链、AGPL |
| 根依赖/脚本 | package.json:1-22 | workspace、Node >=24、typecheck、Electron builder |
| 启动器元数据 | apps/launcher/package.json:1-36 | name/version 0.1.5、scripts、Electron/React 依赖 |
| 服务器装配/监听 | apps/server/src/server.ts:93-182、234-303、329-337 | 数据初始化、服务注册、环回监听 |
| 单端口分流 | apps/server/src/transport/port-listener.ts:1-83 | 匹配/IRC/TLS/HTTP 分流 |
| TLS 证书 | apps/server/src/transport/tls/tls-certificate.ts:1-70 | 自签 ECDSA P-256、本地生成 |
| 登录/密码/会话 | apps/server/src/login/login-service.ts:19-75；accounts/password.ts:1-16；login/session-credentials.ts:1-57 | yuplay2 格式、scrypt、token/JWT 的本地用途 |
| 匹配登录/加密/队列 | matching/matching-requests.ts:44-75；matching/session-crypto/session-key.ts:1-78；matching/encrypted-envelope.ts:1-53；matching/battle-queue-requests.ts:83-143 | 真实握手、会话密钥、排队与 AI 通知 |
| CHAR/规则与信任 | apps/server/src/char/char-service.ts:1-116；char/actions/action-table.ts:105-205 | uidhint 信任、未处理请求空成功、动作表 |
| 商店/库存/市场 | apps/server/src/store/{store-web-api.ts,yuplay-store-api.ts,store-purchase.ts}；inventory/{inventory-service.ts,marketplace-service.ts}；tuning/store.jsonc、marketplace.jsonc | 虚拟币、free 支付、直接 userId 信任、非玩家市场 |
| 匹配与战斗证明 | apps/server/tuning/battle.jsonc:8-13；battle/battle-matchmaker.ts:137-198、225-299、302-317；char/actions/battle-actions.ts:48-91；battle/battle-settlement.ts:62-75；matching/battle-live-requests.ts:30-59 | 1 人+31 AI、任务池、开局通知、信任结算报告 |
| LocalMP/网络钩子 | native/wto-net/src/{local_mp_core.c,resolver_hooks.c,redirect_rules.c,connection_hooks.c,hook_config.c}；native/wto-net/build.ps1:1-35 | 17 个 native 模块、环回重定向、MSVC 构建 |
| 补丁与客户端构建 | patches/；packages/patcher/src/network/{address-rewrite.ts,redirect-network-config.ts,network-hook.ts}；packages/patcher/src/build-game-copy.ts:1-90；scripts/build-game-copy.ts:1-20 | 地址/证书/EXE/GUI/native 修改；副本输出 |
| 游戏数据读取 | apps/server/src/game-data/game-files.ts:9-62；scripts/record-game-version.ts:1-55 | 读取真实原版包，不写原版；版本核对 |
| 版本记录 | patches/versions/2.61.0.{37,43,55,58,64}.jsonc；.github/release-notes/v0.1.5.md:41-43 | 5 个已记录版本；.64 为 fork 新增 |
| 启动器启动/更新/打包 | apps/launcher/src/main/services/launch/{ordinary-launch.ts,local-server.ts}；app-update/{app-update.ts,portable-update.ts,installer-integrity.ts}；scripts/build-windows-installer.ts；.github/workflows/*.yml | 普通启动、健康检查、自更新校验、打包与发布 |
| fork 新增模组运行时 | apps/server/src/mods/{server-mod-runtime.ts,mod-storage.ts}；packages/mods/src/manifest.ts；mod-dev-docs/zh-CN/06-server-scripting-api.md | 动态 import 任意服务端脚本、hooks、API 0.1-experimental |
| 第三方/许可 | native/third_party/minhook/；LICENSE；tools/pyproject.toml:1-18 | MinHook BSD-2、AGPL、Python 工具依赖 |

## 9. 复现审计的关键命令（只读/无需运行游戏）

```powershell
# 1) 版本与谱系（GitHub API 可用时）
git -C <固定提交克隆> remote -v
git -C <固定提交克隆> log -1 --format='%H %cI %s'
# compare: https://api.github.com/repos/scr0-0ge/WT-Offline/compare/1c24adbd835d213ae922f7461dadf9d420874ca4...f86ab99c171b180fc3530fdf0b0d5172dccfc7c2

# 2) 静态清点（不要对真实游戏执行；这些只读源树）
Get-ChildItem upstream/WT-Offline -Recurse -File | Measure-Object
Get-ChildItem upstream/WT-Offline/patches -Recurse -Filter patch.jsonc | Group-Object { $_.Directory.Parent.Name }
Remove-Item Env:PATCH_SIGNING_KEY -ErrorAction SilentlyContinue  # 切勿在审计中输出或使用生产密钥
```

## 10. 结论摘要（给 Lead）

- **能做什么：** 单机离线《战争雷霆》本地服（协议/数据/规则/存档均是真实实现）+ LocalMP AI 对局 + 本地虚拟经济/商店；不是只改界面。
- **不能做什么：** 不能直接联机；不能当作公网权威战斗服；不能接收真实付款；不能在未重做认证前暴露端口。
- **运行条件：** Windows x64 + Node 24+ + VS C++ x64 Build Tools + 原版 Steam 客户端（优先 2.61.0.37/.43/.55/.58/.64 记录版本）+ Python≥3.12（可选工具）；仓库不含游戏文件。
- **推荐：** 部署验收聚焦单机路线；任何“局域网/私服”需求单独立项评估，先解决身份/网络/权威战斗三个数量级的缺口，不能把 fork 的 114 个提交当作公网生产就绪证据。

---

*本报告只读分析产出；未执行 npm install、electron install、构建、启动器、游戏或任何发布脚本；未修改 upstream；仅新增 research/upstream-analysis.md。*
