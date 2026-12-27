# 战争雷霆离线服（WTOffline 2.63.0.15）工作交接文档

- **更新时间**：2026-12-27 02:12 (UTC+8)
- **工作区根目录**：`<REPO_ROOT>`
- **当前分支 / 基线**：`main`（最近提交 `3be378c feat: add split SAM AI and Ground RB opening SPAA guarantee`，工作区包含大量未提交改动）
- **当前运行状态**：
  - 远端后端：`<REMOTE_HOST>`（`<LAN_HOST>`）上用户服务 `wt-offline.service` 运行中（2026-12-27 01:31 重启，MainPID 702621，已部署 2.8 顶级房现代防空改动）
  - 本地隧道：`127.0.0.1:27015 -> <LAN_HOST>:27015` SSH 端口转发监听中
  - 游戏客户端：`<GAME_COPY>\win64\aces.exe`（PID 11312，2026-12-27 02:10:30 启动）已冷编译 2.9 弹药装填修复（`wto_ai_spawn_common.das`、`wto_ai_specs_common.das`）通过，位于机库，**待进一局顶级房实测**
  - 版本提示：Steam 目录仍在自动更新（`wt-preflight.mjs` 最近显示 `2.63.0.47`）。该预检脚本检查的是 Steam 目录，对私有副本没有意义；以真实启动 + `wto_ws.log` 为准。

---

## 1. 硬性红线（接手前必读）

1. **严禁运行全量 `wt.ps1 build`**：
   - Steam 游戏目录已自动更新到 **`2.63.0.43`**，而私有运行副本 `<GAME_COPY>` 锁定在 **`2.63.0.15`**。
   - 更新地面 AI daScript 时，**必须**使用热补丁+真机冷编译脚本 `node scripts/wt-test-engine-compile.mjs --kill-existing --keep-running`，仅同步 `game/wtoai/*.das` 到 `game.vromfs.bin`。
2. **启动 `aces.exe` 的固定参数**：
   - 必须携带：`-forcestart -skip_pkg_validation -nobeac -crashpad-disable-upload --nosteam`。
3. **禁止在仓库中写入凭据**：
   - 遵循 `GIT.md` 规范，不在任何被跟踪文件中记录密码、Token 等敏感信息；远端连接配置通过 `scripts/wt-remote.ps1` 与 SSH 密钥管理。
4. **修改 `.das` 后必须跑三层验证**：
   - `npm run typecheck` → `node --test packages/patcher/src/ground-ai/ground-ai-scripts.test.ts`（含 `daslang.exe`）→ `node scripts/wt-test-engine-compile.mjs --kill-existing --keep-running`（删除 `cache/das_ast_x64_rel.bin` 强制 `aces.exe` 冷编译并校验 `.clog`）。

---

## 2. 本阶段已完成的工作

### 2.1 后端服务迁移至局域网服务器（`<REMOTE_HOST>`）
- 将 WTOffline 服务端迁移部署至局域网 Linux 服务器 `<REMOTE_HOST>`（`<LAN_HOST>`，systemd **用户**服务 `wt-offline.service`，无需 sudo）。
- 停止服务器上占内存的 Minecraft 服务释放内存。
- 新增 Windows 侧隧道与远端运维脚本 `scripts/wt-remote.ps1`（支持 `connect / disconnect / status / remote-status / remote-restart / remote-logs`），将 `127.0.0.1:27015` 转发至远端 `27015`。
- **服务端部署方法**（本轮查清并实际使用，此前文档未记录）：
  - 应用目录 `/home/<REMOTE_USER>/wt-offline/app` **不是 git 仓库**，是工作区 `upstream/WT-Offline-official` 的一份普通拷贝；服务直接用 Node（`/home/<REMOTE_USER>/wt-offline/node/bin/node`，v24.24.0）运行 `apps/server/src/cli.ts` 源码，**无需构建**，拷文件后重启即可。
  - 单元文件：`/home/<REMOTE_USER>/.config/systemd/user/wt-offline.service`；数据目录 `/home/<REMOTE_USER>/wt-offline/data`（含调参覆盖 `tuning/ground-ai.jsonc`：`lineupWeights.spaa = 0.70`）；服务只监听 `127.0.0.1:27015`，客户端一律走 SSH 隧道。
  - 部署步骤：逐文件哈希对比确认差异 → 远端备份 → 上传 → 远端校验哈希 + `node --check` + `node --test` → `systemctl --user restart`。
  - 注意：本地工作区文件是 **CRLF**（`core.autocrlf=input` 但磁盘上带 CR），服务器上全部是 **LF**，上传前要 `tr -d '\r'`，对比哈希时两边都要先去掉 CR。
  - `ssh <REMOTE_USER>` 偶发 `Connection timed out during banner exchange`，是瞬时现象，重试即可（地址没有漂移：`<LAN_HOST>`，ARP `<MAC_ADDRESS>`）。
  - 重启服务会断开客户端连接，游戏会自动重连回机库。

