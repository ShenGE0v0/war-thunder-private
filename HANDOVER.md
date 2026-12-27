# 战争雷霆离线服（WTOffline 2.63.0.15）工作交接文档

- **更新时间**：2026-12-27 23:11 (UTC+8)
- **工作区根目录**：`<REPO_ROOT>`
- **当前分支 / 基线**：`main`（2026-12-27 晚审查提交前基线 `b58682a chore: harden ignore rules for runtime data and credentials`；审查通过后已把剩余改动提交，工作区应为干净状态，最新提交见 `git log -1`）
- **当前运行状态**（维持未动，待下一位模型接手）：
  - 本地后端：本机运行 `apps/server/src/cli.ts --game <GAME_COPY> --data <REPO_ROOT>\runtime\data --port 27015`（PID `34460`，2026-12-27 21:45:00 启动，`/_wto/health` HTTP 200；`flight-model-presets` **v4** 已按新归档重提取（13076 files，含全部 32 个 `*_wto_top_mix` 混挂预设）；2026-12-27 晚审查修正 ARM 计数后数据集升为 **v5**，需重启服务端自动重建缓存，当前运行进程仍持旧 v4 缓存（见 2.28）；日志 `runtime/tmp/rtb-diag/server-mixfix.out.log` / `.err.log`）
  - 远端后端：`<REMOTE_HOST>`（`<LAN_HOST>`）上 `wt-offline.service` 为早期 2.8 部署，本次 2.18–2.23 均运行在**本机** `127.0.0.1:27015` 服务端
  - 游戏客户端：`<GAME_COPY>\win64\aces.exe`（PID `31908`，2026-12-27 22:20:43 由 `scripts\wt-test-engine-compile.mjs --kill-existing --keep-running` 重启，当前在主菜单；最新冷编译 PASS：`2026_12_27_22_20_43__31908.clog`，`coldCompile=true`，37.5 s，已同步 `game/wtoai/wto_ai_interceptor_common.das`；**SEAD/攻击机已通过 `WTO_SEAD_ENABLED=false` 暂时隐藏**，制空机波次不受影响）
  - 已部署原生与数据资产：
    - `<GAME_COPY>\win64\wto_ws.dll`：SHA-256 `764e47eb4bfd73414acea09186e46dd0c52e39932e486096cdd1a529785f9649`（含 `wtoInterceptPlan`、`wtoSead*` 与 `airBounds` 地图边界透传；部署前旧 DLL 备份 `runtime/backups/native/wto_ws.dll.pre-airbounds-20261227.bak`，旧 SHA-256 `ab23784279a72edffb0d4354e2841f099b94766b8c1f71fa99f4dee759c7e882`）
    - `<GAME_COPY>\aces.vromfs.bin`：合并版 SHA-256 `c8545f7f3a44bbe6f77b0df04b95acc2dae27b0f695fe0dde68f2bd667837be1`（20,851,437 B；Patch A 2.13 小目标档 + Patch B `wtoInterceptorBot` + Patch C `wtoInterceptorRtbBot` + Patch D `wtoSeadBot` + Patch E 32 个顶级机 `*_wto_top_mix` 混挂预设；顶层行为树 `53 -> 56`；部署前旧包备份 `runtime/backups/aces.vromfs.bin.pre-mixfix-20261227.bak`）
    - `<GAME_COPY>\win64\wto_ws.cfg`：已追加 `nav.dir=` 指向官方签名导航包 `map-nav-2026.12.08\maps`
  - 原始回滚备份：`<REPO_ROOT>\runtime\backups\aa-small-targets\aces.vromfs.bin.orig`（SHA-256 `d8a2d96d00d98e4a6de56e25f2eced05081bbe553e2234406a273dbff68753b8`，未改动）
  - 2026-12-27 晚代码审查时复核：本地服务端 PID `34460` 仍健康（`/_wto/health` HTTP 200）；`aces.exe` PID `31908` 已不在运行；复测前需按第 1 节固定参数重新启动客户端。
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

### 2.10 单辆防空后置到己方出生点后方/侧后方（2026-12-27 12:32，客户端脚本已热补丁、待实战验证）
- **实测问题**：玩家反馈单辆防空阵地太靠前，容易被敌方地面推进直接打死。复核 `2026_12_27_11_36_25__39892.clog`（avg_falklands）：己方与敌方出生点相距约 1.64 km；旧公式把单辆防空放在出生点前方约 426–640 m；`sw_eldenhet_98` 的初始车及两次补位分别在 t=116、241、333 s 被毁，阵亡时最近敌军已到约 99 m；敌方 `il_spyder_aio` 等单辆防空也在相近前出位置被击毁。
- **根因**：`wto_airdef_nominal` 对单辆防空使用 `depthFrac = 0.34 / 0.26 / 0.40` 的前出比例，并钳制最小 400 m、最大 1600 m；小图上 400 m 下限就直接把它们推到占领点附近。补位也沿用前出比例，`place` 甚至可能更靠前。
- **修复**（仅 `upstream/WT-Offline-official/game-ai/ground/wto_ai_air_defence_common.das`）：
  - 新增独立后排搜索 `wto_airdef_find_rear_post`：围绕己方出生点按 `180 / 260 / 360 / 500 m` 四圈、每圈 24 个方向找点；起始方向背对敌方，按沿敌方向的前出深度 `depth` 主导评分（`-depth * 100 - rad * 0.1 + skyScore`），取最靠后且满足地形、开阔天空、出生点/占点/敌出生点净空、阵地间距与友军占地的点。
  - 补位按 `place & 3` 旋转 15°，并通过 `avoidPos/avoidM` 避开旧阵位 `lost.pos`（单车间距 150 m），不再向前推进。
  - `wto_airdef_find_post` 对 `WTO_AIRDEF_SINGLE` 优先走后排搜索，全部失败时才回退旧的 nominal 公式，避免部署失败；分体防空（电池）选点与补位不变。
- **验证**：`npm run typecheck` 通过；`node --test packages/patcher/src/ground-ai/ground-ai-scripts.test.ts` 18/18（含 daslang 编译桩）；`node scripts/wt-test-engine-compile.mjs --kill-existing --keep-running` PASS（`2026_12_27_12_31_46__27592.clog`，PID 27592，coldCompile=true，35.0 s，更新 `game/wtoai/wto_ai_air_defence_common.das`）。
- **待实测**：下一局解日志看 `AIRDEF_DEPLOY` 的 `x/z`：单辆防空应位于己方出生点后方/侧后方约 180–500 m；补位不再回到同一点；同时观察是否出现大量 `AIRDEF_NO_POST`（若地图边界使后排全不可用，会回退旧公式并仍部署）。
- **待讨论：受损未死不收车**：当前 `wto_airdef_update_units` 只在 `tu == null || !tu.isAlive` 时调用 `wto_airdef_lost`，且 `wto_airdef_apply_single` 设置 `gm.moveSys.inactive = true`，所以单辆防空本来就是固定阵位；被击伤但未阵亡（例如 11:36 日志中 `0xcc409 il_spyder_aio` 在 t=222–227 承受 149 次命中/约 12050 伤害后仍 `alive=1`）会一直保留 `u.alive` 并占用该槽位，不会自动收车或触发补位。
- **待确认方案**：用 `destroyEntity(eid)` 主动收回失去战斗力的单辆防空并调用 `wto_airdef_lost`，让 45 s 后补位；需要先和用户确认判定条件（关键模块/武器瘫痪才收，还是任意明显受损即收，或血量阈值），避免一擦伤就换车；同时确认是否只对单辆或分体 FCS 也适用。参考原版 `nuclear_escalation.das` 已用 `destroyEntity` 清理占位残骸。

### 2.11 防空车补维修工具包与灭火器（2026-12-27 12:56，客户端脚本已热补丁、待实战验证）
- **问题**：玩家问防空 AI 会不会自己修车；实测/代码核对发现原版维修系统仍会运行，但现代防空车 blk 的 `repairParts` 只把车轮等标为 `modRequired:no`，关键模块默认需要维修工具包。原版核战 `airfields.blk` 的每辆防空车都带 `tank_tool_kit`、`manual_extinguisher` 并写入 `unit_params__modList`；我们的 `wto_spawn_unit` 只写了弹药列表，`unit_params__modList` 为空，所以雷达/武器/火控等无法自动修，起火时维修还会被 `unit.isBurn` 打断（缺灭火器）。
- **修复**（`upstream/WT-Offline-official/game-ai/ground/wto_ai_spawn_common.das`）：新增 `wto_spawn_apply_mods(var init : ComponentsInitializer)`，用 `StringList` 写入 `tank_tool_kit`、`manual_extinguisher` 到 `unit_params__modList`；`wto_spawn_unit` 的两个 `createEntity` 分支都调用它（固定/补位防空车一致）。分体防空 FCS 与发射车都走同一生成器，自动获得两件改装。
- **验证**：`npm run typecheck` 通过；`node --test packages/patcher/src/ground-ai/ground-ai-scripts.test.ts` 18/18（含 daslang 编译桩；首次因 `init` 需为 `var` 失败，修正后通过）；`node scripts/wt-test-engine-compile.mjs --kill-existing --keep-running` PASS（`2026_12_27_12_53_49__38564.clog`，PID 38564，coldCompile=true，31.2 s，更新 `game/wtoai/wto_ai_spawn_common.das`）。
- **待实测**：下一局打坏一辆 AI 防空车后，观察 `[REPAIR]` 日志/`AIRDEF_UNIT`：静止时应自动灭火（消耗 `manual_extinguisher` 次数）并修雷达、武器、火控等模块，几十秒后恢复对空开火；若日志出现 `Cannot find modification block ... for tank_tool_kit/manual_extinguisher` 则需按车型调整改装名。

