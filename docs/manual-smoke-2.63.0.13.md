# 战争雷霆 2.63.0.13 离线私服实机冒烟记录

> 记录人：Lead（非独立验证员）　时间：2026-12-17 18:02–18:05（Asia/Hong_Kong）
> 环境恢复说明：18:xx 电脑异常关机；本记录描述的运行过程发生在关机上一条消息之前，已完成并截图。19:14 恢复会话后核对截图、日志与构建设施仍在。

## 1. 基线

| 项目 | 值 |
| --- | --- |
| 客户端 | `E:\WarThunder`，版本 **2.63.0.13** |
| 上游源码 | 官方开放 PR #8 工作树：`upstream/WT-Offline-official`，commit `bb0d4852fb5482810baa11847ada00836844697b`（base `755f9844...`） |
| 补丁集 | `compat/patches-263`（同步自 PR #8 的 `patches/`，含 `versions/2.63.0.13.jsonc`） |
| 冒烟副本（历史归档路径，非最终交付，已清理） | `<SMOKE_GAME_COPY>\game-copy`（硬链接静态资源 + 替换 7 个生成文件） |
| 数据目录（历史归档路径，已清理） | `runtime/data-pr8` |
| 端口 | `127.0.0.1:27015` |
| 本地账号 | 通过 `POST /_wto/register` 创建：`localtester` / 昵称 `LocalTester` / 本地测试口令 |

## 2. 执行步骤与结果

| 步骤 | 命令/动作 | 结果 |
| --- | --- | --- |
| 准备副本 | `node scripts/wt-copy-game.mjs --source E:\WarThunder --out <SMOKE_GAME_COPY>\game-copy --mode hardlink ...` | exit 0 |
| 构建副本 | `node scripts/build-game-copy.ts --game E:\WarThunder --out ... --data runtime/data-pr8 --port 27015 --patches compat/patches-263 --native upstream/WT-Offline-official/build/native --verbose` | exit 0；EXE 14/14、GUI 50/50、native 23/23、0 unavailable；写出 7 文件 |
| 启动本地服 | `node apps/server/src/cli.ts --game <SMOKE_GAME_COPY>\game-copy --data runtime/data-pr8 --port 27015` | 数据集提取成功，`127.0.0.1:27015` 监听，`/_wto/health` 返回 `{"app":"wto-server","pid":40480}` |
| 注册账号 | `POST /_wto/register` JSON | HTTP 201，`{"userId":"100000001","nick":"LocalTester"}` |
| 启动游戏 | `win64/aces.exe`，参数 `-forcestart -skip_pkg_validation -nobeac -crashpad-disable-upload --nosteam` | 进程存活，窗口标题进入 `War Thunder (DirectX 12, 64bit)` |
| 钩子日志 | `win64/wto_ws.log` | `local_mp: 20 of 20 LocalMP modules installed`；`hooks installed` |
| 登录界面 | 客户端画面 | 显示 `游戏版本 2.63.0.13` 与登录面板 |
| 界面登录 | 输入 `localtester` 与本地密码并点击「登录」 | 服务端收到 yuplay2 登录、char/inventory、匹配协议请求；客户端进入离线版声明 |
| 同意声明 | 点击「我已阅读并同意」 | `cln_accept_eula -> 200 data`，随后进入初始载具类型选择 |
| 选择陆军 | 点击「陆军」 | 进入德国陆战街机机库，顶部显示 `LocalTester`、`15,000` 银狮、`500` 金鹰、左上「三号坦克 E 型」 |

## 3. 证据

| 证据 | 路径/摘要 |
| --- | --- |
| 机库实机截图 | [hangar-2.63.0.13.webp](evidence/hangar-2.63.0.13.webp)（2560×1440；异常关机后从附件缓存恢复的 WebP，Lead 已复核可解码），SHA-256 `2431FA5085D172E78EEF4B41E440C016C0424B8942F0FE984BBEC0074ADBAB33` |
| 登录界面截图 | [login-2.63.0.13.png](evidence/login-2.63.0.13.png)（PNG 文件头与 SHA-256 正常，Lead 已复核可解码），SHA-256 `806E6EEDF3A385935C647FC17E00355F5F005D424DA32E97EDA963D13F1D8F9D` |
| 构建输出 | [pr8-build.log](evidence/pr8-build.log)，SHA-256 `C7075B60723E532094AA7CE83FB0A4AEB7CDF8CD296BACFA0A74A3DF44D29FAD` |
| 服务请求日志副本 | [pr8-requests.jsonl](evidence/pr8-requests.jsonl)（已截断异常关机产生的尾部零填充，保留前 69 行完整 JSONL，0 个 NUL 字节），SHA-256 `82a158e1e9c815923ab96a3979ba6ffac377a550b64a3636974a8babd1f37614`；原始冒烟数据目录 `runtime/data-pr8` 已在归档证据后清理 |
| 关键请求 | 登录成功后可见 `cln_get_initial_meta`、`cln_get_price_ex`、`cln_get_meta_blk`、`GetItemDefsClient`、`GetInventory`、匹配 `wtmm_static.fetch_clusters_list`/`fetch_game_settings` 等本地应答；同意声明后 `cln_accept_eula -> 200` |

## 4. 覆盖边界

- 本次实机验证覆盖：2.63.0.13 副本构建、本地服务监听与健康检查、本地账号注册、客户端启动与 20/20 LocalMP 模块安装、本地账号登录、离线声明、进入陆战街机机库并显示本地存档货币与载具。
- 本次未在界面中完成一整场战斗/结算/回放验收；未验证 ATGM 实机发射、步兵/地图包或启动器自更新。静态与 CLI 证据只证明补丁命中/模块解析，不替代这些实机路径。
- 官方 PR #8 在记录时点为开放、尚未合并；复现时应固定到 `bb0d4852...`。
- 后续电脑异常关机中断了冒烟进程与独立验证脚本；上述证据已在恢复后核对仍存在。最终默认服务请使用控制面 `scripts/wt.ps1` 启停。
- 冒烟完成后，Lead 已用控制面在最终默认路径重新构建并启动服务：`pwsh -NoProfile -File .\scripts\wt.ps1 build`（exit 0）与 `start`/`status`（exit 0，PID 16368，`127.0.0.1:27015`）；最终数据目录为 `runtime/data`，演示账号同为 `localtester`。最终默认副本的实机画面由独立冒烟副本（同一源码、同一补丁集）验证。