### 2.2 地面 AI 防堆叠与人群疏散
- 引入人群密度感知与 `WTO_BHV_DISPERSE` 行为，解决 AI 坦克在窄口和出生点堆叠互顶问题。
- 涉及文件：
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_crowd_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_behavior_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_tactics_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_traffic_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_nav_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_unstick_common.das`

### 2.3 高级房 AI 默认使用钢针（APFSDS）
- **根因排查**：
  1. 服务端配弹未优先选择高穿深 APFSDS；
  2. 原生 DLL `local_mp_bot_tank_ammo.c` 中存在结构体/槽位布局问题；
  3. 地面 AI 脚本 `wto_select_next_shell` 在 `!wantSoft` 时直接提前 `return`，导致未主动切换到最高穿深钢针。
- **修复与部署**：
  - `upstream/WT-Offline-official/apps/server/src/battle/bot-tank-loadouts.ts`（及新增单测 `bot-tank-loadouts.test.ts`）
  - `upstream/WT-Offline-official/apps/server/src/game-data/datasets/tank-bot-ammo.ts`
  - `upstream/WT-Offline-official/native/wto-net/src/local_mp_bot_tank_ammo.c`（修正 `eastl::vector` 与 6 槽位空 `weapon_name` 布局）
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_primary_weapon_common.das` & `wto_ai_specs_common.das`（识别 `apds_fs` / `isApfsds` 并优先选择最高穿深钢针）
  - 服务端改动已同步部署至 `<REMOTE_HOST>` 并重启生效。

### 2.4 防空 AI（分体防空阵地 + 单体防空车）系统性修复
通过反汇编 `aces.exe`（`2.63.0.15`）及解析多局 `.clog`，逐一查明并修复了以下 4 类底层问题：

1. **LocalMP 玩家槽位 AI 雷达无法展开 / 无 RWR 信号（核心根因）**：
   - `GroundModel` 出生时 `useSearchRadar = false`、`SensorArray.powerMode = 0`。
   - `IGroundModel::set_search_radar_enabled(true)`（`0x140501710`）与 `GroundModel::update`（`0x1404a2abf`）均检查 **`test byte ptr [unit + 0x58], 4`**（`URF_LOCAL_CONTROL`）。
   - LocalMP 玩家槽位 AI 角色位为 `ROLE_REMOTELY_CONTROLLED_AUTHORITY = 0x02`（无 bit 4），导致 `set_search_radar_enabled(true)` **只置位布尔标记就直接 return，从未触碰 `SensorArray`**！
   - **修复**：同时调用 `*gm |> set_search_radar_enabled(true)` 与 **`*unit |> changeSensorPowerModeByCond(false)`**（`0x140c1b800 -> 0x1410b49b0`，无 bit-4 门控，直接推进 `SensorArray::setPowerMode(1)` + `URF_AUTHORITY (0x02)` 网络同步，启动 `RadarDeployController` 展开天线）。
   - **避坑约束**：
     - 永不调用 `changeSensorPowerModeByCond(true)` 关雷达（全部分体防空雷达 BLK 收到 `event:"disable"` 后会进入 `antennaParking` 软锁，且忽略 `event:"enable"`）；
     - 分体防空 FCS 在 `WTO_SSAM_SEEK_SITE` 行进期不强开雷达，需在 `WTO_SSAM_DEPLOYING` 停稳 `>= 1.0 s`（大于 `parkRadarByVelocity` 的 `lowVelLagTime = 0.75 s`，如 `uk_sky_sabre_fcs` 的 `highVelSpeed = 2.3 m/s`）后再开启。

2. **分体防空发射车不发射导弹**：
   - `380mm_aster_30_user_cannon.blk` 等武器 BLK 自带高达 `3000 m` 的 `aimMinDist`（Buk-M3 为 `1500 m`），此前传入 `-1.0` 导致近距盲区；
   - `maxNumAttackersPerTarget = 1` 在 `findBestAirTargetB_filter`（`0x140412866`）中触发保守拒发（原版 `sam_site_*` 均为 `0`）；
   - `set_check_visibility_target(true)` 会被多普勒盲速/扫描间隙的逐帧位图过滤挡掉。
   - **修复**（`wto_ai_split_sam_common.das`）：`wto_ssam_configure_launcher` 改为 `maxNumAttackersPerTarget = 0`、`maxNumAttackersPerTargetGroupIdx = -1`、`set_check_visibility_target(false)`、`aimMinDist = 400.0`；`trackers` 仅放 FCS、`detectors` 留空（避免 `SamSiteData::canUseSearchRadar` 关掉一体化火控雷达）；`SPLIT_SAM_ACTIVE` 遥测新增 `airDist` 字段。

3. **单体防空车（如铠甲 `ussr_pantsyr_sm_sv`、红旗-11 `cn_hq_11`）乱动**：
   - `wto_cmd_assign_spaa` 原逻辑按 `tickIdx` 定时及每次开火后在 5 个横向点之间反复换位；
   - `WTO_BHV_DISPERSE` 导致防空车在阵位附近反复 `advance <-> disperse`。
   - **修复**：`wto_ai_commander_anchors_common.das` 改为每车固定选定一个开阔阵位稳守（仅受击且未对空接敌时换位）；`wto_ai_behavior_common.das` 抑制已就位防空车的非卡死分散（`spaaSettled`）。