### 2.12 分体防空发射车反导门控修复（2026-12-27 13:18，客户端脚本已热补丁、待实战验证）
- **用户实测**：真实对局中单辆防空会对来袭导弹攻击，分体防空的发射车不会攻击。
- **机制核对**：原版防空车 blk（如 Pantsir S1 `targetMsl:b=yes` + 按 `velRange`/`massRange`/距离筛选的 `targetPriority`，导弹优先级可到 500）与引擎反导火控支持拦截来袭导弹/炸弹；单辆防空脚本保持雷达常开 + `set_unit_attack_type(unit, "fire_at_will")`，索敌和开火全交原版。分体发射车原由 `wto_ssam_tick_active` 门控：仅当 `world.units` 中有敌方 `isAir` 且进射程、并通过 3 s 反应/10 s 冷却后才设 `fire_at_will`，否则设 `dont_aim`；导弹不是 Unit、不进脚本快照，纯导弹/ARM 来袭时发射车始终 `dont_aim`。11:36 日志佐证：`fr_samp_t_fcs` 在 t≈324.5 s 仍 `radar=1|alive=2|ammo=16|air=0|allow=0`，约 1 秒后被弹药 `0xd2803` 命中，完全没有尝试拦截。
- **修复**（`upstream/WT-Offline-official/game-ai/ground/wto_ai_split_sam_common.das`）：`wto_ssam_tick_active` 去掉 `allowNewShot || guiding` 门控，绑定且存活的发射车统一 `set_unit_attack_type(lu, "fire_at_will")`，让原版 `targetMsl`/`targetPriority` 与 `set_sam_site` 通道决定目标与发射；保留 FCS 开机、FCS 阵亡时 `wto_ssam_unbind_and_silence`（解除绑定并静音全部发射车）、发射车全毁则 FCS `dont_aim` 降级逻辑；`reacted/cooled` 仅保留作遥测，`allow` 固定输出 1。
- **测试**：`packages/patcher/src/ground-ai/ground-ai-scripts.test.ts` 在分体 SAM 用例新增断言：`wto_ssam_tick_active` 内发射车必须为 `fire_at_will`、不得再出现 `dont_aim` 或 `allowNewShot || guiding` 门控。
- **验证**：`npm run typecheck` 通过；`node --test packages/patcher/src/ground-ai/ground-ai-scripts.test.ts` 18/18 通过（含 daslang 编译桩）；`node scripts/wt-test-engine-compile.mjs --kill-existing --keep-running` PASS（`2026_12_27_13_16_42__40452.clog`，PID 40452，coldCompile=true，32.3 s，更新 `game/wtoai/wto_ai_split_sam_common.das`）。
- **待实测**：下一局顶级房用 ARM/高速导弹打分体防空阵地，观察 `SPLIT_SAM_ACTIVE` 中 `allow=1` 且 `ammo`/`missiles` 是否随来袭导弹下降、发射车是否尝试发射/开炮拦截；同时留意去掉脚本 3 s 反应/10 s 冷却后是否出现过早、过量耗弹，必要时再补脚本级节流（但不能重新卡死反导）。
- **2026-12-27 13:33 实战观察（`2026_12_27_13_16_42__40452.clog`，已回机库；原始战斗约 191–729 s）**：
  - 玩家驾驶 F-35A（eid `0x168802`，对局中切换控制，阵营 army 2）攻击 army 1 的防空阵地；army 1 初始分体为 Sky Sabre `0x45802`（2 发射车）和 IRIS SLM `0x46402`（2 发射车），另有单辆 `0x47002 sw_nomads`、`0x47402 cn_hq_11`；army 2 为 Type 03 `0x47802`、SAMP/T `0x48402`（无敌机，全程未开火）。
  - 修复已生效：所有存活的敌方分体发射车均保持 `allow=1|radar=1|site=1`，无一条 `allow=0`；Sky Sabre 16 发全部打空（16→0，首发射 t=265 s，最后一发 t=530 s）；IRIS 原车在 t=331/341 s 打 4 发（16→12），t=347.74 s 被 F-35A 的 `off=0x168802` 伤害击毁（FCS 63 个部位、合计约 10016 伤害，`AIRDEF_LOST`），增援车 `0xb5803` 于 t=393.33 s 部署，又将 16 发打空（t=518–650 s）。三车合计 36 发；其中 32 发发生在脚本 `air=0`（最近敌机 11–26 km）时，证明发射车已不再被脚本快照/射程门控卡住，原版火控可自主开火。
  - 拦截证据（**2026-12-27 13:50 更正，之前“0 命中”是漏读 HUD 的误判**）：`WTO_AI|HIT` 只记录 `EventUnitDamage` 的 Unit 受伤，导弹拦截弹药不会记在防空车/发射车 eid 上；游戏 HUD 的 `TextKillReport` / `hud_mp_ui_message` 才记录击落。整局 HUD 显示 **5 发 AGM-88G 全部被分体击落**：Sky Sabre 发射车在日志 494.95 / 542.21 / 680.09（sim≈340.9 / 388.1 / 526.0 s，166mm CAMM）击落 `weapons/us_agm_88g/short` 3 发；IRIS SLM 发射车在日志 779.31 / 812.89（sim≈625.2 / 658.8 s，`us_iris_t_sl`）击落 AGM-88G 2 发。另有 Sky Sabre 在日志 433.20（sim≈279.1 s）击落 LocalTester 的 AH-64E；单辆 `sw_nomads` 在日志 831.54（sim≈677.4 s，AIM-9X Block 2）击落 LocalTester 的 F-35A；IRIS 在日志 870.91（sim≈716.8 s）击落 LocalTester 的 MQ-1。
  - Sky Sabre 雷达车在 t=536.49/537.06 s 受约 5200 伤害但未死、仍存活到结束；两套敌方分体最终均存活但 `ammo=0`。单辆 `sw_nomads` 打 2 发（4→2，t=668/713 s）、`cn_hq_11` 打 1 发（8→7）。用户说明这局只用反辐射导弹测分体，已证实分体反导可用；之前“0 拦截/未达到可用反导效果”结论作废。
  - 车辆 blk 核对：Sky Sabre、IRIS SLM、SAMP/T 的 launcher blk 均带 `targetMsl:b=yes` 与含 `isUnit:b=no` 导弹类的 `targetPriority`（如 Sky Sabre：vel 250–1200、mass 460–750、priority 1000 等）；实测分体成功拦截 AGM-88G 5 发。小弹种/滑翔弹是否可拦需按下面质量档继续实测。
  - 日志/分析产物：`runtime/tmp/battle-1318-decoded-wtoai.log`（仅 `WTO_AI|` 行）、`runtime/tmp/watch-battle-1318-decoded.mjs`、`runtime/tmp/analyze-battle-1318.mjs`。注意 `.clog` 是 128 字节周期 XOR 混淆（`BUILD` 魔数，XOR 密钥在 `win64/aces.exe`），不能直接按纯文本读取。
  - 后续核对（2026-12-27 13:40，用户说明只测了反辐射导弹）：分体 launcher blk 的 `targetMsl` 均为 yes，但小弹种覆盖不同。Sky Sabre / IRIS SLM 的 `targetPriority` 有 `massRange 30–150 kg, vel 120–700 m/s` 档；SAMP/T、Type 03、Buk-M3、NASAMS、Type 81、Crotale NG 的非 Unit 档最低质量为 80 kg（80–1500 kg，SAMP/T 另有 180–750 kg 档）。实测游戏内质量：AGM-179 JAGM 53.3 kg、AGM-114 45.1 kg、Brimstone 50 kg（低于 80 kg，只有 Sky Sabre/IRIS 这类有 30–150 kg 档的系统会在表内考虑）；GBU-53 92.5 kg、GBU-39 121.6 kg、Spice 250 130 kg、JDAM/Hammer/JSOW/Grom 253–598 kg 则多数系统在质量档内。本局已实测 AGM-88G（467 kg）被分体击落 5 发；AGM-179/GBU-53 等更小弹种尚未实测，实际拦截还取决于雷达发现（RCS）与原版火控。提取文件在 `runtime/tmp/aa-target-inspect/`。

### 2.13 分体防空补 30–150 kg 小口径目标档（2026-12-27 13:55，已安装待实测）
- **需求与方案**：用户希望分体防空在雷达发现小口径制导弹药时尝试拦截、保护队友。只给缺少低质量档的发射车补目标优先规则，不改雷达 RCS/探测距离，也不改已有低质量档的 Sky Sabre、IRIS-T SLM。
- **目标档位**：从 Sky Sabre `166mm_camm_user_cannon` 克隆，并确认 IRIS-T SLM `180mm_IRIS_T_SL_user_cannon` 两档一致，追加到每个真实 `Weapon` 块：
  - 档 1：`isUnit:b=no, massRange 30–150 kg, velRange 120–700 m/s, groundRangeRange 0–200 m, altRange 5–10000 m, distRange 0–20000 m, priority 400`
  - 档 2：同档 1，`groundRangeRange 0–1000 m, priority 300`
- **实际改动文件（8 个 launcher blk，9 个真实 Weapon，共新增 18 条 targetPriority）**：
  - `fr_samp_t_launcher.blk` / `it_samp_t_launcher.blk`：`380mm_aster_30_user_cannon` 17→19
  - `jp_type_03_chusam_launcher.blk`：`320mm_type_03_user_cannon` 17→19
  - `jp_type_81_tansam_launcher.blk`：`160mm_sam_1c_slave_launcher_user_cannon` 6→8
  - `sw_nasams_launcher.blk` / `us_nasams_launcher.blk`：`178mm_nasams_user_cannon` 3→5
  - `us_sl_amraam_launcher.blk`：`178mm_sl_amraam_user_cannon` 3→5，以及 `127mm_aim_9x_user_cannon` 3→5（两个真实 Weapon 都补）
  - `ussr_buk_m3_launcher.blk`：`360mm_9m317m_user_cannon` 17→19
- **补丁脚本**：`scripts/wt-patch-aa-small-targets.mjs`，只读 `--input`，`--dry-run` 或 `--output` 输出独立 archive，不覆盖输入；读回新包校验文件列表、每个 Weapon 的规则计数、原有规则和参考文件不变，以及输出磁盘哈希。
- **回退准备**：
  - 原始备份：`runtime/backups/aa-small-targets/aces.vromfs.bin.orig`（20,647,713 bytes，SHA-256 `D8A2D96D00D98E4A6DE56E25F2ECED05081BBE553E2234406A273DBFF68753B8`）
  - 2.13 阶段产物：`<GAME_COPY>\aces.vromfs.bin` 为小目标补丁包（20,691,518 bytes，SHA-256 `3CD22DB03403992E7496EB29647F68AFCF0437C3614D1547AABC213573D87340`；后续已被 2.26 的合并包取代，见第 1 节）
  - Manifest：`runtime/backups/aa-small-targets/manifest.json`
  - 回退脚本：`scripts/wt-rollback-aa-small-targets.mjs`
- **验证结果**：
  - `node scripts\wt-patch-aa-small-targets.mjs --input runtime\backups\aa-small-targets\aces.vromfs.bin.orig --dry-run` 通过；生成补丁包后再读回校验通过。
  - `node scripts\wt-rollback-aa-small-targets.mjs --check` 显示当前 archive 为 `PATCHED`；`--to` 测试复制出的文件哈希与原始 SHA-256 一致。
  - 停原 PID 40452 后替换 archive；`node scripts\wt-test-engine-compile.mjs --kill-existing --keep-running` PASS（`2026_12_27_13_52_38__23764.clog`，PID 23764，coldCompile=true，30.6 s）。解码新日志 4807 行，未见 `tankmodels` / `targetPriority` / `commonWeapons` 解析错误或相关加载失败；仅原有 AOT/DLSS 等环境警告。客户端响应正常并进入机库。
- **回退方法**：
  - 先看状态：`node scripts\wt-rollback-aa-small-targets.mjs --check`
  - 直接恢复：`node scripts\wt-rollback-aa-small-targets.mjs`（默认检查备份哈希，必要时结束 `aces.exe`，恢复原 archive 并再次校验；`--no-kill` 可禁止结束进程）
  - 恢复后重新启动：`node scripts\wt-test-engine-compile.mjs --kill-existing --keep-running`
- **待实测与注意**：
  - 建议对局中让 AI 出 SAMP/T、Type 03、NASAMS、Type 81、SL-AMRAAM、Buk-M3，打 AGM-179 / AGM-114 / 硫磺石等 30–150 kg 小导弹，以及 GBU-53 / GBU-39 等滑翔弹；在 HUD 的 `TextKillReport` / `hud_mp_ui_message` 查 `weapons/...` 被击落，不要只看 `WTO_AI|HIT`（它只记录 Unit 受伤）。
  - 两个新档带 `groundRangeRange 0–200 / 0–1000 m`，本次按原版规则原样复制；若实测只能保护自己附近、无法保护远处队友，再一起讨论是否放宽门槛。另留意小弹是否抢占优先级导致过量耗弹。
  - 仅完成静态/启动验证，还没有小弹实战拦截结果；这 8 个 launcher blk 属于全局载具数据，不只是 AI 脚本行为。

### 2.14 陆战敌方 AI 拦截机：玩家每次固定翼出击生成 1 架（2026-12-27 15:07 实现；首局已实机验证，coopBot 行为树修复待部署）
> **历史记录**：该“玩家出击触发 1 架敌机”状态机已被 2.19 的双阵营自主波次取代，当前代码中已无 `isFixedWing/isHuman` 过滤、`SORTIE_*` 与 `destroyEntity` 清理逻辑。
- **需求**：陆战模式（当前仅陆战历史，沿用 `isInitialSpaaBattle` 路径）玩家每次驾驶固定翼升空，在敌方一侧生成刚好 1 架敌方 AI 战斗机；击落后本次出击期间不补充；玩家落地、换车、阵亡或重新完成一次出击后清理并允许下一次。
- **选机与挂载（服务端）**：
  - `apps/server/src/game-data/datasets/flight-model-presets.ts` 数据集版本升到 **3**，解析挂载 payload 引用的武器 blk（`rocket` 子块）输出 `aamActiveRadar` / `aamInfrared` / `groundStores`；缓存已重新提取（12898 files，约 10 s；1852 个带空空弹预设、84 个干净精确 2+2）。
  - `apps/server/src/battle/bot-aircraft-loadouts.ts` 新增 `selectGroundInterceptorLoadouts`：仅 `exp_fighter`、无对地挂载、主动雷达弹与红外弹各不超过 2；精确 2+2 优先，其次总数/红外优先/改件少，早期年代降级为至多 2 红外或干净机炮默认预设；所需改件保持原版（84 个 2+2 预设 `requires` 均为空）。
  - 新增 `apps/server/src/battle/ground-interceptors.ts`：按敌方国家（`3-playerTeam`）与房间 mrank 窗口筛选常规科技树战斗机（无 `parts`、非金币/礼包/活动/隐藏）；窗口内有 2+2 机则只保留 2+2 机，否则降级到窗口内最佳；无窗口候选时回退到最近战斗机；保留队列顺序。**不写入 `customBots.allowedAircrafts`**，避免原版 BotSystem 另外刷机。
  - `battle-matchmaker.ts` 在陆战历史分支生成 `groundInterceptors` 计划；`battle-mission-settings.ts` 写入 `customBots.wtoInterceptCount`（text）与 `wtoInterceptEntries`（`name|preset|mod1,mod2;...`，text）；`server.ts` 启动时构建 `groundInterceptorLoadouts` 传入匹配器。
- **原生透传**：`native/wto-net/src/local_mp_ground_ai.c` 新增 `wtoInterceptPlan` mission action，从 `customBots` 读取 `wtoInterceptCount/Entries` 并以 `count`（int）+ `entries`（str）回写；只用已有捕获符号，未改 `patches/native/*` 与 `wto_ws.cfg`。
- **客户端脚本**：新增 `game-ai/ground/wto_ai_interceptor_common.das`，在 `wto_ai_driver` 中接线（`wto_ai_runtime.das` 增加 require、`g_intercept` 状态重置、世界 tick 里 `wto_world_refresh` 后调用 `wto_intercept_tick`）。
  - 固定翼识别：`wto_ai_world_types_common.das` 的 `WtoUnitSnap` 新增 `isFixedWing`；`wto_ai_world_refresh_common.das` 对 `isAir` 单位读 `gameData/flightModels/<unit__className>.blk` 的 `fightAiBehaviour`，非空且不为 `helicopter` 即为固定翼（直升机不触发）。
  - 出击状态机：本地人类 `isAlive && isAir && isHuman && isFixedWing` 且未接地（速度 ≤45 m/s 且向下 30 m 射线命中 <6 m 视为接地）即开始一次 sortie；每次 sortie 只在 `spawnedThisSortie=false` 时尝试一次 `createEntity("aircraft+unit_init_params")`；击落（快照中先出现后消失）只记录 `INTERCEPT_DOWN`，不重置 latch；sortie 结束（落地/阵亡/换回车辆或直升机）时对仍存活敌机 `destroyEntity` 并清零 latch。`unit__className`=候选机名，`team`=3-玩家 army，`unit_params__modList`=候选改件；出生在敌方 `get_respawn_points()` 的 `resptype=="aircraft"` 点（回退敌方地面出生中心 +1200 m），机头朝战场中心，首次被快照看到时设置 `fire_at_will` 并用 `flight_model_setVelocityRough` 给 180 m/s 初速（参考原版 `drone_launcher.das`）。
  - 遥测前缀：`WTO_AI|INTERCEPT_READY / SORTIE_START / PLAN / SPAWN / STATE / DOWN / MISSING / DESPAWN / SORTIE_END / FAIL`；`SPAWN` 带机型、preset、mods、候选序号、坐标。
