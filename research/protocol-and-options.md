# 战争雷霆公开离线服务端调研与协议路线评估

| 项目 | 内容 |
|---|---|
| 对应任务 | 共享任务 task-2：调研战争雷霆私服协议与替代架构（tree tree-5c5aadf903fe78ea） |
| 负责人 | protocol-scout |
| 调研截止日期 | 2026-12-17（Asia/Hong_Kong） |
| 调研方式 | GitHub API、GitHub 搜索页、仓库 Atom 提交源、raw 文件、公开网页检索；公开源码浅克隆到系统临时目录做只读核验 |
| 操作边界 | 未下载或使用任何盗版游戏资源，未联系真实游戏服务器，未启动游戏，未改动上游源码；工作区只写入本报告 |

## 0. 执行摘要

1. **没有发现可直接部署的公网多人《战争雷霆》私服实现。** 现有唯一具备完整可运行链路、公开源码可核验的项目是 **WTOffline**，其定位和实现均是 **Windows x64 Steam 客户端的单机离线模拟**：本地 Node.js 模拟登录、档案、匹配、商店等后端；对局由客户端进程内的 **LocalMP 主机模式** 加 AI 完成，并非远端权威服务器。
2. **推荐本期采用 WTOffline 单机离线路线。** 以主线分叉 [scr0-0ge/WT-Offline](https://github.com/scr0-0ge/WT-Offline) 的提交 [f86ab99c](https://github.com/scr0-0ge/WT-Offline/commit/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2)（2026-12-05T10:36:50Z）为上游基线；本地工作区的 upstream/WT-Offline 与该提交的 README、服务端、匹配、LocalMP 等文件逐一 SHA-256 一致。10086-chinesemove/WT-Offline 可作为 2026-12-01 的历史镜像；lancelot1989jf/WT-Offline 虽在 12 月 7 日有更晚提交，但包含更多实验性模组，适合作为观察分支而非首选基线。
3. **公网多人私服在当前开源基础上不具备可用条件。** 需要同时补齐：远端鉴权、TLS 身份、匹配组房与多用户房间、对局状态同步、权威战斗服务器、反作弊/客户端完整性，以及持续的新版本二进制适配。WTOffline 对这些环节的现状是单机假设（仅回环监听、客户端钩子强制回环、信任 uidhint、一次排队只启动本机 LocalMP、无远端多人战斗协议实现）。这是一项独立的大型逆向工程，不在本期最小交付边界内。
4. **若只做“共享元数据”的准联机 PoC，可从 WTOffline 的 login/char/chat/clans 服务出发，但需要先重构认证与网络入口，且战斗仍是各自本机 AI 对局，并不等同于多人对战。** 本期不建议投入，先把单机闭环和可运维性做扎实。
5. **名称辨析：** 本次检索未发现名为 WTSE 的战争雷霆服务端代码仓库；GitHub 上的 [akitoguc/WTSE](https://github.com/akitoguc/WTSE) 是 Windows Terminal Session Enumeration，与战争雷霆无关；WT Live 上的 WTSE 是 War Thunder Simulator Events 社区活动，依托官方游戏/官方服务器与 CDK 任务组织自定义战斗。[moleium/warre](https://github.com/moleium/warre) 是面向 2.29.0.88 的客户端逆向片段，不是服务器；[WarThunder-localhost-documentation](https://github.com/lucasvmx/WarThunder-localhost-documentation) 只是游戏运行时的 localhost:8111 遥测/聊天/地图读取 API；[Tailgunner](https://github.com/TheDR-lul/Tailgunner) 的 8112 端口 Emulator 只是测试用遥测 mock。以上均不应作为“公网私服”候选。

## 1. 方案对比总表

| 路线 | 实际能力 | 可核验的公开实现 | 真实远端多人对战 | 主要缺口/成本 | 结论 |
|---|---|---|---|---|---|
| A. WTOffline 单机离线服务端 | 本地模拟 Gaijin 登录/档案/商店/匹配/战后结算；进程内 LocalMP + AI 战斗；单账号独立存档 | 有，源码完整；5 个已核对客户端版本；14 个 exe 补丁、50 个 GUI 补丁、17 个 native 模块（按 scr0 f86ab99 工作树统计） | 否 | 依赖本机原版 Windows x64 Steam 客户端；仅适配指定版本；单机假设 | **本期采用** |
| B. 共享元数据网关（准联机 PoC） | 多个已打补丁客户端共用一个 Node 元服务，共享账号/档案/商店/本地聊天，战斗各自本机 AI | 只有 A 的单机基础代码，没有现成公网入口、鉴权网关、多租户并发验证 | 否 | 认证重做、远端 TLS/地址改写、会话/并发、防滥用；玩法上仍不是同场对战 | 远期可选研究，不进入本期 |
| C. 真实公网多人私服 | 远端匹配组房、权威对战服务器、客户端以 peer 身份加入、多人状态同步、机房托管 | 本次检索未发现完整开源实现 | 是 | 需自研专用服务器/远端 LocalMP 主机改造；当前客户端与服务端代码均缺；反作弊/信任与版本成本极高 | **当前不纳入本期**；仅作长期逆向课题 |
| D. WTSE 社区活动 | 社区用 CDK 任务在官方自定义战斗/房间中组织活动，非独立后端 | 无服务端仓库可核验 | 否（运行在官方服务上） | 不涉及私服协议 | 排除出候选 |
| E. warre 逆向资料 | 客户端反编译函数、反作弊片段、启动参数与源码文件名索引 | 有，仅文档/片段；基于 2.29.0.88；最后提交 2024-12-11 | 否 | 与当前 2.61.x 差距大；无服务端、无完整协议规范 | 仅作将来专项逆向参考 |
| F. localhost:8111 遥测/UI mock | 读取运行中客户端的遥测、聊天、地图、任务数据；或模拟这些 HTTP 响应供外部工具调试 | 有：8 个 GET 端点文档；Tailgunner 测试模式 12 个 HTTP 端点 | 否 | 与登录、匹配、对战房间、服务器权威完全无关 | 排除出服务端候选 |

## 2. 证据口径与仓库生态现状

### 2.1 WTOffline 原始仓库已不可用，需按分叉谱系溯源

- **原始 URL 现状：** 截至 2026-12-17，GitHub API 与网页访问 [N0VAN0M4LY/WT-Offline](https://github.com/N0VAN0M4LY/WT-Offline) 均为 404；N0VAN0M4LY 账号当前公开的 2 个仓库为 AI-Retouch 与 Endfield_Character_Rendering，与该历史仓库无关。这里只能陈述“目前不可访问”，不推断删除原因。
- **第三方缓存证据：** [开源榜的旧缓存对比页](https://kaiyuanbang.cn/zh-hant/compare.html?repos=n0van0m4ly-wt-offline%2Cbikeshaving-termdom) 记录了该项的历史元数据：创建时间 2026-11-29，最后 Push 2026-12-05 11:43:55，AGPL-3.0，类型 TypeScript；该页是二手缓存，只作为原仓库曾存在的旁证。
- **可访问的镜像/分叉保留了 N0VAN0M4LY 的提交：**
  - [10086-chinesemove/WT-Offline](https://github.com/10086-chinesemove/WT-Offline) 为 GitHub 元数据中的非 fork 仓库，创建于 2026-12-01T19:24:00Z，AGPL-3.0，2 stars、20 forks；最新提交 [1c24adbd](https://github.com/10086-chinesemove/WT-Offline/commit/1c24adbd835d213ae922f7461dadf9d420874ca4) 的作者字段为 N0VAN0M4LY，提交时间 2026-12-01T14:37:07Z，主题 feat(repo): attach a portable zip to launcher releases。它成为后续 20 个可见分叉的汇聚点。
  - [scr0-0ge/WT-Offline](https://github.com/scr0-0ge/WT-Offline) 为 10086 的 fork，最新提交 [f86ab99c](https://github.com/scr0-0ge/WT-Offline/commit/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2)（2026-12-05T10:36:50Z，作者 N0VAN0M4LY，feat(mods): compose shared tech tree insertions）。其提交 [f932ef09](https://github.com/scr0-0ge/WT-Offline/commit/f932ef096fb4851c8beba0218936831f5fca2540)（2026-12-05T03:43:23Z）完整主题为 docs(repo): clarify single-player offline scope and no-multiplayer policy，在 README 加入“不会主动制作包括局域网联机在内的任何形式联机功能”的显式边界；早期 10086 的 12 月 1 日快照尚无该置顶段。
  - [lancelot1989jf/WT-Offline](https://github.com/lancelot1989jf/WT-Offline) 最新提交 [696dd6ab](https://github.com/lancelot1989jf/WT-Offline/commit/696dd6ab6f8a232f0deabeb29cbe71833ca1f680)（2026-12-07T04:58:47Z）；其 [77b82c99](https://github.com/lancelot1989jf/WT-Offline/commit/77b82c996da94fae90de907b3687c68701a6c13b) 为 chore(sync): merge upstream through f86ab99，之后加入 Kivu 步兵、增强 Typhoon 挂载、离线空战历史模式标记等模组内容。README 仍保留单机离线声明，属于 20 个分叉中提交时间最晚者。
- **本地 upstream 基线：** 工作区 upstream/WT-Offline 没有 .git 元数据，但 README.md、apps/server/src/server.ts、apps/server/src/transport/port-listener.ts、apps/server/src/matching/matching-requests.ts、apps/server/src/char/char-service.ts、apps/server/src/battle/battle-session-store.ts、patches/gui/battle/launch-local-battle-from-queue/replace.nut、native/wto-net/src/local_mp_core.c 的 SHA-256 均与 scr0-0ge f86ab99 对应文件一致。下文源码链接统一固定到该提交。

### 2.2 可见分叉对比（截至 2026-12-17）

| 仓库 | 最新提交（UTC，2026 年） | 相对基线的可核验变化 | 是否出现真实远端多人 |
|---|---|---|---|
| [scr0-0ge/WT-Offline](https://github.com/scr0-0ge/WT-Offline) | f86ab99c，12-05 10:36:50 | 共享科技树插入、地面 AI 炮塔射界、LocalMP 占点/命中反馈、扩展 AI 序列化、备用载具重生；加入单机边界声明 | 否 |
| [lancelot1989jf/WT-Offline](https://github.com/lancelot1989jf/WT-Offline) | 696dd6ab，12-07 04:58:47 | 合并 f86ab99；Kivu 步兵模组与出生/地图选择、Typhoon 挂载、空战历史标记 | 否；README 仍为单机 |
| [TohkaPrincess/WT-Offline](https://github.com/TohkaPrincess/WT-Offline) | dddcdde6，12-04 16:23:44 | 基本与主线同步，含 .64 适配、LocalMP 与启动器修复 | 否 |
| [CyberGailiuz/WT-Offline](https://github.com/CyberGailiuz/WT-Offline) | 8c7d4a44，12-04 01:56:59 | 地面 AI 行进射击、炮塔与出生点、备载与分数修复、启动器 Bot 调参页 | 否 |
| [duduyagame/WT-Offline](https://github.com/duduyagame/WT-Offline) | fb7d07f4，12-02 09:41:49 | 启动器日志导出、运行时日志开关、便携更新、2.61.0.58 核对记录 | 否 |
| 其余 15 个分叉（含 gul137 对 lancelot 的镜像） | 12-01 至 12-03 的快照，或与 lancelot 最新提交相同 | 多为启动器/安装器/小修复的旧快照 | 否 |

**分叉筛查方法：** 对 10086 仓库 forks API 返回的 20 个分叉逐一抓取 main 分支 Atom 提交源（每仓最近 20 条），检索 multiplayer、局域网、联机、network、server、matching、dedicated、relay 等词。命中只有：scr0/lancelot 的 no-multiplayer 文档提交、scr0/Tohka 的“只在 multiplayer battles 中运行自定义 AI”（指局内战斗模式而非联网）、风灵等分叉的“可配置更新镜像”。未发现新增远端匹配或对战服务器实现。

### 2.3 另外两类易混项目的核验

- **WTSE：** GitHub 搜索页对 WTSE warthunder 与 WTSE "war thunder" 返回 0 个仓库；同名 [akitoguc/WTSE](https://github.com/akitoguc/WTSE) 页面标题为 Windows Terminal Session Enumeration。公开 WT Live 活动页（如 [Defence of Denmark 1973 活动公告](https://live.warthunder.com/post/997078/en/?comment=3772942) 与 [相关评论](https://live.warthunder.ru/post/1070147/en/?comment=3988900)）显示 WTSE 是 War Thunder Simulator Events 社区，使用 TeamSpeak/自定义战斗与 CDK 任务，不是独立服务端项目。
- **Lesuut/Emulator-War-Thunder：** 该名字容易与私服混淆，但 [Installer README](https://github.com/Lesuut/Emulator-War-Thunder_Installer/blob/main/README.md) 明确说明其目标是让四名乘员共享控制同一辆坦克：主机运行一个“模拟并控制用户输入”的服务器，再通过 Discord 等推流画面，手机端作为控制客户端。它是输入控制/串流工具，不是《战争雷霆》后端服务器；[主项目](https://github.com/Lesuut/Emulator-War-Thunder) 最新提交 0b1eac35（2024-06-21），[Installer](https://github.com/Lesuut/Emulator-War-Thunder_Installer) 最新提交 b218e35a（2024-11-04），未含游戏业务协议。
- **Warthunder-Open-Source-Foundation/wt_dm_api：** [仓库](https://github.com/Warthunder-Open-Source-Foundation/wt_dm_api) 是数据/元数据 API，当前 GitHub 标记 archived，最新提交 57d7a61c（2025-08-23）；不是游戏服务器。
- **x01z02/WarThunder_Dump_Info、wto-* 模组仓库：** 分别为游戏配置资料与单机模组/工具，未发现服务器协议实现。

## 3. WTOffline 架构、协议与关键实现证据

### 3.1 定位与总体拓扑

[scr0 README L9-L13](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/README.md#L9-L13) 明确说明：

- 本地服务器模拟 Gaijin 线上服务，客户端所有请求发到本机；账号、机库、规则、存档和对局结算在本地完成；**对手和队友全部是 AI**。
- 项目定位为单机离线项目，项目组不会主动制作包括局域网联机在内的任何形式联机功能；[L46](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/README.md#L46) 列出尚未实现的模式：全真、自定义战斗、单人任务与动态战役、世界大战、战令、成就、排行榜，好友/组队仅保证界面不报错。
- 仓库只含源码与补丁定义，不含任何游戏文件；构建时从玩家本机原版安装读取，生成独立副本（[L13](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/README.md#L13)）。

    Windows x64 主机
    ├─ 用户本机原版 Steam 客户端（只读来源）──► packages/patcher 构建隔离副本
    │                                               ├─ 改写 char/aces 包内服务地址为 127.0.0.1:端口
    │                                               ├─ 写入 gui 脚本补丁与本地商店 GUID/数据
    │                                               └─ win64/aces.exe 补丁 + wto_ws.dll + wto_ws.cfg
    ├─ 长驻 Node.js 本地服务 apps/server（单端口，只监听 127.0.0.1）
    │     ├─ 协议层：yuplay2 登录、char（二进制 BLK）、matching（二进制 RPC）、inventory（签名 JSON）、IRC 聊天、商店
    │     ├─ 规则/存档层：研发、经济、乘员、战斗会话、战后结算；saves/<userId>/profile.blk 原子落盘
    │     └─ 数据层：从本机原版 .vromfs.bin/BLK 提取静态数据并缓存
    └─ 客户端离线副本（独立数据目录/注册表/账号保存位置）
          └─ wto_ws.dll：转发 ws2_32 导出；MinHook 挂钩解析/连接/UDP，把外网目标重定向到回环；LocalMP 主机裁判钩子

核心代码依据：[README 工作原理](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/README.md#L50-L84)、[开发文档 L56-L71](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/dev-docs/README.md#L56-L71)、[server.ts L93-L295](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/server.ts#L93-L295)。

### 3.2 单端口多协议入口与本地鉴权假设

[port-listener.ts L43-L72](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/transport/port-listener.ts#L43-L72) 对每个新连接窥探首批字节后分流：

| 首字节/握手特征 | 派发目标 | 关键细节 |
|---|---|---|
| 匹配二进制包头（startsMatchingPacket） | MatchingService | 自定义 TCP 二进制 RPC：mlogin.login 后切换为会话密钥加密；[matching-service.ts L22-L62](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/matching/matching-service.ts#L22-L62) |
| 明文 PASS/NICK/USER/CAP/PING | IrcServer | 本地聊天；源码内主机地址写为 127.0.0.1 |
| 0x16（TLS ClientHello） | 先 TLS 解密，再按内层数据分流至 IRC 或 HTTP | 自签证书在数据目录生成；客户端被补丁要求接受本地自签证书 |
| 其余 | HTTP（含 WebSocket 升级请求） | 原 Gaijin 域名被放到首段路径以按 originalHost 路由；WebSocket upgrade 在 http-listener.ts 被记录后直接断开（[L52-L56](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/transport/http-listener.ts#L52-L56)） |

模块与鉴权现状：

- **HTTP 路由服务：** server.ts 注册 Web UI、注册、商店、市场、库存、登录（LoginService）、角色 char（CharService）、可下载内容；匹配服务由 matchingRequests 表提供 mlogin.login、fetch_clusters_list、fetch_game_settings、mrooms.leave_room、模式列表、排队与 wto_battle.daily_spare 等（[matching-requests.ts L44-L53](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/matching/matching-requests.ts#L44-L53)）。
- **char 协议信任 uidhint：** [char-service.ts L1-L9](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/char/char-service.ts#L1-L9) 原文说明请求没有 userid 头，玩家由 uidhint 标识，本地服务原样信任该头，“单机机器上无需保护”；L52 直接把它作为 userId 传给动作处理器。
- **匹配登录不校验账号凭据：** [matching-requests.ts L1-L9](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/matching/matching-requests.ts#L1-L9) 注释写明 “Nothing local checks the credentials (single-player machine)”；[L56-L75](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/matching/matching-requests.ts#L56-L75) 只解开会话密钥并验证 auth_jwt_enc 可用该密钥解密，再按明文 user_id 在本地账号表里查账号来绑定连接，未做密码/会话令牌校验。
- **登录服务有本地口令校验，但不是公网会话系统：** [login-service.ts L46-L75](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/login/login-service.ts#L46-L75) 校验 accounts.json 中的口令后签发本地 token/jwt；然而 char 与 matching 没有强制验证该 token，整体仍属于单机信任模型。

**结论：** 把该 Node 服务直接改为监听 0.0.0.0 或暴露到公网，会立刻面对以 uidhint 冒充他人、篡改档案/经济、绕过匹配鉴权等问题。公网化必须先有独立认证网关、会话绑定、请求签名/校验、限流与审计，这不在现状内。

### 3.3 本地对局真实流程：LocalMP 在客户端内部当主机，不是远端服务器

**入口：** server.ts 在启动时创建 BattleSessionStore、BattleMatchmaker 等；matchingRequests 注入单机队列处理器。[battle-queue-requests.ts L83-L142](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/matching/battle-queue-requests.ts#L83-L142) 的 handleEnqueue 解析当前认证连接对应的 userId、模式、国家与乘员槽，调用 matchmaker.enqueue，然后在 setImmediate 中通过 deps.notifyLaunch(userId, battleLaunchNotify(launch, ...)) **只通知该 userId 的匹配连接**。没有第二个真实玩家的入队配对、房间成员表或广播。

**单用户会话模型：** [battle-session-store.ts L11-L30](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/battle/battle-session-store.ts#L11-L30) 的 BattleSession 只有一个 userId、一个国家/阵容、一个 missionName；[L56-L83](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/battle/battle-session-store.ts#L56-L83) 每个 userId 只有一个 pending session，findForUser 要求 session.userId 与请求 userId 完全一致。该结构服务于“生成一局 AI 任务并结算”，未建模多玩家房间。

**启动通知：** [battle-launch-notify.ts L1-L14](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/matching/battle-launch-notify.ts#L1-L14) 通过 mrpc.generic_notify（from: wto_battle, func: launch）向客户端发送完整 mission 设置、lobby 设置与 battle 元数据；mission 以带类型标记 p/b 的树序列化，避免 JSON 丢失整数/实数类型。

**客户端开局改造：** [launch-local-battle-from-queue/patch.jsonc L1-L9](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/patches/gui/battle/launch-local-battle-from-queue/patch.jsonc#L1-L9) 的注释是本项目多人能力边界的最直接证据：原版队列只会加入远端房间（connect_to_host_list, peer mode），队列代码里没有任何入口进入 LocalMP，“so no answer from the service can start a hosted battle”。因此补丁替换匹配通知脚本。[replace.nut L22-L60](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/patches/gui/battle/launch-local-battle-from-queue/replace.nut#L22-L60) 的 onWtoBattleNotify 在收到 launch 后重建 mission DataBlock，写入用户端 nestdb，调用 setSessionLobbySettings、select_training_mission 与 guiStartFlight()，在当前游戏进程内以 LocalMP 主机身份直接开局。

**原生裁判桥：**

- [local_mp_core.c L32-L46](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/native/wto-net/src/local_mp_core.c#L32-L46)：local_mp_is_host 判定条件为 g_multiplayer 非空、偏移 isHost==1 且 isLocalMP==1；local_mp_is_local_mplayer 只把本地指针或 pid==0 视为本地玩家。
- [local_mp_core.c L128-L151](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/native/wto-net/src/local_mp_core.c#L128-L151)：按序安装 16 个 LocalMP 原生模块，包括 awards、players、loadout、actions、scores、kills、events、captures、zones、nuke、support、damage_notifications、hit_feedback、air_events、ground_ai、air_ai_sync。
- [local_mp_core.c L199-L230](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/native/wto-net/src/local_mp_core.c#L199-L230)：先用 config_native_matches_executable 校验 wto_ws.cfg 与当前 aces.exe 指纹一致，否则禁用 LocalMP 桥；再按模块逐个解析 RVA/结构偏移并挂钩。
- [local_mp_players.c L59-L82](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/native/wto-net/src/local_mp_players.c#L59-L82)：bind_ai_mplayer_units 从玩家表索引 1 开始遍历，将非本地 MPlayer 的 unit 绑定到 AI 单位；本地 MPlayer 由 hooks 驱动选车/重生/奖励。这里没有远端真实玩家的接入、同步或断线重连机制。
- README [L102-L109](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/README.md#L102-L109) 与开发文档 [L63-L71](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/dev-docs/README.md#L63-L71) 说明零售客户端被裁掉了大量服务端“对局裁判”逻辑，所以项目要在进程内补回；但这套补回逻辑只针对本机 LocalMP 主机与 AI，不是可独立部署的对战服务器。

### 3.4 为什么“开放防火墙 + 改监听地址”远远不够

| 层次 | 当前实现 | 公网多人需要的改变 | 证据 |
|---|---|---|---|
| 构建期地址 | patcher 的 localEndpoint 固定 host=127.0.0.1；URL/裸地址改写为 127.0.0.1:端口，原域名放入路径首段；端口在构建时写入，服务必须同端口 | 每台客户端改写到公网入口；处理域名/SNI/Host、入口证书与 NAT 场景 | [local-endpoint.ts L7-L12](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/packages/patcher/src/network/local-endpoint.ts#L7-L12)、[address-rewrite.ts L1-L12](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/packages/patcher/src/network/address-rewrite.ts#L1-L12) |
| 服务监听 | server.ts 的 LOOPBACK = 127.0.0.1，listen 调用绑定 LOOPBACK | 改成受控入口、反向代理或私网 mesh；同时解决鉴权/限流/审计 | [server.ts L85](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/server.ts#L85)、[L329-L336](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/server.ts#L329-L336) |
| 客户端网络钩子 | wto_ws.dll 对非回环目标统一重写为 127.0.0.1:服务端口；IPv6 非回环直接返回 REDIRECT_REFUSE；localhost/127/8 保留 | 去掉强制回环，增加远端主机策略、认证/证书校验，同时避免把无关流量导走 | [redirect_rules.c L24-L60](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/native/wto-net/src/redirect_rules.c#L24-L60) |
| 客户端信任 | exe 补丁跳过 vromfs 包签名、接受本地自签证书、替换 matching 公钥、修改 GUI 脚本、禁用 BattlEye；native 钩子按 exe 指纹校验 | 每个远端玩家仍会运行被改造客户端；没有服务端可验证的官方完整性；需要自建信任/裁判体系 | [README L86-L113](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/README.md#L86-L113)、[essential-features.ts L12-L24](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/packages/patcher/src/essential-features.ts#L12-L24) |
| 账号/会话 | HTTP 登录只校验本地口令；char 直接信任 uidhint；matching 不校验密码；默认单机单用户 | 统一身份、不可伪造会话、权限校验、用户隔离、并发安全与审计 | [char-service.ts L1-L9](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/char/char-service.ts#L1-L9)、[matching-requests.ts L1-L9](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/matching/matching-requests.ts#L1-L9) |
| 大厅/匹配 | 一次 enqueue 只生成一个 userId 的 session 并通知本人；无组房/成员表/广播 | 设计真实多用户房间、队伍、匹配池、开局同步、掉线处理 | [battle-queue-requests.ts L83-L142](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/matching/battle-queue-requests.ts#L83-L142)、[battle-session-store.ts L11-L30](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/battle/battle-session-store.ts#L11-L30) |
| 局内模拟/同步 | LocalMP 主机裁判 + AI 全部在同进程；无远端入房监听、状态广播或权威物理服务器 | 逆向并实现远端权威对战服务，或改造 LocalMP 为可被远端 peer 加入的主机并处理 NAT/同步/反作弊 | [local_mp_core.c L128-L151](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/native/wto-net/src/local_mp_core.c#L128-L151)、[replace.nut L22-L60](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/patches/gui/battle/launch-local-battle-from-queue/replace.nut#L22-L60) |

补充：开发文档 [development-rules.md L45-L53](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/dev-docs/development-rules.md#L45-L53) 说明客户端同时存在 network.blk 可改地址与二进制内写死的主机名/端口/HTTPS，因此服务端必须在一个端口上按首字节多路复用；HTTP WebSocket upgrade 会被服务端记录后主动关闭。任何远端部署都要同时面对这些客户端写死行为，而不是只暴露一个 Node 端口。

### 3.5 反作弊、客户端完整性与版本适配

- **反作弊在离线副本中被有意关闭：** README 表格列出 isolation/never-load-battleye、isolation/never-upload-crash-reports、isolation/never-launch-official-launcher；[never-load-battleye/patch.jsonc L1-L3](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/patches/exe/isolation/never-load-battleye/patch.jsonc#L1-L3) 说明补丁让启动走 -nobeac 分支，原版直接运行则会加载 BattlEye 并向其服务器上报。另有 startup/skip-resource-archive-signature-check 跳过数据包签名，online/* 修改本地证书与 matching 公钥，battle/* 允许 LocalMP 主机刷新 AI/重生/无人机。
- **客户端被深度改造：** exe 补丁改 aces.exe 机器码/导入表；GUI 补丁替换 Quirrel 脚本；wto_ws.dll 挂钩 Winsock 并加载 16 个局内 LocalMP 模块且按 exe 指纹配置。公网多人时每个参与者都需运行被改造客户端，不可借助原版 BattlEye 建立可信比赛环境；拥有改客户端能力的一方天然处于客户端权威/可篡改位置。
- **版本窗口窄且维护持续：** [README L162-L168](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/README.md#L162-L168) 要求 Windows x64、Node.js >= 24、VS Build Tools（构建原生 DLL）、Python >= 3.12（补丁检查工具）；客户端最好有核对记录。当前 patches/versions 有 5 份记录：2.61.0.37、2.61.0.43、2.61.0.55、2.61.0.58、2.61.0.64（scr0 f86ab99 已记录 .64 兼容，见提交 ebc36aef，2026-12-05T01:53:30Z）。
- **适配工作量与文档漂移：** scr0 f86ab99 工作树实际统计为 14 个 patches/exe/**/patch.jsonc、50 个 patches/gui/**/patch.jsonc、17 个 patches/native/*.jsonc，而 README 表格仍写 13 项 exe、40 项 GUI（[README L82-L84](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/README.md#L82-L84)）；说明补丁面很大且文档会滞后，集成时必须以工作树与构建检查为准，不应只照 README 计数。
- **阻断规则：** [essential-features.ts L12-L24](https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/packages/patcher/src/essential-features.ts#L12-L24) 将 A-Offline startup、A-Isolation from the official game、A-No Gaijin connections 作为硬阻断标签，任一核心补丁失配即停止安装；非核心补丁失配只损失对应功能。其它版本即便小版本接近，README L24 也只称“通常仍可命中”，不作正确性保证。新版本发布后需要重新跑补丁检查、必要时逆向更新特征码/偏移并做进游戏验证。

## 4. 其他项目的完整核验

### 4.1 moleium/warre：旧版客户端逆向片段，远非服务器

| 项 | 核验结果 |
|---|---|
| 仓库 | https://github.com/moleium/warre |
| 元数据 | 创建 2023-10-29T12:02:11Z；24 stars、3 forks；语言 C；无 license 字段；默认分支 main；最新提交 603838f4147dc3a6f9c95c7c25074a2b67b86bcd，2024-12-11T22:16:42Z（docs: streamline the disclaimer） |
| 定位 | README：非商业逆向研究与文档，与 Gaijin 无关；基线客户端 2.29.0.88 |
| 内容 | 约 203 个 blob，包括 aces-app 的 flight model、HUD、unit、weapon、guidance、guivehiclemodel；aces-mission 的任务/重生；anti-cheat；components；docs；uncategorized。不是可构建服务器工程 |
| 反作弊证据 | anti-cheat/eac/init.c 动态加载 easyanticheat_x64.dll 并调用 CreateGameClient("GameClientInterfaceV012")；anti-cheat/eac/update.c 在游戏内调用 check_integrity_violation；anti-cheat/populate_modules.c 用 Toolhelp32Snapshot 枚举已加载模块；anti-cheat/send_dll_stat.c 向服务器发送模块/性能统计；anti-cheat/vikingac 有 vac::init 等片段；beac/README 仅 4 行，明确尚待补全 |
| 网络/匹配片段 | aces-mission/multiplayer/on_connection_accepted.c（函数 mpl::on_connection_accepted）内调用 vac::init、danet::write_bits/peer_send 发送连接握手；多个文件含 mpi::send_to；docs/sources.md 列出 matchingClient.cpp、online.cpp、clientNet.cpp、serverEconomicManagerLocal.cpp、multiplayerES 等源文件名。说明客户端内部存在 mpl/mpi/Danet 多层网络与权威交互，但公开的只是零散客户端反编译结果 |
| 评估 | 不可运行，也未包含完整协议包头、状态机、服务端处理；版本落后当前 2.61.x 多个大版本。对“未来若要做专用服务器/协议逆向”有资料价值，对当前部署或公网私服没有直接可用性 |

### 4.2 WarThunder-localhost-documentation：本地只读遥测 API 文档

- 仓库：[lucasvmx/WarThunder-localhost-documentation](https://github.com/lucasvmx/WarThunder-localhost-documentation)，创建 2020-10-21T22:51:41Z，97 stars、6 forks，GPL-3.0，默认 master，最新提交 071d1c589a37b7f983bd2f0fc0b72af8060318f5（2026-09-16T02:42:22Z）。
- [README](https://github.com/lucasvmx/WarThunder-localhost-documentation/blob/071d1c589a37b7f983bd2f0fc0b72af8060318f5/README.md) 明确说明它记录游戏在 localhost:8111 暴露的本地 HTTP API：遥测、飞行状态、聊天、任务与地图数据，只在游戏 HTTP 服务器运行时可用，本地无需认证。OpenAPI 3.0.3 共 8 个路径（全部 GET）：/gamechat、/hudmsg、/indicators、/map_obj.json、/map_info.json、/map.img、/mission.json、/state（[openapi.yaml](https://github.com/lucasvmx/WarThunder-localhost-documentation/blob/071d1c589a37b7f983bd2f0fc0b72af8060318f5/openapi.yaml)）。
- 评估：这是“游戏作为本地数据源”的遥测契约，不是登录/匹配/对局/存档后端；不足以搭建私服，也不等同于任何 Gaijin 协议。

### 4.3 Tailgunner 测试模式：8112 端口遥测 mock

- 仓库：[TheDR-lul/Tailgunner](https://github.com/TheDR-lul/Tailgunner)，TypeScript，最新提交 760d95b8fb1e50af78ec710e075b717fb929a499（2025-10-29T18:52:55Z）。
- [CHANGELOG L10-L19](https://github.com/TheDR-lul/Tailgunner/blob/760d95b8fb1e50af78ec710e075b717fb929a499/CHANGELOG.md#L10-L19)：v0.9.0 的 Test Mode Emulator 在 8112 端口提供 12 个 HTTP 端点、27 种载具与 70+ 参数、聊天预设，用于无游戏时测试外设遥测 UI；项目主体从 127.0.0.1:8111 读数据提供触觉反馈等。
- 评估：属于“遥测 mock / 客户端工具”，不涉及登录、档案、匹配加密 RPC、LocalMP 或服务器权威。

### 4.4 其余观察

- **wto 模组生态：** duduyagame/WTOffline-MOD-Workshop、TinMinL/wop-mods、Jiabailisan/wto-* 等只围绕离线副本的模组、载具参数、AI、启动器；不包含远端多人服务端。
- **游戏数据工具：** Warthunder-Open-Source-Foundation/wt_dm_api（归档，2025-08-23 最新提交）、x01z02/WarThunder_Dump_Info（2026-12-05 最新）属于数据/配置研究，不是服务端。

## 5. 公网多人私服的可行性逐项评估

| 维度 | 现有材料能提供什么 | 距公网多人私服的差距 | 判断 |
|---|---|---|---|
| 登录/账号 | WTOffline 有本地表单登录、注册、本地口令哈希与账号表；matching 有加密封包与会话密钥处理 | 无公网会话体系；matching 不校验凭据；char 信任 uidhint；无防重放/权限/限流/审计 | 必须重做认证边界；认证未重做即做公网暴露，会直接产生冒充与篡改 |
| 传输/TLS | 单端口多协议复用、自签证书、本地匹配公钥替换、全量地址改写 | 地址被构建期写死到回环；客户端被补丁信任自签证书；DNS/SNI/证书吊销/入口负载均衡未设计；WebSocket upgrade 被服务端主动关闭 | 可做 PoC 级远端改写，但工程与安全工作量显著，且每客户端仍需定制构建 |
| 档案/商店/联队 | 单机服务端已实现丰富的档案、经济、研发、联队、库存逻辑，数据落盘原子化 | 多用户并发与权限边界未验证；联队/聊天是本机模拟；没有服务端级运营后台/封禁/审计/回滚 | 共享元数据 PoC 有基础，但不等于多人战斗 |
| 匹配/大厅 | 有二进制 RPC、队列、模式列表、开局通知与任务参数生成 | 一次排队只创建一个用户会话并通知本人；无真实玩家组队、房间成员表、阵营分配、准备/取消/重连/广播；mplayers/房间公共逻辑缺失 | 需重写匹配与房间层 |
| 对局权威模拟/同步 | 客户端有 LocalMP 主机裁判补丁，可在同进程跑物理/弹道/伤害/AI | 零售客户端没有专用服务端逻辑；LocalMP 只在当前进程内服务本地玩家与 AI；没有远端 peer 接入、输入同步、快照/增量复制、击杀归属跨机验证、超时判定 | 这是最大鸿沟；无公开可用实现，属于长期逆向/自研 |
| 反作弊与信任 | warre 佐证客户端含 EAC/VAC/模块上报等；现行离线补丁关闭 BattlEye、跳包签名、改 exe/GUI/DLL | 公网比赛若使用改造客户端，就不可依赖官方反作弊；可被改包、透视、伪造数据；LocalMP 权威在玩家机内更是完全客户端信任 | 友尽/邀请制研究可接受“全员可信”假设；公开竞技/大规模服务不具备条件 |
| 版本维护 | 签名/偏移驱动的多补丁系统，已核对 5 个 2.61.x 版本；补丁检查可阻断核心缺失 | 每个游戏更新都要回归 14 exe + 50 GUI + 17 native 项；公网运营需快速跟进新版本，玩家版本还可能不一致 | 持续维护成本高；版本一变可能直接停服等待适配 |
| 许可与资产 | 源码 AGPL-3.0-or-later；仓库不分发游戏文件；README 声明与 Gaijin 无关联 | 若改造成公网服务，AGPL 第 13 条对网络交互用户的源码可获得性触发义务；游戏客户端、vromfs 数据、素材、解密数据集等仍属原厂版权资产，随服务分发会扩大边界；离线项目本身声明非商业 | 交付物必须保持“源码+脚本+用户自备正版客户端”；不得打包游戏本体/数据缓存/破解资源；公网服务还需履行 AGPL 源码义务并单独评估素材授权 |

**综合评级：**

- 单机离线：**高可行性，已有成熟实现与构建链**。主要条件是本机 Windows x64 Steam 正版客户端版本落在已核对列表，且环境有 Node 24+、VS 构建工具等。
- 共享元数据准联机：**中等工程可行性，低战略价值**。需认证网关、远端地址/证书改造、多用户并发验证；战斗仍非多人，建议仅在明确需要“共用存档/社区面板”时做受控内网 PoC。
- 真实多人/公网私服：**当前低可行性，不建议本期承诺**。现有公开代码没有权威对战服务器与远端入房实现；warre 片段只覆盖 2.29.0.88 客户端且零散；客户端反作弊/完整性被离线补丁移除，即使投入大量逆向也先得到的是受信任小圈子原型，而非可公开运营的可靠服务。

## 6. 推荐路线与最小交付边界

### 6.1 推荐落地架构（本期）

**一句话：以自有正版客户端为只读输入，部署 WTOffline 单机离线副本 + 本机运维控制面，交付“单人可离线进入机库/完成 AI 对局/存档持久化/可备份回滚”的闭环。**

| 层 | 选型/基线 | 约束与验收 |
|---|---|---|
| 上游源码 | 固定在 scr0-0ge/WT-Offline 的 f86ab99c171b180fc3530fdf0b0d5172dccfc7c2；在文档写明原始作者 N0VAN0M4LY、10086 镜像关系、最新可用分叉与 AGPL-3.0-or-later | 不跟踪浮动 main；升级前记录 diff；保持上游核心协议源码不变；补丁隔离到独立目录并保留回滚 |
| 客户端资产 | 用户本机合法安装的 Windows x64 Steam 客户端；版本必须命中 patches/versions（优先 2.61.0.64） | 只读访问原版目录；构建到独立副本目录；原版存档/注册表/包不动；版本不匹配时在构建前清晰报错并停止，不下载客户端 |
| 服务端 | apps/server Node.js CLI，参数 --game <副本目录> --data <数据目录> --port <端口> | 只绑定 127.0.0.1；健康检查 GET /_wto/health 返回 app=wto-server 与 pid；端口与构建时写入副本的一致；数据目录与副本分离 |
| 数据目录 | accounts.json、saves/、clans.json、cache/、logs/、tuning/、asset-pack/ | 与游戏目录隔离；不打包缓存/存档/日志进交付物；提供备份、恢复、重置脚本和校验；账号/存档变更前备份 |
| 运维控制面 | task-3 负责脚本/中文配置/README/docs；task-4 负责独立验证；本报告只给边界 | 启动前检查 Node/版本/磁盘/端口/原版版本；启动后轮询健康；退出清理进程；备份/恢复与回滚演练通过 |
| 安全边界 | 仅回环、独立用户数据目录/注册表、上游核心三标签阻断生效 | 验收时验证监听地址为 127.0.0.1、数据目录未污染原版、日志不泄露口令；README 明确不用于公网暴露 |

### 6.2 分阶段实施与门禁

| 阶段 | 内容 | 进入下一阶段的条件 |
|---|---|---|
| P0 资产与版本门禁 | 汇总 environment-scout 结果；检查本机 Windows x64 Steam 客户端版本是否在 .37/.43/.55/.58/.64 中；检查 Node、VS Build Tools、Python、磁盘、端口 | 本机客户端与运行时齐备；缺失则停在“等待用户提供环境”，不下载游戏本体 |
| P1 基线固化与构建 | 校验上游提交与文件哈希；安装依赖；构建 wto_ws.dll；用 scripts/build-game-copy.ts 从原版构建隔离副本 | 构建日志无 essential 补丁阻断；副本有独立布局；原版文件哈希未变化 |
| P2 启动与健康 | 启动本地 server CLI 与副本；本地账号注册/登录；检查 /_wto/health 和日志 | 仅监听 127.0.0.1；账号可创建；进入机库；无外网连接 |
| P3 对局与存档闭环 | 完成一场 AI 对局；确认战后结算写入 saves；重启服务后存档仍可读 | 对局完成、奖励/研发变化可见；独立账号存档隔离；备份恢复后可复现 |
| P4 运维与交付 | 备份/重置/诊断脚本、中文 README、许可与归属、回滚文档、独立验证报告 | task-4 验证通过；交付物不含游戏文件、缓存、存档或密钥；范围声明清楚 |
| 远期专项（非本期） | 若用户另行明确要求探索联机：先做受认证私网内的共享元数据 PoC，再评估针对当前客户端的 mpl/mpi/Danet 逆向与远端 LocalMP 主机原型 | 每步单独立项、单独验收；未达成远端权威战斗/反作弊/版本维护前不对外称为私服 |

### 6.3 最小可用交付边界（MVP）

**纳入：**

- 源码基线说明（固定 commit、分叉谱系、AGPL-3.0-or-later 与第三方 MinHook BSD-2-Clause 声明）。
- 面向本机的部署/构建/启动/健康检查/端口与版本检测/备份/恢复/重置/诊断脚本与中文文档。
- 只读取用户合法原版客户端、在隔离目录生成离线副本的流程；本地账号与玩家自己数据目录。
- 单机 AI 对局、本地机库/研发/商店/战后结算的现有能力（以本机客户端与上游功能为准）。
- 证据化验收：版本命中、核心补丁全部命中、127.0.0.1 监听、健康检查、重启后存档可恢复、回滚可用、仓库不含游戏资源。

**不纳入：**

- 游戏客户端本体、aces.exe、任何 vromfs.bin、原版资源、提取缓存、贴花缓存、存档或密钥的再分发。
- 公网或局域网真实多人对战、专用权威服务器、远端 LocalMP 主机、匹配组房、跨机状态同步、反作弊重启用/绕过服务、官方账号登录。
- 未核对的新客户端版本适配、自动升级游戏、自动从第三方下载游戏资源。
- 全真模式、自定义战斗、单人任务/动态战役、世界大战、战令、成就、排行榜等 README 标注尚未实现的模式。
- 以“私服”为名对外运营或宣称官方关联。

**验收定义（成功标准）：** 一名玩家在自己机器上使用合法 Windows x64 Steam 客户端，经版本门禁与构建生成独立副本，启动只监听 127.0.0.1 的本地服务，注册/登录本地账号，进入机库并完成至少一场 AI 对局与战后结算；重启服务后账号存档仍在；备份可恢复、原版客户端未被改动；交付仓库与压缩包不包含任何游戏资源。达到此标准即完成本期目标，不以公网多人作为验收项。

## 7. 风险、归属与后续观察

| 风险/事项 | 事实依据 | 建议处置 |
|---|---|---|
| 原仓库消失、分叉谱系分散 | N0VAN0M4LY/WT-Offline 当前 404；10086 为镜像，scr0/lancelot 等继续提交 | 交付说明写明“上游原始 URL 当前不可用”、固定使用 commit 与本地/镜像 URL；保留 LICENSE 与作者提交历史；后续升级只接受经过审查的明确 commit |
| 许可证义务 | 仓库 AGPL-3.0-or-later；README L258、L266；LICENSE 为标准 AGPLv3 | 分发源码/二进制时附带许可证与对应源码；若修改后通过网络向用户提供服务，按 AGPL 第 13 条向这些用户提供对应源码；保留 MinHook 等第三方许可 |
| 游戏素材版权边界 | README L13/L266：仓库不含游戏文件，需要用户自有客户端；数据从用户本机原版读取 | 交付仅含源码/脚本/文档/自有配置；不附带游戏本体、vromfs、datasets 缓存、贴花缓存或预构建副本；不附带盗版资源 |
| 版本更新失效 | 5 份已核对版本；14 exe/50 GUI/17 native 补丁；核心标签阻断 | 启动前强制版本门禁与补丁检查；对未核对版本清晰说明失败点；升级上游后做完整回归；不要承诺自动兼容任意版本 |
| 单机假设误用于公网 | 监听固定回环；客户端钩子强制回环；char 信任 uidhint；matching 不校验凭据；队列只发本人 | 保持回环监听；任何“远程共享”实验先加认证网关和隔离网络，不作为本期交付；在 README 显著标明边界 |
| 数据/日志敏感性 | 服务器会记录流量日志，数据目录有账号、存档；本次调研未读取任何本机真实游戏数据 | 控制面只创建独立数据目录；日志脱敏；备份访问权限收紧；不在交付物中包含真实用户 accounts.json 或 saves |
| 文档漂移 | README 写 13/40 项补丁，实际工作树 14/50；README 声称无原生组件但实际含 MinHook/C 原生层（第三方缓存页有误读） | 以上游源码与构建检查为准；交付文档给出按 commit 的实测计数与命令，不照抄过期营销摘要 |

**后续观察建议（非本期承诺）：** 关注 scr0-0ge、lancelot1989jf、CyberGailiuz 等分叉的提交；如果未来出现专门的远端 LocalMP/专用服务器分支，应重新按“真实多人、鉴权、反作弊、版本、许可证”五项复核。当前判断不变：公网多人私服没有现成落地件，单机离线才是可交付目标。

## 8. 证据索引（主要 URL）

| 编号 | 证据 | 访问/提交日期 |
|---|---|---|
| E1 | https://github.com/N0VAN0M4LY/WT-Offline （当前 HTTP 404） | 访问 2026-12-17 |
| E2 | https://kaiyuanbang.cn/zh-hant/compare.html?repos=n0van0m4ly-wt-offline%2Cbikeshaving-termdom （第三方旧缓存） | 采样 2026-12-05，访问 2026-12-17 |
| E3 | https://github.com/10086-chinesemove/WT-Offline/tree/1c24adbd835d213ae922f7461dadf9d420874ca4 （2026-12-01 镜像快照） | 提交 2026-12-01T14:37:07Z |
| E4 | https://github.com/scr0-0ge/WT-Offline/commit/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2 | 2026-12-05T10:36:50Z |
| E5 | https://github.com/scr0-0ge/WT-Offline/commit/f932ef096fb4851c8beba0218936831f5fca2540 （单机边界声明） | 2026-12-05T03:43:23Z |
| E6 | https://github.com/lancelot1989jf/WT-Offline/commit/696dd6ab6f8a232f0deabeb29cbe71833ca1f680 | 2026-12-07T04:58:47Z |
| E7 | https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/README.md | 固定提交 |
| E8 | https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/server.ts | 固定提交 |
| E9 | https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/transport/port-listener.ts | 固定提交 |
| E10 | https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/matching/matching-requests.ts | 固定提交 |
| E11 | https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/char/char-service.ts | 固定提交 |
| E12 | https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/matching/battle-queue-requests.ts | 固定提交 |
| E13 | https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/apps/server/src/battle/battle-session-store.ts | 固定提交 |
| E14 | https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/patches/gui/battle/launch-local-battle-from-queue/replace.nut | 固定提交 |
| E15 | https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/native/wto-net/src/local_mp_core.c | 固定提交 |
| E16 | https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/native/wto-net/src/local_mp_players.c | 固定提交 |
| E17 | https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/native/wto-net/src/redirect_rules.c | 固定提交 |
| E18 | https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/packages/patcher/src/essential-features.ts | 固定提交 |
| E19 | https://github.com/scr0-0ge/WT-Offline/blob/f86ab99c171b180fc3530fdf0b0d5172dccfc7c2/patches/exe/isolation/never-load-battleye/patch.jsonc | 固定提交 |
| E20 | https://github.com/moleium/warre/tree/603838f4147dc3a6f9c95c7c25074a2b67b86bcd （README、anti-cheat/*、aces-mission/multiplayer/on_connection_accepted.c） | 最后提交 2024-12-11T22:16:42Z |
| E21 | https://github.com/lucasvmx/WarThunder-localhost-documentation/tree/071d1c589a37b7f983bd2f0fc0b72af8060318f5 （README、openapi.yaml） | 最后提交 2026-09-16T02:42:22Z |
| E22 | https://github.com/TheDR-lul/Tailgunner/blob/760d95b8fb1e50af78ec710e075b717fb929a499/CHANGELOG.md | 最后提交 2025-10-29T18:52:55Z |
| E23 | https://github.com/Lesuut/Emulator-War-Thunder_Installer/blob/b218e35a45d0b015f018f3d9c62aa69f0c389124/README.md | 最后提交 2024-11-04T17:32:59Z |
| E24 | https://github.com/search?q=WTSE+warthunder&type=repositories ；https://github.com/akitoguc/WTSE ；https://live.warthunder.com/post/997078/en/?comment=3772942 | 访问 2026-12-17 |
| E25 | https://github.com/Warthunder-Open-Source-Foundation/wt_dm_api （archived） | 最后提交 2025-08-23T13:09:57Z |