4. **单体防空车不对空开火**：
   - `wto_yield_air_fire` 原先调用了 `"attack_target"`（仅攻击任务指定目标列表），改为 `"fire_at_will"` + `changeSensorPowerModeByCond(false)`；
   - `wto_sm_handle_spaa` 原先依赖地面炮管 `2600 m` 前向锥体感知且跳过无炮管垂发车，改为直接扫描 `world.units` 全向防空半径（导弹防空 `>= 10 km`、炮防空 `5.5 km`）并原地稳停接敌；
   - `wto_ai_runtime.das` 在出生初始化阶段调用 `wto_fire_prepare_spaa`，展开雷达并将导弹 `aimMinDist` 下调至 `400 m`（弹炮合一车仅改 `TRIGGER_GROUP_SPECIAL_GUN`，保留 30mm 机炮原生射程）。

**实测结论（引出 2.6 的重做）**：
- 上述修复后，**由玩家槽位 bot 驾驶的**防空车仍不稳定：实测中仍有不展开雷达、无 RWR 告警、不攻击玩家的情况。
- **最小实验（已做并移除）**：给 bot 配一辆纯 AI“替身”单位，由替身开机、发射。结论明确：**纯 AI 单位能正常开机并发射**（一局内单体替身 9 枚导弹，Sky Sabre 电池经替身雷达发射 4 枚）。即瓶颈在“玩家槽位”这个身份，而不在雷达/火控参数。
- 堆积问题：开局配额（每队 2–4 辆）+ 原生“第 4 次出场强制 SPAA”规则（无上限）+ 替身，使一局防空车从 8 辆涨到 23 辆，且都挤在后方。

### 2.5 编译与引擎契约防回归测试体系
- 新增 `upstream/WT-Offline-official/packages/patcher/src/ground-ai/ground-ai-scripts.test.ts`（现 18 个用例）：
  - 静态引擎契约检查（`%game.utils.utils_common` 依赖、`WTBulletSet.bullet[i]` 指针类型、`no_global_heap` 结构体禁 `string` 等）；
  - 分体防空、单体防空、钢针选择、人群分散不变量断言；
  - 调用真实 `daslang.exe` 跑 `compile_check.das` + 3 个负向引擎桩陷阱测试（防止其他模型误写不兼容 API）。
- 新增真机冷编译验证工具：
  - `upstream/WT-Offline-official/packages/patcher/src/ground-ai/engine-compile-check.ts`（含 `.clog` XOR 密钥提取与解码、`game.vromfs.bin` 热补丁、AST 缓存清理、日志编译断言）
  - `upstream/WT-Offline-official/packages/patcher/src/ground-ai/ground-ai-engine-compile.test.ts`（未设 `WTO_TEST_REAL_ENGINE=1` 时跳过）
  - `scripts/wt-test-engine-compile.mjs`（CLI 入口）

### 2.6 防空改为脚本部署的纯 AI 单位（“方案乙”，已部署、待实测）
**根因**：玩家槽位 bot（BotSystem 单位，`ROLE_REMOTELY_CONTROLLED_AUTHORITY`，无 `URF_LOCAL_CONTROL`）永远不会跑传感器与 AI 火控；而用 `createEntity("tank+unit_init_params")` 生成的纯 AI 单位会——原版 `game/es/sam_sites.das` 就是这样创建它的 FCS 的。**与其修 bot，不如换掉 bot**：陆战历史里不再给 bot 分防空车，改由脚本开局直接生成纯 AI 防空。

**三段改动**：

1. **服务端**（仅陆战历史生效：`isInitialSpaaBattle` = 非 PvE + `difficulty === 'realistic'` + `requiredClass === 'tank'` + 有 `groundMode`）：
   - `battle-ranks.ts`：`selectCustomBots(..., scriptAirDefence)` 为真时，bot 坦克池剔除 `exp_SPAA`；防空车单独选入 `spaaTanks`，只用来喂脚本的候选名单。
   - `battle-mission-settings.ts`：`wtoBotSpaa` 置空（原生的开局配额与“第 4 次出场强制 SPAA”随之失效）；`customBots` 新增 `wtoAirDefCountA/B`（每队开局数量 2–4）、`wtoAirDefNamesA/B`（候选车型，含分体防空 FCS 主车、不含从属发射车）、`wtoAirDefTicketCost`（`AIR_DEF_TICKET_COST`，当前 `0`）。
   - `battle-spaa-pool.test.ts`：13 个用例覆盖上述行为。