- **验证已通过**：
  - 服务端：`npm run typecheck` 通过；`node --test apps/server/src/battle/ground-interceptors.test.ts apps/server/src/battle/battle-spaa-pool.test.ts` → 当时记录为 **31 pass / 0 fail**（原记录的 `bot-aircraft-loadouts.test.ts` 并不存在，实际测试文件是前两个；2.28 审查时全量 119 项测试的结果见 2.28）；真实缓存抽池脚本 `runtime/tmp/wt-recon/verify-ground-interceptors-real.mjs` 覆盖各权重段（顶级房含 F-16C/F-15C/Su-30SM2/阵风/EF-2000/F-35，低权重按年代降级）。
  - 脚本：`node --test packages/patcher/src/ground-ai/ground-ai-scripts.test.ts` → **19 pass / 0 fail**（含新增 `ground AI interceptor sortie invariants` 静态契约：仅本地人类固定翼触发、每 sortie 仅一次 createEntity、击落不补、sortie 结束 destroy、运行时接线、无 string 状态字段、daslang 编译桩）。
  - 模拟器编译：`build\daslang\bin\daslang.exe -v1syntax -no-module-cache -project native\wto-ai-sim\das\sim.das_project native\wto-ai-sim\das\compile_check.das` → `WTO_COMPILE_CHECK|OK|weak_point+split_sam+runtime`。为编译桩补 `destroyEntity`（`ecs.das`）、新增 `Plane.das` / `FlightModelWrap.das`（仅编译检查用）。
  - 原生：`native\wto-net\build.ps1` 成功；`build\native\wto_ws.dll` SHA-256 `CF7D9603…E87BD`（含 `wtoInterceptPlan` 字符串）。
  - 真机冷编译：`node scripts\wt-test-engine-compile.mjs --kill-existing --keep-running` → PASS，coldCompile=true，`.clog` `2026_12_27_15_12_31__43500.clog`（PID 43500，32.3 s，`game/wtoai/wto_ai_interceptor_common.das` 已同步；含 `INTERCEPT_PRESENT` / `INTERCEPT_NOT_FIXEDWING` 诊断日志与 sortie 提前结束时清理尚未进快照的 pending 敌机）。`wto_ws.log`：`21 of 20 LocalMP modules installed`、`ground AI script ready (ownMovement=1; stock tankBot disabled)`。
- **已部署状态**：
  - 本地服务由 `wt.ps1 stop/start` 重启，当前 PID **3012**（`127.0.0.1:27015` 健康）；`flight-model-presets` 使用缓存 v3。
  - 原生 DLL 已从本次构建部署到 `<GAME_COPY>\win64\wto_ws.dll`；旧 DLL（SHA-256 `E96E4FA0…B07FD`）备份在 `runtime\backups\native\wto_ws.dll.pre-intercept-20261227-150256.bak`。
  - `game.vromfs.bin` 已由热补丁脚本加入 `wto_ai_interceptor_common.das` 等修改；`aces.vromfs.bin` 未触碰，仍是 2.13 小目标档补丁版。
- **回退方法**：先 `pwsh -NoProfile -File scripts\wt.ps1 stop` 并结束 `aces.exe`；把备份 DLL 拷回 `game-copy\win64\wto_ws.dll`；回退相关源码改动（至少 `wto_ai_runtime.das` 的 require/调用）后重新跑 `wt-test-engine-compile.mjs --kill-existing --keep-running` 与 `wt.ps1 start`。仅回退 DLL 而不回退服务端时，脚本拿不到 `wtoInterceptPlan`，不会生成敌机（`INTERCEPT_FAIL|empty_plan`）。
- **日志核对工具**：`node runtime\tmp\wt-recon\wt-intercept-log-check.mjs 3` 会解码最近 N 份 `.clog` 并只打印 `INTERCEPT_*` 行、`wto_ws.log` 尾部和最新 `*.matching-out.json` 是否含 `wtoIntercept*`（已验证解码通道：旧实战日志含大量 `WTO_AI|` 行）。另已扫描 237 份原版关卡 blk：其 `armada` 的 `weapons`/`bullets*` 全部为空，原版任务 AI 机没有可参考的非空预设写法，`setting__weapons=<preset>` 仍只能靠实机确认。
- **首次实机结果（2026-12-27 15:19，对局 `2026_12_27_15_12_31__43500.clog` / matching-out `000129`）**：
  - 服务端计划正常：`customBots.wtoInterceptCount=14`，14 个候选全部核对为干净精确 2+2（ARH=2、IR=2、groundStores=false、mods 空）。
  - 玩家（su_35s，army=2）在 t=193.283 首次升空：`INTERCEPT_SORTIE_START` 后同帧恰好一次 `INTERCEPT_SPAWN`（eid `0x11d402`，army=1，`ef_2000a`，`f_2000a_default`，idx 0/14，敌 air spawn `(2291.2,1240.1,1592.8)`）；引擎日志确认 `aircraft+unit_init_params` 创建成功（`[UNIT ECS] completed unit creation type:0 name:ef_2000a`、`delayed:0`）。
  - 初速生效：1 秒后速度 179 m/s，随后 9 秒内从 179 线性衰减到 169 m/s、高度 1240→1217 m，**全程直线无机动**；11.66 秒后 `INTERCEPT_DOWN`，引擎死亡日志 `killed by: ussr_pantsyr_sm_sv ... REASON_KILLED_BY_GROUND_AAA`——被玩家方脚本部署的防空车击落，并非玩家击杀。本次 sortie 内没有第二次 `INTERCEPT_SPAWN`。
  - 结论：生成/挂载请求/初速/存活跟踪/击落不补链路已实机通过；但 `aircraft+unit_init_params` 未带行为树，飞机只是按初速直线滑行，不会主动交战。源码已补 `init |> set("unit_params__behTreeName", "coopBot")`（原版 `ailist.blk` 的自主战斗机树：`findUnit(searchForAir, onlyMissionTargets=no, radius=2000)` → `fighterAttackFighter`；`missionFighter` 依赖任务 target anchors，不适用）。sim 编译与 19 项脚本测试已通过，**尚未热补丁/冷编译到客户端**（玩家当时仍在战斗中，不能中断）。下次客户端重启后需重测：观察 `INTERCEPT_STATE` 是否爬升/转向、是否开火；另需观察玩家方防空 AI 是否会在交战前秒杀该敌机（本次 11.7 s 被 Pantsir 击落），必要时再调整出生位置或对 AI 的目标可见性。
 - **第二局实机结果（2026-12-27 15:45 左右，同一 `43500.clog` 的 `avg_finland` 对局）**：玩家为 army=1，在 wall≈2251.54（t≈286.65）驾驶固定翼升空，生成 army=2 敌机 `j_15t`（`j_15t_default`，idx 7/21，eid `0x7d809`），初速约 178.9 m/s，仍直线无机动，6.26s 后 `INTERCEPT_DOWN`；因客户端未部署 `coopBot`，表现与首局一致。另记录了首局后段第二架 `saab_jas39c_thailand`（eid `0x161c04`，`INTERCEPT_SPAWN` t=443.34，`INTERCEPT_DOWN` t=460.78），以及第二局 `INTERCEPT_DESPAWN` 清理路径可用。
 - **待实机复测（coopBot 修复部署后；前两项已有首局部分证据）**：
  1. 进一局陆战历史、选固定翼（推荐 12.7–15.0 顶级房以覆盖 2+2 候选，如 F-16C/F-15C/Su-30SM2/阵风/EF-2000），先不开飞机时确认无 `INTERCEPT_*` 生成；升空后应出现恰好一次 `INTERCEPT_SPAWN`，随后 `INTERCEPT_STATE` 显示 eid 持续存活、位置/速度变化（验证原生 AirAi 是否接管、初速是否足够）。
  2. **最大风险**：`createEntity("aircraft+unit_init_params")` 生成的任务 AI 机是否自动进入原生 AirAi 并参战未证实。若 `INTERCEPT_MISSING`（8 s 内快照未出现）或出现但不动/下坠/不开火：按 `runtime/tmp/ai-intercept-research/FINDINGS.md` 第 1/9 节试验 `resolve_unit_ecs_template_from_name(name, UnitType.UT_Airplane)+"+unit_init_params"`、`unit_params__behTreeName="missionFighter"` 或加 `+ai_aircraft_pilot+ai_aircraft_helicopter`（只能保飞）。
  3. 挂载：`setting__weapons=<preset>` 是否真的应用 stock 预设未证实（可能需改用 `setting__bullets`/`bulletsCount` 或运行时武器遥测）；目前 `SPAWN` 日志只记录请求的 preset/mods。
  4. 击落逻辑：`INTERCEPT_DOWN` 后本次 sortie 不应再出现 `INTERCEPT_SPAWN`；落地/阵亡/换车应出现 `INTERCEPT_DESPAWN`（若仍存活）；下一次升空才出现新的 `INTERCEPT_PLAN/SPAWN`。击落是否计入玩家 AI 击杀与奖励未证实（纯任务 AI 无 MPlayer，`local_mp_kills.c` 的 `chooseOffender` 解析风险见 FINDINGS）。
  5. 服务端侧核对：新一局 `runtime/data/logs/<session>/*.matching-out.json` 应含 `wtoInterceptCount/Entries`（在 `customBots` 下），且 `allowedAircrafts` 不含拦截机计划；确认脚本日志 `SPAWN` 的 `preset` 与型号符合窗口规则。
  6. 解码 `.clog` 检查 `WTO_AI|INTERCEPT_*` 与 `wto_ws.log` 无崩溃（尤其 `unsortedPlanes` / `0xC0000374`）。

### 2.15 小地图分体防空不生成根因：分体阵位与敌方出生点 1200m 净空冲突（2026-12-27 15:26，已定位、未改逻辑）
- **现象**：`2026_12_27_15_12_31__43500.clog` 对局为 `avg_american_valley` 的 `american_valley_Dom`。t=33.2544 开局部署时 4 套分体（`kind=1`：`it_samp_t_fcs`、`jp_type_03_chusam_fcs`、`uk_sky_sabre_fcs`、`ussr_buk_m3_fcs`）全部打印 `AIRDEF_NO_POST`；全日志 `SPLIT_SAM_*` 为 0 行。单体的 `fr_crotale_ng`、`ussr_pantsyr_sm_sv`、`il_spyder_aio` 正常生成。
- **任务布局来源**：从 `game-copy/mis.vromfs.bin` 解码 `gamedata/missions/cta/tanks/american_valley/american_valley_dom.blk`、`mainareas/american_valley_dom_template.blk` 到 `runtime/tmp/airfield-inspect/american_valley_dom.txt` 与 `american_valley_dom_template.txt`。
- **运行时双方出生点中心（teamSpawnCenter）**：
  - army=1：约 `(2291.2314, 40.1053, 1592.7863)`，即 `t1_tankSpawn02_zone01`。依据：拦截机走 fallback 的出生坐标 `(2291.2314, 1240.1053, 1592.7863)` 正好是 y+1200；且 army=1 单体 `fr_crotale_ng` 落点距该点恰好 360.000m（单辆防空后置环半径）。
  - army=2：约 `(1776.1500, 47.1500, 2503.6001)`，即 `t2_tankSpawn01_zone01`。依据：army=2 单体 `ussr_pantsyr_sm_sv` 与 `il_spyder_aio` 落点分别距该点恰好 360.000m 与 260.000m。
  - 两队出生点中心直线距离仅 **1046.37m**。
- **失败原因（`wto_airdef_post_allowed` 的敌方出生点净空检查）**：分体 `wto_airdef_nominal` 给出名义阵位后，`wto_airdef_find_post` 只检查名义点及半径 40m/90m 两圈共 25 个候选；每个候选都必须距敌方 `teamSpawnCenter` ≥ `WTO_AIRDEF_BATTERY_ENEMY_CLEAR_M = 1200m`。实际计算：

| 分体序号 | 名义点距己方出生点 | 名义点距敌方出生点 | 25 个候选距敌方出生点范围 | 是否可能通过 1200m |
| --- | --- | --- | --- | --- |
| ord=0（各阵营对称） | 182.89m | 902.46m | 813.03–991.99m | 否，全部 <1200m |
| ord=1（各阵营对称） | 272.86m | 829.21m | 740.96–917.80m | 否，全部 <1200m |

- 己方出生点净空（160m）与占领点净空（200m）不是本局主因：ord=0 名义点己方距离 182.89m、ord=1 为 272.86m；四个名义点到最近占领点的距离均 ≥293.7m。`wto_spawn_sky_score` 根本未执行，因为所有候选先在 `post_allowed` 的敌方出生点检查处返回 false。
- 单体防空之所以成功，是 `wto_airdef_find_rear_post` 在己方出生点后方 180/260/360/500m 环上搜索，本局落在 260m/360m 环，距敌方出生点约 1306–1370m，满足单体的 700m 净空。
- **处理决定**：用户已确认采用“正常找不到阵位时直接围绕己方出生点生成完整分体”的兜底，不换单体、不放松净空作为首选项；实现与测试见 2.16。
- **核对脚本**：`runtime/tmp/wt-recon/diagnose-airdef-geometry.mjs`、`infer-spawn-centers.mjs`、`parse-valley-coords.mjs`、`check-airdef-deploy-counts.mjs`。
- **Finland 实机复核（2026-12-27 15:45，对局 `avg_finland` / `finland_conq2.blk`，仍为同一份 43500.clog 的第二局）**：
  - 玩家为 army=1、敌方为 army=2；玩家在 wall≈2251.54（t≈286.65）升空。`INTERCEPT_SPAWN` 记录 `j_15t` 在 `(1127.0519, 1225.724, 422.4807)`，由 fallback y-1200 得 army=2 出生点中心 `(1127.0519, 25.724, 422.4807)`；army=1 中心由两辆单体防空（`ussr_pantsyr_sm_sv`、`sw_nomads`）落在其 260m 后置环且与 `t1_tankSpawn01_zone07` 一致，取 `(1098.79, 1675.44)`。两队中心距离 **1253.278m**。
  - 单辆防空实际生成并存活：army=1 `ussr_pantsyr_sm_sv`（eid `0x3bc08`）与 `sw_nomads`（`0x3c008`），army=2 `cn_hq_11`（`0x3c408`）与 `fr_crotale_ng`（`0x3c808`）；引擎确认 4 辆 `completed unit creation ... result:2`，t=160.26 遥测 `planned=2/alive=2`、全部 `alive=1/search=1`，本局无 `AIRDEF_LOST`。
  - 3 个分体候选仍全部 `AIRDEF_NO_POST`、`SPLIT_SAM_*` 0 条：army=1 `sw_nasams_fcs`（ord0）、`it_samp_t_fcs`（ord1）；army=2 `fr_samp_t_fcs`（ord0）。
  - 几何复核（`runtime/tmp/wt-recon/diagnose-finland-airdef-geometry.mjs`）：仍是 `WTO_AIRDEF_BATTERY_ENEMY_CLEAR_M=1200m` 拦截。ord=0 名义点距敌方 1110.37m，25 个候选（名义点+40/90m 环）距敌方 1021.27–**1199.61m**，最远候选只差 **0.39m** 仍 <1200m，全部被拒（该最远点距己方 137.1m 也 <160m）；ord=1 名义点距敌方 993.18m，候选 904.36–1082.19m 全部 <1200m。名义点到占领点 A 400–568m（>200m），ord=0/1 名义点距己方 195.47/326.81m（>160m），说明仍不是占领点或己方净空问题；敌方净空检查在天空开阔度评分之前直接返回 false。单体防空能生成是因为回退到 260/360/180m 后置环，距敌方约 1428–1485m，满足单体 700m 净空。
### 2.16 分体防空选址兜底：正常失败后在己方出生点周围生成（2026-12-27 16:02，源码已改并通过 sim/契约测试，待客户端部署）
- **用户决定**：分体找不到合法阵位时不换成单体，也不跳过，直接围绕己方出生点生成完整分体系统。
- **脚本改动**（`game-ai/ground/wto_ai_air_defence_common.das`）：
  - 新增 `WTO_AIRDEF_FALLBACK_RINGS = 6`、`WTO_AIRDEF_FALLBACK_ANGLES = 24` 与 `wto_airdef_fallback_radius`（环半径 180/260/360/500/680/880m）。
  - 新增 `wto_airdef_find_spawn_post`：以己方 `teamSpawnCenter[army]` 为圆心，从 `faceDir` 的反方向开始绕 24 个角度搜索；**不使用敌方出生点 1200m 净空检查**。第 0 轮保留 `wto_spawn_ground_ok(army, cand, 3.4, 2.0)`、己方出生点 ≥160m、占领点净空（分体 200m）、已有阵地间距（250m 分体间 / 120m 混合）、存活地面单位 ≥12m、分体天空评分 12m/45m；第 1 轮只保留 dry level ground + 己方 ≥160m + 替换避让，确保严格检查失败时仍能落下。
  - `wto_airdef_deploy`：正常 `wto_airdef_find_post` 失败后仅对 `kind=WTO_AIRDEF_BATTERY` 调用该兜底；成功后打印 `WTO_AI|AIRDEF_FALLBACK|t|army|cls|ord|x|y|z`，后续仍走原有 `wto_split_sam_deploy_site` 部署完整雷达车与发射车；只有兜底也找不到出生点周围可站地面时才打印 `AIRDEF_NO_POST`。
  - 替换时同样会走兜底，并传递 `place / avoidPos / avoidM` 以远离被毁阵地。
- **验证**：`daslang.exe` 模拟器编译 `WTO_COMPILE_CHECK|OK`；`ground-ai-scripts.test.ts` 新增兜底契约断言（使用己方出生点、无 enemy clear、有 ground_ok 与 fallback 日志），19 项全部通过。
- **待部署原因**：截至 16:10，游戏进程 PID 43500 仍处于战斗中，冷编译需结束 aces.exe，暂未推送客户端。下次部署需同时带上拦截机的 `unit_params__behTreeName = "coopBot"` 修改。

### 2.17 防空弹药与补位机制（2026-12-27 16:09，已核对源码）
- **单体防空车（`kind=0`）：有限弹药。**`wto_spawn_unit` 与 `wto_airdef_apply_single` 没有开启阵地补弹（未设置 `gm.rearmOnField`），只生成各车原有载弹量；导弹打光后不会在阵地自动补回，只能靠剩余机炮或重新获得补给。实机遥测示例：`ussr_pantsyr_sm_sv` 约 1416 发（含机炮弹）、`sw_nomads` 4 发、`cn_hq_11` 8 发、`fr_crotale_ng` 8 发。
- **分体防空发射车：阵地自动补弹，接近无限弹药。**`wto_ai_split_sam_common.das` 的 `wto_ssam_configure_launcher` 设置 `gm.rearmOnField.isRearmAllowedByMission = true`，并设置 `gm.rearmOnField.rearmTime = WTO_AI_SPLIT_SAM_REARM_SEC`；默认值来自 `apps/server/tuning/ground-ai.jsonc` 的 `splitSam.rearmTimeSec = 40.0`（调校范围 5–180 秒）。只要雷达车和发射车存活，发射车打空后可按 40 秒配置在阵地自动补回；雷达车本身不发射导弹。
- **车辆补位次数有限。**`WTO_AIRDEF_REINFORCE_MAX = 2` 是每方整队的补车次数上限（不是每辆车），损失后 `WTO_AIRDEF_REINFORCE_DELAY_SEC = 45.0` 秒尝试补位，补完即止。
- **待决策**：当前两类弹药机制不统一；是否把单体也改为阵地补弹，或把分体也改为有限弹药，待用户确认后再改。