2. **原生 DLL** `native/wto-net/src/local_mp_ground_ai.c`：新增 mission action **`wtoAirDefPlan`**，把 `customBots` 里的 `wtoAirDef*` 从 `g_local_mp_mission_settings + LMP_MIS_OFF_CUSTOM_BOTS` 写回请求块（daScript 读不到 MissionSettings，只有原生库读得到，这是既有 `wtoGroundAiScriptReady` / `wtoNav` 等动作的同一条通道）。
3. **脚本**：
   - **新增** `wto_ai_spawn_common.das`：生成纯 AI 单位的公共部分。每个落点先对真实地图碰撞做探测（向下射线取真实地面高度与坡度 `norm.y >= 0.88`，再按车体大小在中心、四角、四边中点共 9 点探足印，高差 `<= 0.6 m`），并有开天检测（`wto_spawn_sky_score`，避免卡在墙里/屋顶下）。`wto_spawn_unit` 以 `"tank+unit_init_params"` 创建、只对空（`targetAir=true`、`targetGnd=false`）。
   - **新增** `wto_ai_air_defence_common.das`：读计划 → 算编成（优先分体阵地，每队最多 2 个，其余单体）→ 在己方一侧的疏散防空线上选阵位（分体阵地靠后/居中，单体靠前；间距 分体 `250 m` / 单体 `150 m` / 混合 `120 m`，离出生点 `160 m`、离占领点 `200/80 m`、离敌方 `1200/700 m`）→ 开局 6 s 部署 → 每秒复核（车辆偏离阵位 `> 8 m` 用 `teleportToPos` 拉回）→ 损失后 45 s 在新阵位补充，每队最多 2 次，**在场数量永不超过开局数量**。上限：全场 16 个单位、每队 2 个分体阵地。
   - `wto_ai_split_sam_common.das`：支持“脚本生成的阵地”（电池 `site = true`：`wto_split_sam_deploy_site`、`wto_split_sam_tick_sites`、`wto_split_sam_site_dead`），雷达车同样由脚本生成；bot 驱动的老流程保留给其他模式。
   - `wto_ai_runtime.das`：接线（`wto_airdef_tick`、`wto_split_sam_tick_sites`）；管线与物理 tick 跳过脚本托管的单位。
   - `wto_ai_twin_common.das`：**已删除**（实验代码）。
   - 模拟器桩 `native/wto-ai-sim/das/engine/Unit.das`：补 `teleportToPos`。

**踩过的坑（务必记住）**：
- 真机里 `datablock_load_cached` / `datablock_for_each_block` 在模块 **`app`**，用它们的模块必须 `require app`；**模拟器桩查不出这个错误**，只有真机冷编译才报 `module app is not visible`。
- `no_global_heap` 下结构体不能有 `string` 字段，字符串只能经回调传递；`variant` 是关键字不能当参数名；`min` / `max` 只接受 2 个参数（三个量用嵌套）。
- 原生 DLL 用 `native/wto-net/build.ps1` 单独构建（**不是**被禁止的全量 `wt.ps1 build`）。

**验证状态**：
- `npm run typecheck` 通过；全部 TS 测试 87 项：86 通过 / 1 跳过（真机冷编译用例）/ 0 失败；契约测试 18/18；模拟器 `compile_check` 通过；真机冷编译 PASS（`2026_12_27_00_06_49__39728.clog`），游戏加载正常（`wto_ws.log`：`21 of 20 LocalMP modules installed`、`ground AI script ready`）。
- 服务端 4 个文件已部署到 `<REMOTE_HOST>`（远端校验哈希一致，服务器上 `battle-spaa-pool` 测试 13/13），服务已重启。
- **尚未进局实测**（见第 4 节 P0）。本机没有导航包/场景，无法跑模拟器对战回归。

**回滚点**：
- 服务端原文件：`<REMOTE_HOST>:/home/<REMOTE_USER>/wt-offline/backups/app-20261227-001545/`
- 旧 DLL：`<REPO_ROOT>\runtime\backups\native\wto_ws.dll.20261227-000349.bak`（该目录被 `.gitignore` 忽略）
- 当前已部署 DLL：437248 字节，sha256 `bdf1151bed9ad1e292974fffbb879baf27bf681b8f96b85874dba87e579a5987`