### 2.18 官方签名导航包 `map-nav-2026.12.08` 接入（2026-12-27，已部署并实战验证）
- **来源与验签**：从官方发布源 `map-nav-2026.12.08`（`game_versions: ["2.61.0.64"]`）下载 `wtoffline-map-nav-2026.12.08.zip`（`1,144,843,507` 字节，SHA-256 `b5387363bb51dfab76a1b490f5784ae92aaf7d64079aabcd208836bd7963f412`），Ed25519 manifest 签名验证通过。
- **解压与逐文件校验**：安装于 `<RUNTIME_ROOT>\map-nav\2026.12.08\`（剥离顶层 `map-nav/`），包含 `manifest.json` + `maps\*.wtonav`（`57 / 57`）+ `maps\vantage\*.wtovant`（`939 / 939`），共 `997` 个文件逐一通过大小与 SHA-256 校验，临时 `.staging\` 已清理。
- **2.63.0.15 地图指纹比对**：按 `native/wto-nav/wto_nav_runtime.cpp` 逻辑核对 57 张图，`eVER` SHA-1 **完全匹配 `50 / 57`**，不匹配 `7 / 57`（`avg_american_valley`、`avg_ardennes_snow`、`avg_berlin`、`avg_european_fortress`、`avg_netherlands`、`avg_rheinland`、`avg_tunisia_desert`）；`local_mp_nav.c` 对不匹配地图仍正常 `WTO_NAV|LOADED` 加载。
- **配置与备份**：原 `<GAME_COPY>\win64\wto_ws.cfg`（`15266` B，纯 LF，393 行）备份于 `<REPO_ROOT>\runtime\backups\wto_ws.cfg.pre-mapnav-20261227.bak`（SHA-256 `470281ada7872e0a84491ffd35572f00c6acf6dc597df7e0c7fef1dc9b88a42a`）；末尾追加 `nav.dir=` 指向 `map-nav\2026.12.08\maps`（纯 LF，394 行）。
- **实战验证**：`avg_sector_montmedy_snow`（`covers=6323, polys=60692, stations=14747`）、`avg_port_novorossiysk`（`covers=13378, polys=125546, stations=16079, paths=5424, failures=602`）等地图均实测 `WTO_NAV|LOADED` + `VANTAGE_LOADED`。

### 2.19 双阵营高智商空战波次与 20 km 侧翼 BVR 走廊（2026-12-27，已部署并实战验证）
- **需求与架构**：不再等待玩家驾驶固定翼升空；陆战历史双阵营（Allies/Team 1 与 Axis/Team 2）开局独立刷出本方国家 2+2（或年代降级）战斗机，并发每队 2 架，且不再随玩家落地/阵亡销毁。
- **行为树 `wtoInterceptorBot`**：通过新合并补丁脚本 `scripts/wt-patch-aces-combined.mjs` 从原版 `aces.vromfs.bin.orig` 出发，深拷贝 `seekerBot` 为第 54 棵树（保留原版全部 53 棵树与 2.13 小目标档不变）：`outsideBattleField flyToPos.minAlt` 提到 `2000 m`，移除 `ifThenElse` 中的 `fighterAttackGround` 替换为 `3800 m` 巡航 `orbitHere`，加入 `missileLaunch -> releaseCounterMeasures` 反应。
- **服务端与原生透传**：`ground-interceptors.ts` 增加 Fisher-Yates 洗牌与 `GroundInterceptorTeamsPlan`；`battle-mission-settings.ts` 写入 `wtoInterceptCountA/B` 与 `wtoInterceptEntriesA/B`（仍不写入 `allowedAircrafts`）；`local_mp_ground_ai.c` 透传 `countA/B` 与 `entriesA/B`。
- **首轮实测与几何修复**：
  - `2026_12_27_18_19_33__22808.clog`（`avg_sector_montmedy_snow`）：`wtoInterceptorBot` 8/8 主动转向机动、5/8 开火耗弹、触发抛干扰弹，但 `7.5–8.2 km` 直插防空区的出生点导致 9–16 s 全被 SAMP/T 击落。
  - 修复为远防区同侧翼 BVR 走廊（`SYNTH_DIST=16.5 km` 起、`FLANK_OFFSET=11 km`、`MIN_AIR_SPAWN_DIST=15 km`、`alt=2200/2600 m`、`boost=260 m/s`）。
- **第二轮实测验证**（`2026_12_27_19_07_40__50124.clog`，`avg_port_novorossiysk`）：**8/8 全部为纯空战 BVR 互杀（`REASON_KILLED_BY_ENEMY_AIRCRAFT`），0/8 被地面防空击落**；共发射 15 发 AAM、抛出 23 组干扰弹；期间 `su_30sm2` 在空中反导击落 `us_aim_120a_default`，`cn_hq_11` 拦截 1 发 `us_agm_88g` + 10 发 `spike_nlos`。
- **回滚点**：旧 DLL 备份 `<REPO_ROOT>\runtime\backups\native\wto_ws.dll.pre-airwaves-20261227.bak`（SHA-256 `cf7d96034a7b699c…`）。

### 2.20 槽位 8 (`aam`) 精确监控与打光自动返航降落补给闭环（2026-12-27，已部署）
- **引擎二进制实证**（避免误判陷阱）：
  - `parseTrigger` 表（`0x72c8970`）证实空空导弹 `aam` 位于槽位 **`8`**，副油箱 `fuel tanks` 位于槽位 **`10`**，干扰弹位于槽位 **`14`**；
  - 原版 BT 条件节点 `hasWeaponTypes` / `hasGroupWeaponTypes` 仅检查槽位 `[0,1,2,3,4,6]`，**完全测不到 AAM（槽位 8）**。
- **方案与实现**（无需改动服务端或 DLL）：
  - **第 55 棵树 `wtoInterceptorRtbBot`**：顶部 `taxi_and_takeoff`（含起飞后 `stayAtAlt(2200)` + `stayAtSpeed("boostOn")` 防止跌回降落分支）→ `rtb_and_rearm`（`findClosestAirfield(onlyFriendly=yes, findForLanding=yes, radius=100000)` → 两段进近 `2600 m` / `900 m` → `land` → `afterLanding` → `delay(15.0)` → `restore(repair/refuel/rearm=yes)` → `recalculateTree`）。
  - **精确监控与热切换**（`wto_ai_interceptor_common.das`）：为每架波次战机写入确定性 `unit__missionName`（`"wto_air_{army}_{slot}_{seq}"`）；使用 `get_weapons_by_trigger(unit.weap.Weapons, 8)` 精确统计 AAM（已在 `50124.clog` 实证 8/8 精确读到 `aam=4`）。当携弹机（`hadAam=true`）发射完槽位 8 且存活 `>= 5.0 s` 后，通过 `call_mission_action("unitLoadBehTree", ...)` 切入 `wtoInterceptorRtbBot`（`INTERCEPT_RTB`）；补满后切 `REARMED`；通过 `tracedown_normalized` 测真实 AGL `>= 120 m && spd >= 100 m/s` 后切回 `wtoInterceptorBot` 并重设 `fire_at_will`（`INTERCEPT_RELAUNCH`）。
  - 模拟桩 `native/wto-ai-sim/das/engine/Weapon.das` 补充 `get_weapons_by_trigger`。

### 2.21 BVR 来袭导弹规避升级与非对称高低分层进场（2026-12-27，已部署）
- **背景**：`50124.clog` 中 8/8 战机在 37–42 s 的直线对头互射中一换一（多架累计仅转向 3°–8°），用户要求将存活与空战智商提升至 1 分钟以上。
- **`aces.exe` 节点实证**：
  - `releaseCounterMeasures` 仅 3 参数（`flaresReleasePeriod`、`flaresSerieSize`、`flaresSeriesReleasePeriod`，无独立 `chaff*` 参数）且为持续运行节点（返回 `0`），必须置于 `parallel` 内搭配有限时间机动；
  - `fighterAttackFighter` 仅 3 参数（`allowSpeedCheat`、`avoidCollisions`、`ignoreDistance`）。
- **改动**：
  - `wt-patch-aces-combined.mjs` 升级 `wtoInterceptorBot` 与 `wtoInterceptorRtbBot`：移除战斗 `parallel` 内会遮蔽顶层的 `missileLaunch` reaction；顶层新增 `missileLaunch -> setNodeWithName("doMissileEvade")`；`doMissileEvade` 内静音自身 `missileLaunch` 防无限重置计时，并发执行高密干扰弹（`0.12 / 4 / 0.7`）与随机大过载切角机动（`85°`、`extremeElevator=yes`、`2.8–3.4 s` 及 `zigzagSplit`/`roll180Man`/`waveout`）；`doFrontalPanic` 提至 `80°` / `1.6–2.2 s`；`fighterAttackFighter` 显式设 `avoidCollisions=yes`、`allowSpeedCheat=no`。
  - `wto_ai_interceptor_common.das`：槽位错峰 `4 s -> 10 s`，非对称侧翼（Team 1 `10.5 km` / Team 2 `13.0 km`，形成 `2.5 km` 横向错开），高度分层（Slot 0 `1600 m` / Slot 1 `2600 m`），后撤距离 `17.5 / 19.0 km`（距防区 `~20.4–23.0 km`）。

### 2.22 取消空战总上限（40s 补刷）+ 双阵营 SEAD / 反辐射攻击机（2026-12-27，已部署待实战）
- **需求**：取消陆历空战整局总架数上限、被击落后 `40 s` 补刷（保留并发每队 2 战斗机 + 2 SEAD）；双方新增携带反辐射导弹（ARM）与对地制导武器的 SEAD/对地攻击机，优先压制敌方防空车并在打光对地弹药后返航补给。
- **数据与引擎实证**：`aces.vromfs.bin` 共含 **53 个真实 ARM 武器 blk**，精确特征为 `rocket.guidance.radarSeeker.targetSignatureType === "radarIntercept"`（可 100% 区分反舰弹）；顶级房（`mrank >= 34`）**10/10 参战国全部有原版 ARM 预设**；ARM 容器 blk 通过顶层 `container: true` + `blk` 字段指向弹体；AI 动态触发分发器覆盖 `0..18` 全部 19 个触发槽位；`unitAttackTarget` 支持 `object` + 重复 `target` + `attack_type` + `keepDeadUnitsInTargetList`。
- **服务端改动**（本机服务已重启并重建缓存）：
  - `flight-model-presets.ts` 升至 **`version: 4`**，新增 `armCount` / `atgmCount` / `guidedBombCount` / `rocketCount` / `bombCount`，递归穿透 `container: true` 的 `blk`。
  - `bot-aircraft-loadouts.ts` 新增 `selectGroundSeadLoadouts`（`exp_assault` + `exp_fighter`，优先 `armCount >= 2` → 制导 `atgm/gbu` → `rockets/bombs`）。
  - `ground-interceptors.ts` 新增 `selectGroundSead`（窗口内有 ARM 载机则 ARM 优先按国家洗牌轮转，混入 `exp_assault` 制导攻击机，排除金币/礼包/活动机与非 ARM 战斗机）。
  - `battle-matchmaker.ts` / `battle-mission-settings.ts` / `server.ts`：双阵营写入 `wtoSeadCountA/B` 与 `wtoSeadEntriesA/B` 到 `customBots`（不进 `allowedAircrafts`）。
- **原生 DLL 改动**：`local_mp_ground_ai.c` 透传 `seadCountA/B` 与 `seadEntriesA/B`；独立编译部署（SHA-256 `ab23784279a72edffb0d4354e2841f099b94766b8c1f71fa99f4dee759c7e882`，旧 DLL 备份 `<REPO_ROOT>\runtime\backups\native\wto_ws.dll.pre-sead-20261227.bak` SHA-256 `7a734399dfbf67e2…`）。
- **合并补丁 `aces.vromfs.bin`（`53 -> 56` 棵树）**：`wt-patch-aces-combined.mjs` 新增第 56 棵树 **`wtoSeadBot`**（`outsideBattleField minAlt=1500`、`taxi_and_takeoff`、`missileLaunch -> doMissileEvade`、优先 `findUnit(onlyMissionTargets=yes)` 再 fallback `onlyMissionTargets=no`、`fighterAttackGround`/`bombTarget(salvo, carpetBombing=no)`、`orbitHere(2500)`）。合并产物 SHA-256 `aa20e33ef9386560ec5c6c45538a0fdcb299fbf95b378851a912d8108134870c`（`.orig` 未动）。
- **客户端脚本改动**：
  - `DagorDataBlock.das` 补 `add(blk, name, bool)` 重载；
  - `wto_ai_spawn_common.das` 支持可选 `missionName` 写入 `unit__missionName`；
  - `wto_ai_air_defence_common.das` / `wto_ai_split_sam_common.das` 用纯整型 `tagSeq` / `fcsTagSeq` / `launcherTagSeq[4]` 赋予确定性命名 `wto_aa_{army}_{seq}` / `wto_aa_{army}_fcs_{seq}` / `wto_aa_{army}_l_{seq}`（遵守 `no_global_heap` 无 `string` 结构体字段）；
  - `wto_ai_interceptor_common.das` / `wto_ai_runtime.das`：制空机移除 `WTO_INTERCEPT_MAX_TOTAL` 上限、冷却改为 `40.0 s`；新增双阵营各 2 槽 SEAD 波次（无限总量、`40.0 s` 冷却、开局 `65.0 s`、槽位错峰 `12.0 s`、Team 2 错峰 `3.0 s`、后撤 `15.5–17.0 km`、横向 `±3.5 km`、高度 `2400/3000 m`、初速 `250 m/s`、`wtoSeadBot`）；每 `12 s` 调用 `unitAttackTarget` 锁定存活敌方 `wto_aa_*`（全灭后切回 `fire_at_will`）；对地弹药（槽位 `3/4/7/9`）归零且存活 `>= 8.0 s` 切 `wtoInterceptorRtbBot`，补满且 `AGL >= 120 m && spd >= 100 m/s` 切回 `wtoSeadBot` 并立刻重分配目标。
- **验证**：`npm run typecheck` 通过；`ground-interceptors.test.ts` + `battle-spaa-pool.test.ts` + `ground-ai-scripts.test.ts`（含 `daslang.exe` `compile_check.das` + 负面陷阱 A/B/C）**53/53 PASS**；`wt-patch-aces-combined.mjs` 回读校验通过；本地服务端 PID `45152`（`flight-model-presets` v4 重建完成）HTTP 200；真机冷编译 PASS（`2026_12_27_19_47_39__19892.clog`，PID `19892`，解码 24,411 行零 `ailist.blk`/`wtoSeadBot`/`wtoInterceptor*`/`unitAttackTarget`/daScript 报错，已输出 `INTERCEPT_READY|...|unlimited=1`）。
- **回退方法**：先停 `aces.exe` 与本地服务端；恢复 `runtime\backups\native\wto_ws.dll.pre-sead-20261227.bak` → `<GAME_COPY>\win64\wto_ws.dll`；用 `node scripts\wt-rollback-aa-small-targets.mjs` 可一键将 `aces.vromfs.bin` 回滚至 `.orig`；回退相关源码后重跑冷编译与服务端。

### 2.23 `2026_12_27_19_47_39__19892.clog`（`avg_vietnam_hills`）实测验收与 3 个待修 Bug 二进制根因（2026-12-27 20:10）
- **已验证通过项**：
  - **导航包 `avg_vietnam_hills`**：`fingerprint=match`，`covers=12783`, `polys=92697/84253/77081`, `stations=21887`；整局 **`3922` 次寻路仅 `20` 次失败（`0.51%`）**，`avgUs=5351`, `pumpMaxUs=1432`。
  - **2.13 小口径防空补丁首次实证**：`SAMP/T`（`380mm_aster_30`）在 HUD 击落 **45.1 kg `weapons/us_hellfire_agm_114_k_ucav_default/short`**（`t=842.55`）与 `weapons/us_agm_88g/short`（`t=579.17`）；`NASAMS 3` 击落 `weapons/us_aim_120d_ejection_default/short`（`t=425.16`）并实现阵地补弹 `rearmed=3`；`03 式中 SAM` 击落玩家 `AH-64E`，`SAMP/T` 击落玩家 `F/A-18E`/`F-15EX`/`MQ-1`。
  - **BVR `doMissileEvade` + 错峰高低分层阵型**：排除西北角瞬死槽位（Bug #1）后，正常升空的 **19 架**制空机**平均存活 `72.5 s`**（上局 `37–42 s`，范围 `50.7–253.2 s`，**`11/19` ≥ 60 s**），累计转向从 `3°–8°` 升至 **`108°–419°`**，干扰弹消耗 **`10–62` 组**；AI `F-16AM`（`wto_air_1_0_32`）用 `us_aim_120a_default` 击落玩家 `F-35A`（`t=754.81`）。
  - **40 s 无限补刷与防空命名**：共生成制空机 **39 架**（`A1=13`, `A2=26`）、SEAD **25 架**（`A1=10`, `A2=15`），**`INTERCEPT_CAP=0`**；`wto_aa_*` 命名与每 12 s `SEAD_TARGET mode=aa` 分配全程零报错。
  - **分析脚本产物**（本地临时文件）：`runtime/tmp/analyze-19892.mjs`、`runtime/tmp/analyze-19892-deep.mjs`、`runtime/tmp/diag_3bugs*.py`、`runtime/tmp/vh_*.json`。

- **Bug #1：西北角 `REASON_LANDCRASH` 瞬死（`A2/S0` 18/18、`A2/S1` SEAD 8/8）**
  - **实测证据**：`A2/S0` 全部 `18/18` 架制空机出生在 `(-8449..-8823, 1603.78, 18538..19220)`，`spd=0..1`，仅存活 `0.5–0.8 s` 即报 `killed by: (uid 65535), reason = 1, reasonInner = 10` → **`REASON_LANDCRASH`**（无部位受损）；`A2/S1` 全部 `8/8` 架 SEAD 在西北侧 `(-8119..-12647, 543..1781, 4334..11407)` 同样 `REASON_LANDCRASH`。其余 6 个槽位 **`0` 次** `REASON_LANDCRASH`。
  - **关卡与二进制核查**：`levels/avg_vietnam_hills.blk` 中 `mapCoord=[-16384, 16384]`、`aiMapCoord=[-20384, 20384]`、`average_ground_level=800`（blk 第二条覆盖）；原版 `template_vietnam_hills_air_spawns.blk` 中 `t1_air_spawn_hardcore=(13851.7, 2000, -7015.9)`、`t2_air_spawn_hardcore=(-13292.0, 2000, 5752.3)`。合成出生点 `z=+19220` 超出 `mapCoord1.z=16384`，且未按落点真实地形高抬升。
  - **建议修法**（仅改 `wto_ai_interceptor_common.das`）：将合成出生点收敛在距战场中心 `12–15.5 km`（或优先沿原版 `t1/t2_air_spawn_hardcore` 走廊），并用 `tracedown_normalized` 探测落点真实地形高 `groundY`，强制 `pos.y = max(groundY + 1400.0, desiredAlt)`，并在 `INTERCEPT_SPAWN` / `SEAD_SPAWN` 日志打印 `gndY`。

- **Bug #2（核心交接攻关项）：SEAD `0/25` 开火（原版 AI BT 不支持发射槽位 `7` ARM / 槽位 `9` GBU）**
  - **实测证据**：`25/25` SEAD 均加载真实 ARM 预设（`mirage_2000d_rmv_as_37`、`f_2000a_agm_88c`、`f_35a_agm_88g`、`fa_18*_agm_88`、`ef_2000*_agm_88c` 等，均带 `mods=us_arm`），`get_weapons_by_trigger(7)` 精确读到 `atgm=2/4/6`，且每 12 s 正常分配 `SEAD_TARGET mode=aa`；但 **`0/25` 消耗任何导弹、火箭、炸弹或航炮弹药**（`atgm/gbu/rk/bmb/gun` 全程不变，干扰弹正常消耗 `10–35` 组）。如 `wto_sead_1_0_1`（`mirage_2000d_rmv_as_37`，0 机炮/0 火箭/0 炸弹、仅 2 发 AS-37）在南部 `x=-7923..4593, z=-16651..-9365` 兜圈 **`444.1 s`**；Army 1 最近仅逼近敌 AA `4536 m`，Army 2 最近 `8947 m`。
  - **`aces.exe` 2.63.0.15 二进制铁证**：
    - **`fighterAttackGround`**（`vtbl=0x6d05168`, `update=0x8d9ef0..0x8dcfc5`, 辅助 `0x8d8d00`）：`0x8d8e79`（`[rbx+0x50]`）、`0x8da2a5`（`mov edx, 3; call 0xc89930`）、`0x8dbbce`（`[rax+0x50]`）**仅检查并发射槽位 `3`（`rockets`）与航炮**，完全不碰槽位 `7`（`atgm`/ARM）或槽位 `9`（`guided bombs`）；
    - **`bombTarget`**（`vtbl=0x6d05218`, `0x8e01d0..0x8e1bce`）与 **`diveBombTarget`**（`vtbl=0x6d05378`, `0x8e5d00..0x8e88f7`）：使用 `cmp rcx, 5` / `mov edx, 4`，**仅支持槽位 `4`（`bombs`）**；
    - AI BT 工厂（`0x8ac400..0x8ad400`）已全量枚举，无任何发射槽位 `7`/`9` 的节点；AI BT 区（`0x890000..0x8f5000`）唯一读取槽位 `7` (`+0xb0`) 与槽位 `9` (`+0xe0`) 的函数是 `0x8ef9e0..0x8f2720`（`highLevel.cpp`, `'unknown capability type'`，即 `findPlaneInListCapableOf` 筛选条件，非发射节点）；
    - daScript 导出表无 `fire_weapon`/`set_weapon_trigger`（仅有 `get_agm_launch_zone_dist_max` 与 `agm_release_locked_target`）。
  - **两条推进路线（供下一位模型接手）**：
    - **路线 B（主要攻关目标 — 原生真发射 ARM）**：参考地面 `native/wto-net/src/local_mp_atgm_launch.c` 的原生桥接思路，逆向 `aces.exe` 中飞机 `WeaponController` / `IWeaponControl` 与被动雷达导引头（`radarIntercept` / `esm`）的锁定、瞄准与槽位 `7` 发射扳机，在 `wto_ws.dll` 实现 AI 飞机发射 ARM/AGM 的原生桥接（先核实 AI 飞机是否运行 ESM/导引头 tick，并在 `wtoSeadBot` 中引导飞机对准敌方 `wto_aa_*` 雷达源进入射程后由原生桥触发发射）；
    - **路线 A（快速兜底/并存）**：给 SEAD/CAS 机选用含槽位 `3` `rockets` + 槽位 `4` `bombs` + 航炮的预设，立刻走原版 `fighterAttackGround` + `bombTarget` / `diveBombTarget` 俯冲攻击防空车。

- **Bug #3：RTB `wtoInterceptorRtbBot` 绕 `R=11.78 km` 大圆不降落**
  - **实测证据**：本局触发 **4 次 `INTERCEPT_RTB`**（`wto_air_1_0_13` / `1_0_19` / `1_1_25` / `1_1_35`），`0` 次 `REARMED`/`RELAUNCH`（3 架在切换后 0–14 s 被 `us_nasams_launcher` 击落）。存活的 `wto_air_1_0_19`（`f_35a_netherlands`）在 `rtb=1` 下持续 `269 s`（84 个状态点），飞出一个**圆心 `(4460, -3886)`、半径 `rx=11783 m / rz=11781 m` 的正圆**（圆心距 `t1_airfield` `15.4 km`），证实 `rtb_and_rearm` 失败返回后反复跌入顶层兜底 `orbitHere(speed=300, rollFactor=0.2, alt=2600)`。
  - **二进制与关卡核查**：
    - `findClosestAirfield`（`0x8c95f0`, `0x8c9935..0x8c9a11`）与 `findApproachPos`（`0x8d0b80`）**确实共享 `[agent+0x8b8]`**（`airfield*`）；`0x8c99f2` 额外校验非航母机场要求陆地降落标志 `[plane+0x7338+0xa6] != 0`；
    - `template_vietnam_hills_airfields_mid_ranks.blk` 确有双方 3000m 跑道：`t1_airfield=(7650.68, 37.57, 11232.60)`、`t2_airfield=(-12780.60, 34.71, -3343.87)`。
  - **建议修法**：参照原版 `missionTargetEliminator`（L4019–4027），让 `rtb_and_rearm` 中 `findClosestAirfield` 先试 `findForLanding=yes` 失败再回退不带 `findForLanding`，随后直接调用 `land{}`（或将 `findApproachPos -> flyToPos` 放慢并包在失败可直落 `land{}` 的选择器内）；同时在 `INTERCEPT_STATE` 的 `rtb>0` 时追加距己方机场距离遥测，一眼定位失败节点。

### 2.24 Bug #1 修复：原版安全点优先 + 20km 地形/地图边界感知合成回退（2026-12-27 20:53，已部署冷编译，待实机复测）
- **用户决定**：采用方案 C（原版安全出生点 + 地形感知合成回退）；合成首选距战区中心约 `20 km`。`avg_vietnam_hills` 的 `mapCoord` 只有 `±16384`（半幅 16.4km），因此 20km 仍是首选目标，但会先被可玩地图边界拒绝并自动按 1km 收缩到有效范围，不会硬定在越界距离。
- **脚本改动**（`upstream/WT-Offline-official/game-ai/ground/wto_ai_interceptor_common.das`）：
  - 制空机与 SEAD 都先尝试 `get_respawn_points()` 返回的 active `aircraft` 出生点；接受阈值 `15 km -> 12.5 km`，用**原始点**距中心的距离做门槛与“选最远点”排序（侧移前判定），再对 `±700m` 侧移落点（越界/探针失败则回试原始点）做地图边界与地形双重校验。
  - 合成距离常量：制空机 `WTO_INTERCEPT_SYNTH_DIST_M 17500 -> 20000`，SEAD `WTO_SEAD_SYNTH_DIST_M 15500 -> 20000`；槽位距离差 `1500 -> 0`（保留 1600/2600m、2400/3000m 高度分层与侧翼角度差异）。
  - 新增 `WTO_INTERCEPT_SYNTH_MIN_DIST_M` / `WTO_SEAD_SYNTH_MIN_DIST_M = 12500.0`、收缩步长 `1000.0`、地形安全余量 `WTO_AIR_SPAWN_GROUND_CLEAR_M = 1400.0`、探针顶高 `9000.0` / 探测距离 `14000.0`、地图边界内缩 `WTO_AIR_SPAWN_MAP_MARGIN_M = 500.0`。
  - 新增 `wto_air_plan_bounds`：从 `wtoInterceptPlan` 的 `airBounds` 字符串解析 `minX|maxX|minZ|maxZ`；`wto_air_bounds_ok` 用 500m 内缩检查候选是否在可玩地图矩形内；没有边界串的自定义地图则退化为仅地形探测。
  - 新增 `wto_air_spawn_ground_y`（`tracedown_normalized(..., ETF_LMESH | ETF_HEIGHTMAP)` 返回真实地面高）、`wto_air_engine_spawn`（原版点筛选与双重校验）、`wto_air_synth_ring`（20→12.5km 逐级收缩，命中候选高度取 `max(battleCenter.y + desiredAlt, groundY + 1400.0)`）、`wto_air_home_spawn`（所有候选失败时退回己方出生点/战区中心附近，**探针失败返回 false，不再盲生**）。
  - `wto_intercept_spawn_pose` / `wto_sead_spawn_pose` 返回 `bool`；无安全出生点时打印 `INTERCEPT_FAIL` / `SEAD_FAIL` `reason=no_spawn_post` 并跳过创建。日志 `INTERCEPT_SPAWN` / `SEAD_SPAWN` 追加 `gndY=` 与 `src=engine|synth|home`，保留 `distBc=`。
- **地图边界链路（服务端 + 原生 + 脚本）**：
  - `apps/server/src/game-data/datasets/multiplayer-missions.ts`（dataset v6 -> v7）：按 `levels/<level>.blk` 读取 `aces.vromfs.bin` 的 `mapCoord0`/`mapCoord1`，为每个 `MissionHeader` 写入 `mapBounds`。实测缓存重建 `1143ms / 1372 files`，**1144/1144 个任务全部带 `mapBounds`**（`avg_vietnam_hills` ±16384、`avg_finland` ±32768）。
  - `battle-matchmaker.ts` 将 `mission.mapBounds` 带入 `BattleLaunchPlan.airMapBounds`；`battle-mission-settings.ts` 写入 `customBots.wtoAirBounds = minX|maxX|minZ|maxZ`；`native/wto-net/src/local_mp_ground_ai.c` 的 `wtoInterceptPlan` 增加 `airBounds` 字符串透传。
  - 原生 DLL 已重建并部署：`build/native/wto_ws.dll` 与 `<GAME_COPY>\win64\wto_ws.dll` SHA-256 均为 `764e47eb4bfd73414acea09186e46dd0c52e39932e486096cdd1a529785f9649`；旧 DLL 备份 `runtime/backups/native/wto_ws.dll.pre-airbounds-20261227.bak`（`ab237842...`）。
- **验证（三层 + 服务端）**：
  - `npm run typecheck` PASS。
  - `node --test packages/patcher/src/ground-ai/ground-ai-scripts.test.ts`：**19/19 PASS**（含地图边界解析/内缩、原版点原始距离门槛、地形探测、20→12.5km 收缩、+1400m 余量、SEAD 输出、home 探针失败跳过创建等契约断言与 `daslang.exe` 编译桩）。
  - `node --test apps/server/src/battle/ground-interceptors.test.ts`：**12/12 PASS**（新增 `wtoAirBounds` 序列化断言）。
  - 原生构建：`native/wto-net/build.ps1` PASS。
  - 本地服务端已重启：PID `48584`，`/_wto/health` HTTP 200，dataset v7 已重建。
  - 真机冷编译：`node scripts\wt-test-engine-compile.mjs --kill-existing --keep-running` **PASS**，`2026_12_27_20_51_25__54476.clog`，PID `54476`，`coldCompile=true`，34.8 s；`wto_ws.log` 显示 `21 of 20 LocalMP modules installed`、`hooks installed`、`ground AI script ready (ownMovement=1; stock tankBot disabled)`。
- **待实机验证**：进入 `avg_vietnam_hills`（或类似大起伏/小边界地图），解码 `.clog` 确认 `A2/S0` 与 `A2/S1` 不再出现出生后 `REASON_LANDCRASH`；核对 `src=`、`distBc=`（越南图上因 `mapCoord ±16384` 与 500m 内缩，合成点最多约 15.88km，不会接受 20km 越界点）、`gndY=` 且 `y >= gndY + 1400`。若 20km 首选在更大边界地图生效，日志 `distBc` 应接近 20km。当前客户端 PID `54476` 与本地服务端 PID `48584` 均已运行，可直接进局复测。

### 2.25 Bug #3 修复：RTB 改原版直落 + 任意机场兜底 + 返航距离遥测（2026-12-27 21:16，已部署冷编译，待实机复测）
- **排查**：`19892` 局 4 次 `INTERCEPT_RTB` 均无 `REARMED`/`RELAUNCH`。`wto_air_1_0_19` 在 t=433.8 切入 RTB 后立即进入顶层 `orbitHere`（2600 m 兜底）持续约 172 s，t=605.7 被敌方 `fa_18e_block_2` 击落；`wto_air_1_1_35` 切入后高度 2589→1905 m、速度约 250 m/s，14 秒后被 `us_nasams_launcher` 击落；`wto_air_1_1_25` 与 `wto_air_1_0_13` 切入后 0.6 s / 3.8 s 被击落，数据不足。切树本身成功（旧树兜底 3800 m，新树 2600 m）。
- **二进制核对**：`findClosestAirfield`（`0x8c95f0`）的 `findForLanding`（参数 +0x38）只在选中机场后决定是否计算进近点（`0x8c9b3a` / `0x8c9bd0`），**不参与机场筛选**；筛选循环为 `onlyFriendly`（队伍字节）、`onlyMissionTargets`、无条件可降落判定（陆地 `[[unit+0xc80]+0x7338]+0xa6 != 0`、航母 `+0x248 != 0`）与距离评分。原版 `missionTargetEliminator` 的降落分支是 `findClosestAirfield{onlyFriendly=yes, onlyMissionTargets=yes}` 后直接 `land{}` → `afterLanding{}`。
- **改动**：
  - `scripts/wt-patch-aces-combined.mjs` Patch C：`rtb_and_rearm` 改为有序 `selector` 两条直落分支。① `findClosestAirfield{onlyFriendly=yes, onlyMissionTargets=no, radius=100000}` → `land` → `afterLanding` → `delay 15` → `restore(repair/refuel/rearm)` → `recalculateTree`；② 同样但 `onlyFriendly=no`（任意机场兜底）。去掉 `findForLanding` 与两段 `findApproachPos/flyToPos` 进近；每条分支先 mute `groundAhead/collisionAhead/outsideBattleField/almostBeenHit/almostBeenHitFront`；顶层新增 `missileLaunch` → `releaseCounterMeasures(0.12/4/0.7)` 保持返航期间干扰弹。
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_interceptor_common.das`：新增 `wto_intercept_nearest_rp_dist`（同队 active `aircraft` 出生点最近水平距离）；`INTERCEPT_STATE` / `SEAD_STATE` 追加 `rpDist`（仅 `rtb>0` 时计算，否则 -1）；`INTERCEPT_READY` 后一次性打印 `INTERCEPT_RP` 列出 active 出生点（team/type/x/y/z）。
  - `upstream/WT-Offline-official/packages/patcher/src/ground-ai/ground-ai-scripts.test.ts`：新增 `rpDist` 与最近出生点 helper 断言。