### 2.7 防空单元候选洗牌与分体优先（2026-12-27 00:45，已部署、待实测）
- 服务端 `battle-mission-settings.ts`：`initialSpaaNames` 每局对每个国家的防空候选独立 Fisher-Yates 洗牌，再按原有国家轮转顺序拼回 `wtoAirDefNamesA/B`；`battleMissionSettings` 新增可选随机源参数（测试注入，生产默认 `crypto.randomInt`）。同国家同权重段不再固定取前几款；多分体系统（如美 SL-AMRAAM + NASAMS、日 Type 81 TANSA + Type 03 Chu-SAM）按随机顺序出现。
- 脚本 `wto_ai_air_defence_common.das`：`wto_airdef_composition` 改为分体优先，`WTO_AIRDEF_MAX_BATTERIES` 2→4，本局名额（2–4）有多少分体候选就填多少，剩余名额才给单体；增援仍沿用原车型。
- 验证：`npm run typecheck` 通过；`battle-spaa-pool.test.ts` 14/14；`ground-ai-scripts.test.ts` 18/18（新增分体优先断言）；真机冷编译 PASS（`2026_12_27_00_45_05__53344.clog`，仅更新 `wto_ai_air_defence_common.das`，新 aces PID 53344，`wto_ws.log` 已显示 ground AI script ready）。
- 部署：`<REMOTE_HOST>` 服务端文件已备份到 `/home/<REMOTE_USER>/wt-offline/backups/app-20261227-004429/`，更新的 `battle-mission-settings.ts` 与 `battle-spaa-pool.test.ts` 已上传（LF，远端哈希一致，远端测试 14/14），`wt-offline.service` 于 00:44:49 重启（MainPID 694601，本地健康检查一致），随后脚本热补丁客户端重启并冷编译通过。
- 仍待实测：新一局陆战历史 .clog 核对 AIRDEF_PLAN names 是否随机且分体优先、每队最多 4 个阵地时索敌/发射是否正常。
- 2026-12-27 01:04 修复「防空单元不生成」：新客户端两局（`00_45_05__53344.clog`）只有 `AIRDEF_OPEN`、`planned=0`；<REMOTE_USER> 服务端 matching-out 里 `wtoAirDefCountA/B` 有值但 `wtoAirDefNamesA/B` 为空。根因：`scriptAirDefence` 模式下 `customBots.tanks` 已剔除 SPAA，`initialSpaaNames` 仍从 `tanks` 反查国家，查表全空。修复：`battle-ranks.ts` 的 `CustomBotsPool` 新增同序 `spaaPool`（带 `country`），`initialSpaaNames` 改从 `spaaPool` 取国家；单测改为真实 `scriptAirDefence=true` 形态并断言 `allowedTanks` 无 SPAA。本地+远端测试 14/14（battle 合计 19/19）；三文件重新部署（上一版备份 `/home/<REMOTE_USER>/wt-offline/backups/app-20261227-004429/`），服务 01:04:04 重启，MainPID 697904，健康检查 pid 一致。真实目录 top 阵容抽池自检 `spaaPool` 非空带国家。新一局待实测。
- 2026-12-27 01:20 新增防回归测试（`battle-spaa-pool.test.ts`，14→18 项）：① 生产形态（`scriptAirDefence=true` 且 `allowedTanks` 无 SPAA）下两队 `wtoAirDefNamesA/B` 均非空、全候选用完不丢不重、双方只能拿本阵营国家；② 同一国家 5 候选 80 局洗牌后集合不变、顺序出现多种且两个分体系统先后可变；③ 一侧无候选时不串用对方；④ 真实提取目录（顶级权重 34–40）集成用例，缺少数据时自动跳过。已做回退验证：临时还原旧的 `tanks` 查国家写法时 5 项断言失败，恢复修复后本地 18/18 通过；远端上传后 17 通过 + 1 跳过（远端无提取目录）。

### 2.8 顶级房现代防空密度与编成（2026-12-27 01:33，已部署、待实测）
- **实测问题**：01:17 对局（玩家 mrank 39，窗口 36–42，敌方苏联/日本/法国、己方中国/瑞典）中敌方 `count=4` 但只有 2 个候选（`ussr_pantsyr_sm_sv`、`fr_samp_t_fcs`），实际只部署 1 分体 + 1 单体；己方同样 1 分体 + 1 单体。原因是 36–42 窗口内顶级现代防空候选每国极少，日本为 0。
- **用户需求**：只做**顶级房（mrank ≥37）**且只要**现代防空**，不要把冷战防空车塞进来；敌方每局必须有 1 个分体防空，编成为「1 分体 + 若干单体」或「2 分体 + 若干单体」（最多 2 个分体）。
- **服务端改动**（仅陆战历史 + 顶级房生效）：
  - `battle-ranks.ts`：新增 `MODERN_AIR_DEFENCE_MIN_MRANK = 34`（34 及以上为现代防空，排除 Type 81/ADATS/FlaRakRad/2S6 等冷战或旧式防空）、`TOP_TIER_AIR_DEFENCE_MIN_MRANK = 37`、`isTopTierAirDefenceBattle(playerMrank)`、`modernSplitSamCountries()`。顶级房脚本防空候选改为从参战国的**全部现代 SPAA/分体 FCS 主车**（mrank 34..max）选取（`pickScriptAirDefenceSource`/`pickModernAirDefenceSource`），不再受玩家 ±3 窗口下界 36 限制；从属发射车仍按 `parts` 引用排除；非顶级房沿用原窗口逻辑不变。
  - `battle-coalitions.ts`：新增 `ensureEnemyModernAirDefenceCountry()`。顶级房若敌方阵营没有任何「有现代分体 FCS 主车的国家」（例如中国+以色列），把敌方一个国家（优先非玩家本国；且不碰玩家阵营国家）随机替换为分体能力国家，并同步 `countryAllies/Axis`、置 `symmetricTeams=false`；已有分体国家或无可替换时不动。
  - `battle-matchmaker.ts`：`enqueue` 先按 `isInitialSpaaBattle && isTopTierAirDefenceBattle(playerMrank)` 修复敌方阵营再选 `customBots`；`rollInitialSpaa(pick, topTierPlayerTeam?)` 在顶级房把**敌方**初始数量固定随机在 3–4（己方仍 2–4）；`buildLaunchPlan` 调用时传入 `coalitions.playerTeam`。