- **验证**：`npm run typecheck` PASS；`ground-ai-scripts.test.ts` 19/19；patch dry-run 与构建 PASS；新 `aces.vromfs.bin` SHA-256 `0324f18db331d47b44465fc8ca588425122c9df748fdbe3b81d034ef40d99355`（20,694,925 B）；当前部署包备份 `runtime/backups/aces.vromfs.bin.pre-rtbfix-20261227.bak`（`aa20e33e…`）。真机冷编译 PASS：`2026_12_27_21_16_25__47536.clog`，PID `47536`，coldCompile=true，31.7 s，已同步 `game/wtoai/wto_ai_interceptor_common.das`；`win64/wto_ws.log` 21:16:54 `ground AI script ready (ownMovement=1; stock tankBot disabled)`；本地服务端 PID `48584` 健康。
- **待实机复测**：解码新 `.clog`，确认 `INTERCEPT_RTB → INTERCEPT_REARMED → INTERCEPT_RELAUNCH` 闭环；`rtb=1` 时 `rpDist` 应随进近下降（先看 `INTERCEPT_RP` 确认 `aircraft` 点是否就是机场点，若是空中出生点则 `rpDist` 仅作代理指标）；若仍不进近，用 `rpDist` 判断是否在靠近，必要时 x64dbg 断在 `0x8c9935`（队伍判定）、`0x8c99fa`（可降落标志）、`0x8c9b1c`（选定机场写回）定位 `findClosestAirfield` 过滤。
- **回滚**：把 `runtime/backups/aces.vromfs.bin.pre-rtbfix-20261227.bak` 覆盖回 `<GAME_COPY>\aces.vromfs.bin`，回退脚本与 `.das` 后重跑冷编译。

### 2.26 制空机每队 10 槽 + 仅各国顶级机 + 最新主动弹/红外弹混挂（2026-12-27 21:52，已部署冷编译）
- **数量**：`WTO_INTERCEPT_MAX_ACTIVE` 2 → 10（每队 10 个制空槽，双方共 20 架；SEAD 仍每队 2 槽）；`WTO_INTERCEPT_SLOT_STAGGER_SEC` 10 s → 3 s；`WTO_INTERCEPT_TOTAL_SLOTS` 4 → 20；`WtoInterceptorState` 制空相关数组扩为 `[20]`；开局时间表改为按队伍/槽位循环（队 1 从 50 s 起每 3 s 一架，队 2 从 52 s 起每 3 s 一架）；出生位置按槽位交错两侧、高度 1600–2650 m、侧向偏移 ±700…±2300 m；死亡仍 40 s 补 1，总量无限。
- **候选**：`ground-interceptors.ts` 去掉 2+2 精确筛选，改为只保留窗口内**每个国家 mrank 最高**的制空机（顶级房即 10 国 32 架 mrank 39：F-35A 各型、F-15C Golden Eagle、F-16CM PoBIT、F/A-18E/F Block 2、EF-2000/Typhoon/F-2000A、Rafale C/M/EG、Su-30SM/SM2/Su-35S/Su-30MKM、MiG-35、J-10C/J-15T/J-16/J-35、JAS39E、F-16V 等）。
- **混挂预设**：`scripts/wt-patch-aces-combined.mjs` 新增 Patch E，对 32 架顶级机各新增 `<vehicle>_wto_top_mix` 预设并注册进 `flightmodels/<vehicle>.blk` 的 `weapon_presets`（新 payload 文件 `gamedata/flightmodels/weaponpresets/<vehicle>_wto_top_mix.blk`）。规则：保留 2 发最新红外格斗弹（优先占不与主动弹冲突的挂点，冲突时替换占用最少的挂点），其余所有可挂主动弹的挂点全部挂最新主动雷达弹，不设数量上限。结果：F-35A 各型/F-35I、F/A-18E/F、Su-30SM/SM2/Su-35S/Su-30MKM 12+2；F-15C GE 10+2；J-15T/J-16 10+2；J-10C、EF-2000/Typhoon/F-2000A、J-35 8+2；JAS39E 7+2；Rafale C/M/EG 6+2；MiG-35 6+2；F-16V/F-16CM PoBIT 4+2。
- **服务端选挂逻辑**：`bot-aircraft-loadouts.ts` 取消 `aamActiveRadar <= 2 && aamInfrared <= 2` 上限；优先选择 `*_wto_top_mix` 混挂预设；无混挂时选干净对空导弹总数最多的预设（并列时主动弹多者优先），不再强制 2+2。
- **验证**：`npm run typecheck` PASS；`node --test packages/patcher/src/ground-ai/ground-ai-scripts.test.ts apps/server/src/battle/ground-interceptors.test.ts` 32/32 PASS；合并 patch dry-run/build PASS；新归档 SHA-256 `c8545f7f3a44bbe6f77b0df04b95acc2dae27b0f695fe0dde68f2bd667837be1`（20,851,437 B）；服务端重提取 `flight-model-presets` 含 32 个混挂预设且弹种数/需求改件与预期一致；真机冷编译 PASS `2026_12_27_21_45_36__51472.clog`（32.1 s）。
- **待实机复测**：进顶级房陆战，观察 `INTERCEPT_SPAWN` 日志是否出现 `preset=..._wto_top_mix`，并确认空中同时出现 10 架/队制空机（`INTERCEPT_READY` 的 `maxActive=10`）、开局 50–80 s 内 10 架全部升空、死亡后 40 s 补位；若某机型无法起飞或挂载为空，查该 `preset` 在客户端加载日志中的报错。
- **回滚**：把 `runtime/backups/aces.vromfs.bin.pre-mixfix-20261227.bak` 覆盖回 `<GAME_COPY>\aces.vromfs.bin`，回退脚本/服务端/DAS 后重启服务端并冷编译。

### 2.27 顶级房陆战实测复盘（`2026_12_27_21_45_36__51472.clog`）+ 暂时隐藏攻击机（2026-12-27 22:24，已部署冷编译）
- **测试对局**：`avg_ardennes`，从 21:47 开打，全局约 681 s；原日志为 `2026-12-27_21_45_36__51472.clog`（PID 51472）。`.clog` 为 XOR 加密，用 `aces.exe` 中密钥解码，解码结果与 `WTO_AI` 提取分别保存在 `runtime/tmp/rtb-diag/clog-mixbattle-decoded.txt`、`clog-mixbattle-wtoai.txt`，解码脚本 `runtime/tmp/rtb-diag/decode-mixbattle.mjs`。
- **验收结论（2.26 生效项）**：
  - `INTERCEPT_READY`：`maxActive=10`、`open=50`、`reinforce=40`、`unlimited=1`。队 1 从 55 s 起、队 2 从 57 s 起，每 3 s 各出 1 架，84.5 s 时每队 10 架全部升空；双方同时在空峰值均达 10 架。本局共 `INTERCEPT_SPAWN` 175 次、`INTERCEPT_DOWN` 166 次，每个槽位刷新 8–9 次，无 `INTERCEPT_FAIL` / `INTERCEPT_MISSING`。
  - 175 次刷新**全部**使用 `*_wto_top_mix` 混挂预设，零回退；共出现 18 种 mrank 39 顶级机（F-35A 美/德/意/芬兰、F-35I、F-15C GE、F-16CM PoBIT、F/A-18E、EF-2000、EF-2000 AESA、F-2000A、F-2000A AESA、Rafale EG、MiG-35、Su-30SM、Su-30SM2、Su-35S、JAS39E）。
  - 首帧导弹总数与预设缓存完全一致：14（12+2）：F-35A 各型/F-35I/F/A-18E/Su-30SM/Su-30SM2/Su-35S；12（10+2）：F-15C GE；10（8+2）：EF-2000/F-2000A 各型；9（7+2）：JAS39E；8（6+2）：MiG-35/Rafale EG；6（4+2）：F-16CM PoBIT。
  - 存活偏短：中位数 33.1 s，最长 97.7 s，67 架不到 30 s 被击落，对局结束时 9 架在空。10 对 10 高强度交战下这是当前平衡状态，后续可调并发/错峰/出生距离。
- **返航补给仍未闭环**：本局 `INTERCEPT_RTB` 15 次，15 架全部在返航后 0.8–36.9 s 被击落，`INTERCEPT_REARMED` / `INTERCEPT_RELAUNCH` 均为 0。其中 3 架已从 2100–2300 m 降到约 820–840 m 并减速（如 `wto_air_2_8_51` 2243→824 m、`wto_air_1_4_28` 2120→836 m），说明直落进近已在执行而非 2600 m 原地绕圈；但落地/补给闭环尚未实证。
- **`rpDist=-1` 根因**：`avg_ardennes` 上 `get_respawn_points()` 未返回任何 active 且 `resptype=="aircraft"` 的出生点，因此 175 次刷新全部走合成出生点 `src=synth`（距战场中心 14–18 km，离地 ≥1656 m），返航距离遥测失效且无 `INTERCEPT_RP` 输出。后续可先打印全部 active 出生点排查类型命名，或改为到最近机场的距离。
- **攻击机（SEAD）实测**：本局 `SEAD_SPAWN` 19 次、`SEAD_DOWN` 17 次，`SEAD_RTB` / `SEAD_REARMED` / `SEAD_RELAUNCH` 均为 0；攻击机对地单元目标对接/AI 问题目前无法解决。
- **隐藏改动**：`game-ai/ground/wto_ai_interceptor_common.das` 在 SEAD 常量区新增 `let private WTO_SEAD_ENABLED : bool = false`；`wto_intercept_tick` 在制空机循环结束后、SEAD 循环前执行 `if !WTO_SEAD_ENABLED return`，因此双方均不再生成 SEAD/攻击机；`INTERCEPT_READY` 增加 `seadEnabled={...}` 便于确认（当前为 0）。服务端仍会生成并透传 SEAD 计划，但客户端不消费、不生成单位，无可见影响。制空机 10 槽、混挂等全部不受影响。
- **验证**：`npm run typecheck` PASS；`node --test packages/patcher/src/ground-ai/ground-ai-scripts.test.ts` 19/19 PASS（含 `daslang.exe` 编译检查与新增隐藏开关断言）；真机冷编译 PASS `2026_12_27_22_20_43__31908.clog`（37.5 s，`updated: game/wtoai/wto_ai_interceptor_common.das`）；服务端 PID `34460` `/_wto/health` 200。
- **恢复方法**：修好 SEAD 对地单元 AI 后，把 `WTO_SEAD_ENABLED` 改回 `true`，同步更新 `ground-ai-scripts.test.ts` 中隐藏断言，再跑三层验证（typecheck → 契约测试 → 真机冷编译）。
- **回滚**：把 `WTO_SEAD_ENABLED` 设回 `true`（或还原该 `.das` 文件）后重跑 `node scripts/wt-test-engine-compile.mjs --kill-existing --keep-running`。

### 2.28 代码审查后的修复与回归测试（2026-12-27 23:20，已提交）
- **`modsResearch` 研究点键名修复**（此前未记入交接文档）：客户端读取 `modsResearch{ <vehicle>_<modification>{ <同名参数>:i64=RP, modStatus:i } }`，旧代码把研究点写在固定参数 `exp` 下，导致客户端把已投入的研究点读成 0。`profile-module-research.ts` 改为写入以 `<vehicle>_<modification>` 为名的参数，读取时先查新键、再回退旧 `exp`（旧存档在下次 `refreshModuleState` 自动迁移）；`profile-equipment-index.ts` 的 `moduleResearchPoints/setModuleStatus` 同步复用 `readModuleResearchPoints` 与新键名。新增 `modification-purchase.test.ts` 2 项用例（迁移、直接写入与买断价格）。
- **提取层 ARM 计数修正**：`flight-model-presets.ts` 原先先判 `trigger === "aam" || bulletType === "aam"`，LD-10 / AGM-122 这类 `bulletType=aam` + `radarSeeker.targetSignatureType=radarIntercept`、且没有 `semiActive` 参数的反辐射导弹会落进 AAM 分支且两边都不计数，导致 `armCount=0`、15 个纯 ARM 预设被 SEAD 选挂过滤（或失去 ARM 载机身份）。现改为先判 `isAntiRadiationMissile`，再判空空分支。新增 `flight-model-presets.test.ts` 4 项用例（ARM 优先、普通主动雷达/红外 AAM、container 解析与弹数回退、普通 ATGM 仍归 atgm）。
- **数据集版本**：提取输出语义变化，`flight-model-presets` 由 `version: 4` 升为 `version: 5`，使已有 v4 缓存在服务端重启后自动失效重建。**当前运行中的本地服务端 PID 34460 仍持旧 v4 缓存**（纯 ARM 预设的 `armCount` 尚未更新），本次审查未重启服务；按 2.1 的方式重启后即可生效（SEAD 默认隐藏，不影响制空机波次）。
- **补丁脚本加固**：`wt-patch-aa-small-targets.mjs` 与 `wt-patch-aces-combined.mjs` 的输入/输出同路径保护改为先用 `realpathSync.native` 规范化（覆盖符号链接、junction、8.3 别名）再比较，拒绝原地覆盖 `--input`。
- **文档修正**：删除 HANDOVER 中 2 处真实本机绝对路径，统一改为 `<GAME_COPY>` 占位符；按实际 `git status` 重写第 3 节；标注 2.14 已被 2.19 取代；修正 2.14 引用的不存在的测试文件名；同步 `wto_ai_interceptor_common.das` 文件头注释（10 槽/3 s 错峰/SEAD 默认隐藏）。
- **验证**：`npm run typecheck` 通过；全量 `node --test` **119 项：118 通过 / 1 跳过（真机冷编译用例，需设 `WTO_TEST_REAL_ENGINE=1`）/ 0 失败**；三个补丁脚本 `node --check` 通过，合并包与小目标包 `--dry-run` 通过，同路径保护实测会抛出 `refusing to overwrite --input in place` 且不改写文件；`git diff --check` 无输出。
- **审查遗留的非阻塞建议**（未改代码，留待后续）：`isFixedWing` 字段与 `destroyEntity` 模拟桩为 2.14 遗留、当前无读取方；失联（`*_MISSING`）与击落（`*_DOWN`）判定无去抖且超时未清理实体；SEAD 循环槽位上界仍复用 `WTO_INTERCEPT_TOTAL_SLOTS`（当前不会越界）；`twoPlusTwo` 字段已无消费方；`multiplayer-missions.ts` 的 `readMapBounds` 暂无单测；半主动雷达空空弹（SARH）不计入主动/红外计数；未重新跑真机冷编译与原生 DLL 构建（C 源码未改）。