- **脚本编成改动**（无原生 DLL 变更）：`wto_ai_air_defence_common.das` 的 `WTO_AIRDEF_MAX_BATTERIES` 恢复为 2，`wto_airdef_composition` 改为 `batteries = min(min(count / 2, WTO_AIRDEF_MAX_BATTERIES), haveB)`、`singles = min(count - batteries, haveS)`，缺口补足仍封顶 2 个分体。效果：敌方 3 单位 → 1 分体 + 2 单体；敌方 4 单位 → 有 ≥2 分体候选则 2 分体 + 2 单体，只有 1 个分体候选则 1 分体 + 3 单体；不会再多到 4 个分体。
- **新测试**（`battle-spaa-pool.test.ts`，18→23 项；本地 battle 28 项）：① 顶级房 fixture（mrank 34–37 现代车 + mrank 28–33 冷战诱饵）只返回现代候选、包含窗口下 34/35 现代车、排除 Cold War 与发射车、两队名单精确匹配；② 34 级以下保留旧窗口逻辑；③ 敌方无分体国家时的替换逻辑（混合/非混合阵营、不替换玩家本国/玩家阵营国家、已有分体国家不动）；④ 顶级房敌方 3–4 / 己方 2–4 的 `rollInitialSpaa` 边界；⑤ 真实目录顶级房（center 39/窗口 36–42）只含 `mrank ≥34`、包含 mrank 34/35 车、排除 ADATS；`ground-ai-scripts.test.ts` 更新 `WTO_AIRDEF_MAX_BATTERIES=2` + 半分配公式 + 补足封顶断言。
- **验证**：`npm run typecheck` 通过；本地 battle 28/28；`ground-ai-scripts.test.ts` 18/18（含 daslang）；远端 `node --check` 通过，远端 `battle-spaa-pool.test.ts` 23 项 22 通过 + 1 跳过（无提取目录）；`wt-test-engine-compile.mjs --kill-existing --keep-running` PASS（`2026_12_27_01_32_34__53552.clog`，coldCompile=true，仅更新 `game/wtoai/wto_ai_air_defence_common.das`，新 aces PID 53552；`wto_ws.log` 01:33:06 `ground AI script ready`）。
- **部署**：备份 `/home/<REMOTE_USER>/wt-offline/backups/app-20261227-013035/`；4 文件（`battle-ranks.ts`、`battle-coalitions.ts`、`battle-matchmaker.ts`、`battle-spaa-pool.test.ts`）LF 上传，哈希一致；`wt-offline.service` 2026-12-27 01:31:40 重启，MainPID 702621，健康检查 `{"app":"wto-server","pid":702621}` 一致；客户端已重连。
- **待实测**：再打一局顶级房陆战历史，解最新 `.clog` 核对 `AIRDEF_PLAN`：敌方 names 应只含现代车（无 `jp_type_81_tansam_fcs`/`us_adats_bradley` 等）、`count` 3–4；若敌方阵营原为无分体组合，应已换成含分体国家；`batteries`/`singles` 按上面公式。

### 2.9 弹炮一体防空不发射导弹（2026-12-27 02:12，脚本已热补丁、待实战验证）
- **现象**：顶级房 Pantsir SM-SV（`ussr_pantsyr_sm_sv`）每局只打 30mm 机炮，遥测 `missiles=0`、`ammo` 恒定 1404（2×702 发机炮弹），补位车同样不发导弹。
- **根因**：脚本用 `createEntity("tank+unit_init_params")` 生成防空车时**没有设置** `setting__bullets` / `setting__bulletsCount`。原版 `nuclear_escalation` 的 `airfields.blk` 会为每辆防空车显式传入弹药选择与数量；不传时引擎只给主炮默认装填，`special` / `WeaponPilons` 导弹组为空。Pantsir SM-SV 的导弹全部在 `WeaponPilons` 中，`commonWeapons` 只有 4 门 30mm 机炮；Pantsir S1、PGZ-625、FK-2000 等则把导弹放在 `commonWeapons` 的 `triggerGroup=special`。
- **修复**（`wto_ai_specs_common.das` + `wto_ai_spawn_common.das`，仅客户端脚本）：新增 `wto_specs_hybrid_arming`：解析车体 blk 的 `commonWeapons` / `WeaponPilons` / `modifications`；若同时存在主炮与 `special` 导弹组或 `WeaponPilons`，则自动取一个 HE 机炮弹药模组（`*_HE`，如 `30mm_2a38_HE`）和导弹弹药（`special` 组传空名沿用默认弹，`WeaponPilons` 取预设名，Pantsir SM-SV 选 `170mm_57e6m_aam`），用 `using()` 构造引擎 `StringList`/`IntList`，在生成时写入 `setting__bullets` 与 `setting__bulletsCount`（机炮弹 9999、导弹按 blk `bullets:i`，由引擎封顶）。模拟桩 `native/wto-ai-sim/das/engine/ecs.das` 补充 `StringList`/`IntList` 与 `using()` 重载以匹配真机编译。
- **验证**：`node --test packages/patcher/src/ground-ai/ground-ai-scripts.test.ts` 18/18；`node scripts/wt-test-engine-compile.mjs --kill-existing --keep-running` PASS（`2026_12_27_02_10_31__11312.clog`，coldCompile=true，更新 `game/wtoai/wto_ai_spawn_common.das`、`game/wtoai/wto_ai_specs_common.das`）。
- **待实测**：进一局顶级房，解最新 `.clog` 核对 Pantsir SM-SV 的 `AIRDEF_UNIT` 遥测应出现 `missiles=1`、导弹挂点弹药/总 `ammo` 不再恒定 1404（应为 1416 左右并随发射下降）；若日志出现 `Cannot find modification block ... for bullets` 则需调整弹药名。

---

## 3. 工作区改动文件清单（均尚未 `git commit`）

### 已修改（Modified）
- 服务端与原生：
  - `upstream/WT-Offline-official/apps/server/src/battle/battle-ranks.ts`
  - `upstream/WT-Offline-official/apps/server/src/battle/battle-matchmaker.ts`
  - `upstream/WT-Offline-official/apps/server/src/battle/battle-mission-settings.ts`
  - `upstream/WT-Offline-official/apps/server/src/battle/battle-spaa-pool.test.ts`
  - `upstream/WT-Offline-official/apps/server/src/battle/bot-tank-loadouts.ts`
  - `upstream/WT-Offline-official/apps/server/src/game-data/datasets/tank-bot-ammo.ts`
  - `upstream/WT-Offline-official/native/wto-net/src/local_mp_bot_tank_ammo.c`
  - `upstream/WT-Offline-official/native/wto-net/src/local_mp_ground_ai.c`
- 地面 AI daScript：
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_behavior_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_commander_anchors_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_commander_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_commander_corridors_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_crowd_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_fire_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_nav_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_order_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_primary_weapon_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_runtime.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_specs_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_split_sam_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_tactics_actions_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_tactics_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_traffic_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_types_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_unstick_common.das`
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_weak_point_live.das`
- 引擎模拟桩（收紧以对齐真机 `aces.exe`）：
  - `upstream/WT-Offline-official/native/wto-ai-sim/das/engine/ecs.das`
  - `upstream/WT-Offline-official/native/wto-ai-sim/das/engine/IGroundModel.das`
  - `upstream/WT-Offline-official/native/wto-ai-sim/das/engine/PropsManager.das`
  - `upstream/WT-Offline-official/native/wto-ai-sim/das/engine/Unit.das`
  - `upstream/WT-Offline-official/native/wto-ai-sim/das/engine/Weapon.das`
  - `upstream/WT-Offline-official/native/wto-ai-sim/das/engine/game/utils/utils_common.das`

### 新增未跟踪（Untracked）
- `HANDOVER.md`（本文档）
- `scripts/wt-remote.ps1`
- `scripts/wt-test-engine-compile.mjs`
- `upstream/WT-Offline-official/game-ai/ground/wto_ai_air_defence_common.das`
- `upstream/WT-Offline-official/game-ai/ground/wto_ai_spawn_common.das`
- `upstream/WT-Offline-official/apps/server/src/battle/bot-tank-loadouts.test.ts`
- `upstream/WT-Offline-official/packages/patcher/src/ground-ai/engine-compile-check.ts`
- `upstream/WT-Offline-official/packages/patcher/src/ground-ai/ground-ai-engine-compile.test.ts`
- `upstream/WT-Offline-official/packages/patcher/src/ground-ai/ground-ai-scripts.test.ts`

---

## 4. 待办与下一步接手清单

### 优先级 P0：实测一局陆战历史并分析 `.clog`
方案乙三段（服务端 / DLL / 脚本）全部已部署，**还没有进过一局**。请玩家打一局陆战历史，然后解码最新 `.clog`（用 `packages/patcher/src/ground-ai/engine-compile-check.ts` 导出的 `extractClogKey` + `decodeClog`；上一轮的临时解码脚本在 `<TEMP_DIR>`，可能已被清理），按下面的标记逐项核对：

| 日志标记 | 看什么 |
| --- | --- |
| `WTO_AI\|AIRDEF_OPEN`、`AIRDEF_PLAN` | 每队 `count` / `batteries` / `singles` / `names`。**没有 `AIRDEF_OPEN`** 说明计划没送到：查服务端 `customBots` 是否写了 `wtoAirDef*`、DLL 是否为新版（`wto_ws.log` 应有 `21 of 20 LocalMP modules installed`） |
| `WTO_AI\|AIRDEF_DEPLOY`（每辆一条，带坐标） | 每队实际部署数、分散度、是否都在己方一侧；`AIRDEF_NO_POST` = 找不到阵位 |
| `WTO_AI\|AIRDEF_FIX` | 引擎放偏被拉回的次数；结合截图看有没有穿模 / 卡地 |
| `WTO_AI\|AIRDEF_UNIT` | `search=1`（雷达开机）、`ammo` 是否递减、`missiles=1`（是否发射） |
| `WTO_AI\|SPLIT_SAM_SITE_DEPLOY`、`SPLIT_SAM_ACTIVE … \|site=1` | 脚本生成的分体阵地是否绑定成功、开机、发射 |
| `WTO_AI\|AIRDEF_LOST`、`WTO_AI\|AIRDEF`（`reinforceLeft`） | 损失后补充是否 45 s 后发生、是否封顶（每队 2 次），在场数是否从不超过开局数 |

同时请玩家确认：局内**不再出现 bot 的防空车车体**；开飞机时是否有 RWR 告警、是否被攻击；打掉纯 AI 防空车是否**计入击杀**（未验证）。