---

## 3. 本次提交包含的文件清单（2026-12-27 晚审查后）

> 说明：2.1–2.13 的改动已在更早的提交（`f85d533`、`eb3b726`、`b58682a` 等）入库；下面是本次审查后提交的改动，提交后工作区应干净。`runtime/` 下的备份、日志与 manifest 由 `.gitignore` 忽略，不入库。

### 已修改（Modified）
- 文档：`HANDOVER.md`（本文件）
- 服务端：
  - `upstream/WT-Offline-official/apps/server/src/battle/battle-matchmaker.ts`
  - `upstream/WT-Offline-official/apps/server/src/battle/battle-mission-settings.ts`
  - `upstream/WT-Offline-official/apps/server/src/battle/bot-aircraft-loadouts.ts`
  - `upstream/WT-Offline-official/apps/server/src/game-data/datasets/flight-model-presets.ts`（v5：ARM / 对地挂载统计，修复 ARM 先于 AAM 判定）
  - `upstream/WT-Offline-official/apps/server/src/game-data/datasets/multiplayer-missions.ts`（v7：`mapBounds`）
  - `upstream/WT-Offline-official/apps/server/src/modifications/profile-equipment-index.ts`
  - `upstream/WT-Offline-official/apps/server/src/profile/profile-module-research.ts`（`modsResearch` 研究点键名修复）
  - `upstream/WT-Offline-official/apps/server/src/server.ts`
- 地面 AI daScript：
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_air_defence_common.das`（单辆后置、分体兜底、确定性命名）
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_runtime.das`（接线 `wto_intercept_tick`）
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_spawn_common.das`（维修工具包/灭火器、可选 missionName）
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_split_sam_common.das`（确定性命名、发射车 `fire_at_will`）
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_world_refresh_common.das`（`isFixedWing`）
  - `upstream/WT-Offline-official/game-ai/ground/wto_ai_world_types_common.das`（`WtoUnitSnap.isFixedWing`）
- 原生与模拟桩：
  - `upstream/WT-Offline-official/native/wto-net/src/local_mp_ground_ai.c`（`wtoInterceptPlan` 透传）
  - `upstream/WT-Offline-official/native/wto-ai-sim/das/engine/DagorDataBlock.das`、`ecs.das`、`Weapon.das`
- 契约测试：`upstream/WT-Offline-official/packages/patcher/src/ground-ai/ground-ai-scripts.test.ts`

### 新增（本次提交前为 Untracked）
- `upstream/WT-Offline-official/game-ai/ground/wto_ai_interceptor_common.das`
- `upstream/WT-Offline-official/apps/server/src/battle/ground-interceptors.ts`
- `upstream/WT-Offline-official/apps/server/src/battle/ground-interceptors.test.ts`
- `upstream/WT-Offline-official/apps/server/src/modifications/modification-purchase.test.ts`
- `upstream/WT-Offline-official/native/wto-ai-sim/das/engine/Plane.das`
- `upstream/WT-Offline-official/native/wto-ai-sim/das/engine/FlightModelWrap.das`
- `scripts/wt-patch-aa-small-targets.mjs`
- `scripts/wt-patch-aces-combined.mjs`（合并补丁器：Patch A 小目标档 + Patch B `wtoInterceptorBot` + Patch C `wtoInterceptorRtbBot` + Patch D `wtoSeadBot` + Patch E 32 个顶级机 `*_wto_top_mix` 混挂预设）
- `scripts/wt-rollback-aa-small-targets.mjs`

### 本地忽略（不入库）
- `runtime/backups/aa-small-targets/`（原始包备份、manifest 与回退说明）
- `runtime/backups/wto_ws.cfg.pre-mapnav-20261227.bak`（接入导航包前配置备份）
- `runtime/backups/native/wto_ws.dll.pre-sead-20261227.bak`（部署 SEAD 透传 DLL 前备份）

---

## 4. 待办与下一步接手清单

### 优先级 P0：攻克 2.23 实测发现的 3 个 Bug（当前 `aces.exe` PID `31908` 在主菜单，本地服务端 PID `34460` 已运行；2.27 实测复核见下）
1. **【核心攻关】Bug #2 — SEAD 飞机原生发射槽位 `7`（`atgm` / ARM）反辐射导弹**：
   - **当前状态（2026-12-27 22:24）**：对地单元 AI 对接问题暂时无法解决，已用 `WTO_SEAD_ENABLED=false` **暂时隐藏全部攻击机（SEAD）**，修复前不再派出；恢复与测试步骤见 2.27。
   - 原版 `fighterAttackGround` 仅发射槽位 `3`（`rockets`）与航炮，`bombTarget` / `diveBombTarget` 仅发射槽位 `4`（`bombs`），导致 25/25 ARM 载机 `0` 开火（详见 2.23 完整地址与证据）；
   - **主线目标（路线 B）**：参照 `native/wto-net/src/local_mp_atgm_launch.c` 逆向 `aces.exe` 飞机 `WeaponController` / `IWeaponControl` 及被动雷达导引头（`radarIntercept` / `esm`）锁定与发射扳机，在 `wto_ws.dll` 建立 AI 飞机发射 ARM/AGM 的原生桥接（并配合 `wtoSeadBot` 对准敌方 `wto_aa_*` 雷达源进入射程）；
   - **快速备选（路线 A）**：在服务端给 SEAD 选用带槽位 `3` 火箭弹 / 槽位 `4` 炸弹 + 航炮的预设，立刻走原版攻击节点压制防空。
2. **Bug #1 — 修复 `avg_vietnam_hills` 等大起伏/小边界地图西北角 `REASON_LANDCRASH` 瞬死（已实现并部署冷编译，待实机复测）**：
   - 已按方案 C + 地图边界校验实现：制空机/SEAD 优先原版 active aircraft 出生点（≥12.5km、按原始点距离选最远且地图边界/地形均合格点），否则合成点首选 20km、按 1km 收缩到 12.5km，同时用 `tracedown_normalized` 探测真实 `groundY`（高度取 `max(desiredAlt, groundY + 1400.0)`）与 `mapCoord ±500m` 内缩边界，最终退回己方出生点/战区中心且探针失败则跳过创建；`INTERCEPT_SPAWN` / `SEAD_SPAWN` 已增加 `gndY` 与 `src`（详见 2.24）。
   - 地图边界已通过 `multiplayer-missions` dataset v7 -> `BattleLaunchPlan.airMapBounds` -> `customBots.wtoAirBounds` -> native `wtoInterceptPlan.airBounds` -> 脚本 `wto_air_plan_bounds`/`wto_air_bounds_ok` 全链路透传；越南图 `mapCoord ±16384` 下合成点不会接受 20km 越界点。
   - 实机复测重点：`avg_vietnam_hills` 的 `A2/S0` 制空机与 `A2/S1` SEAD 出生后不再 `REASON_LANDCRASH`；日志中 `src=` 与 `distBc=` 显示实际选点来源与收缩距离。
3. **Bug #3 — `wtoInterceptorRtbBot` 绕大圆不降落（已按原版直落修复并部署冷编译；2.27 实测 15 次 RTB 全部在落地前被击落，直落下降已在执行但补给闭环尚未验证）**：
   - `rtb_and_rearm` 改为有序 selector 两条 `findClosestAirfield → land → afterLanding → delay15 → restore → recalculateTree` 直落分支（友方优先、任意机场兜底），去掉 `findForLanding` 与手动进近；`rtb>0` 时状态遥测输出 `rpDist`，并新增 `INTERCEPT_RP` 出生点清单（详见 2.25）。

### 2.27 实测已完成项（2026-12-27 21:45 对局）
- 制空机每队 10 槽、10 架/队同时升空、各国顶级机筛选、`*_wto_top_mix` 混挂预设均已实机验证通过（175 次刷新全混挂、18 种 mrank 39 机型、载弹数首帧与缓存一致）。
- 当前未解决项：① 攻击机（SEAD）对地单元 AI 对接（已暂时隐藏，见 2.27）；② RTB 落地补给闭环未实证（15 次 RTB 全被击落，但已有下降到 824 m 的直落轨迹）；③ `avg_ardennes` 上无 active aircraft 出生点导致 `rpDist=-1`、全员 `src=synth`。

### 上一轮 P0 验收基线（已跑完 `2026_12_27_19_47_39__19892.clog`，结果见 2.23；最新复测见 2.27）
最新一轮已于 `2026_12_27_21_45_36__51472.clog` 完成实测（客户端现由 PID `31908` 运行、服务端 PID `34460`），结果见 2.27。以下表格保留为历史验收项定义（其中 SEAD 项当前已暂时隐藏，制空并发已从 2 架/队改为 10 架/队）：

| 验收项 | 日志标记 | 预期结果 |
| --- | --- | --- |
| **1. BVR 规避与存活 ≥ 60 s** | `WTO_AI\|INTERCEPT_STATE` / `INTERCEPT_DOWN` | 启用 `doMissileEvade`（85° 切角 + `0.12/4/0.7` 干扰弹）+ 10s 错峰 + 非对称侧翼高低分层后，AI 战机累计转向显著大于 3°–8°，`cm` 大幅消耗，平均存活明显突破 37–42 s、向 ≥60 s 靠拢，且保持 `0` 地面防空开局秒杀 |
| **2. 导弹打光自动 RTB 补给重起飞** | `INTERCEPT_RTB` / `INTERCEPT_REARMED` / `INTERCEPT_RELAUNCH` | 任一战机 `aam` 归零（存活 ≥5 s）后切换 `wtoInterceptorRtbBot`，向己方机场进近降落、停留 15 s `restore` 补满 `aam`、`AGL ≥ 120 m && spd ≥ 100 m/s` 后切回 `wtoInterceptorBot` 并重设 `fire_at_will` |
| **3. SEAD 发射 ARM/AGM 压制防空** | `SEAD_SPAWN` / `SEAD_TARGET` / `SEAD_STATE` / `SEAD_RTB` | 开局 65 s 双阵营各出 2 架（优先带 `agm_88` / `kh_31pd` / `alarm` / `as_37` / `cm_102` 等 ARM）；`SEAD_TARGET` 打印 `mode=aa` 并指向存活 `wto_aa_*`；`atgm`/`gbu`/`rk`/`bmb` 随发射递减；HUD 出现防空被击毁或防空发射拦截弹；打光对地弹药后触发 `SEAD_RTB -> SEAD_REARMED -> SEAD_RELAUNCH`；敌方防空全灭后转 `mode=ground` |
| **4. 40 s 无限补刷与并发上限** | `INTERCEPT_PLAN` / `SEAD_PLAN` / `*_DOWN` | 不再出现 `INTERCEPT_CAP`；战机与 SEAD 各自每队同时最多 2 架在场，任一槽位击落后约 `40 s` 补刷 1 架 |
| **既有：导航包与分体防空** | `WTO_NAV\|LOADED` / `VANTAGE_LOADED` / `AIRDEF_FALLBACK` / `SPLIT_SAM_ACTIVE` | 导航包与 vantage 正常加载，分体阵地正常部署开机且 `allow=1`；小弹种拦截继续观察 HUD `TextKillReport` |

### 既有待实机确认与用户决策（保留跟踪）

### 待用户决策
1. **防空车被击毁是否扣票**：`AIR_DEF_TICKET_COST` 当前为 `0`（`battle-mission-settings.ts`）。
2. **其他模式**（街机 / 全真 / PvE）未走新流程，仍是原来的 bot 防空车逻辑（替身已移除，bot 驱动的分体阵地在这些模式下不会有替身雷达）。是否也要改，待定。
3. **防空弹药机制是否统一**：当前单体防空为有限弹药（未开启阵地补弹），分体发射车开启 40 秒阵地自动补弹；是否把单体也改为补弹，或把分体改为有限弹药，待定。

### 若实测异常的定向排查线索
**不要猜测**，先解码 `.clog`：
1. 计划为空（`AIRDEF_PLAN` 的 `count=0` 或没有 `AIRDEF_OPEN`）：在服务器日志（`journalctl --user -u wt-offline.service`）确认该局是陆战历史；在 `wto_ws.log` 确认 DLL 已加载；核对 `customBots` 块。
2. 找不到阵位（`AIRDEF_NO_POST`）：先确认 `AIRDEF_FALLBACK` 是否触发；部署新脚本后若仍失败，说明己方出生点周围 180–880m 六圈 24 角都没有通过 `wto_spawn_ground_ok` 的位置（地形陡/建筑/水域），再查地图与 `world.teamSpawnValid[army]`；旧脚本未部署前仍会大量 `AIRDEF_NO_POST`。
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
# 1. 类型检查 + daScript 契约与 daslang.exe 回归测试（当前 ground-ai-scripts.test.ts 为 19 项）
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