### 待用户决策
1. **防空车被击毁是否扣票**：`AIR_DEF_TICKET_COST` 当前为 `0`（`battle-mission-settings.ts`）。
2. **其他模式**（街机 / 全真 / PvE）未走新流程，仍是原来的 bot 防空车逻辑（替身已移除，bot 驱动的分体阵地在这些模式下不会有替身雷达）。是否也要改，待定。

### 若实测异常的定向排查线索
**不要猜测**，先解码 `.clog`：
1. 计划为空（`AIRDEF_PLAN` 的 `count=0` 或没有 `AIRDEF_OPEN`）：在服务器日志（`journalctl --user -u wt-offline.service`）确认该局是陆战历史；在 `wto_ws.log` 确认 DLL 已加载；核对 `customBots` 块。
2. 找不到阵位（大量 `AIRDEF_NO_POST`）：调 `WTO_AIRDEF_*_GAP_M` / `*_CLEAR_M`（`wto_ai_air_defence_common.das`），先看是不是地图太小或出生点离占领点太近。
3. 部署了但不开机 / 不发射：对照 2.4 的雷达与发射车参数（`changeSensorPowerModeByCond(false)`、`aimMinDist`、`maxNumAttackersPerTarget`）；再对比单位模板——`wto_spawn_unit` 用的是 `tank+unit_init_params`（只对空），原版 `sam_sites.das` 的 FCS 用 `tank+sam_site_unit+unit_init_params`（带 `aimer_custom_setting`、`sam_site__owner` 等组件），必要时让脚本生成的雷达车改用原版模板。
4. 车辆卡地 / 穿模：看 `AIRDEF_FIX` 的 `from`/`to` 坐标，核对 `wto_spawn_ground_ok` 的探测范围（`WTO_SPAWN_FOOTPRINT_STEP_M = 0.6`）。

### 优先级 P1：实测验证通过后整理 Git 提交
确认实测无误后，按 `GIT.md` 规范拆分为干净的 commits（注意检查 `git diff --cached` 不含任何临时文件或敏感信息）：
1. `chore: add remote tunnel helper for <REMOTE_HOST>`
2. `feat: prioritize APFSDS ammo for high-tier ground bots`
3. `fix: add crowd dispersion to prevent ground AI stacking`
4. `fix: stabilize SPAA/SAM positioning, radar deployment, and air fire control`
5. `test: add daScript contract, daslang, and real-engine compile checks`
6. `feat: field air defence as script-deployed mission AI in Ground RB`

### 优先级 P2（已排队，待批准）
- 无导航网格时的坦克可达性判断（本机无导航包，目前无法做模拟器对战回归）。

---

## 5. 常用命令速查

```powershell
# 1. 类型检查 + daScript 契约与 daslang.exe 回归测试（18 项）；全部 TS 测试为 87 项（86 通过 / 1 跳过）
Set-Location '<REPO_ROOT>\upstream\WT-Offline-official'
npm run typecheck
node --test packages/patcher/src/ground-ai/ground-ai-scripts.test.ts

# 2. 热补丁 game/wtoai/*.das + 清除 AST 缓存 + 真机 aces.exe 冷编译校验并保持运行
node <REPO_ROOT>\scripts\wt-test-engine-compile.mjs --kill-existing --keep-running

# 3. 仅校验最近一份 .clog 是否有 daScript 编译错误（不重启游戏）
node <REPO_ROOT>\scripts\wt-test-engine-compile.mjs --latest-clog

# 4. 原生 DLL 单独构建（不是全量 wt.ps1 build）并部署到私有副本；部署前先备份旧 DLL
powershell -NoProfile -ExecutionPolicy Bypass -File native\wto-net\build.ps1      # 输出 build\native\wto_ws.dll
copy build\native\wto_ws.dll <GAME_COPY>\win64\wto_ws.dll

# 5. 管理远端 <REMOTE_HOST> SSH 隧道与服务状态
pwsh -NoProfile -File <REPO_ROOT>\scripts\wt-remote.ps1 status
pwsh -NoProfile -File <REPO_ROOT>\scripts\wt-remote.ps1 connect
pwsh -NoProfile -File <REPO_ROOT>\scripts\wt-remote.ps1 remote-status
pwsh -NoProfile -File <REPO_ROOT>\scripts\wt-remote.ps1 remote-logs

# 6. 服务端部署（详见 2.1）：去 CR 后 scp，远端校验，重启用户服务
#    tr -d '\r' < 本地文件 > 暂存文件；scp 暂存文件 <REMOTE_USER>:/home/<REMOTE_USER>/wt-offline/app/<相对路径>
ssh <REMOTE_USER> 'cd /home/<REMOTE_USER>/wt-offline/app && sha256sum <文件…> && /home/<REMOTE_USER>/wt-offline/node/bin/node --check <文件.ts>'
ssh <REMOTE_USER> 'export XDG_RUNTIME_DIR=/run/user/$(id -u); systemctl --user restart wt-offline.service; sleep 6; systemctl --user is-active wt-offline.service; ss -tlnp | grep 27015'

# 7. 检查本地 27015 隧道端口
netstat -ano | Select-String ':27015\s+.*LISTENING'
```
