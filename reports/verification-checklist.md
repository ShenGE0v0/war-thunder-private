# 独立验证清单与执行约定（task-4）

| 项 | 内容 |
|---|---|
| 验证负责人 | protocol-scout（task-4 独立验证） |
| 清单版本 | v0.1 草案，2026-12-17 |
| 验证对象 | 官方上游 upstream/WT-Offline-official（755f9844f44ca561da462b5686e417d11bcf597f）+ compat/patches-263 + 控制面 scripts/config/docs/README + 本机 E:/WarThunder（2.63.0.13） |
| 验证写入范围 | 仅 reports/ 与 tools/verify/；对 scripts/、config/、compat/、upstream/、runtime/ 只读检查；不修改游戏目录；不登录真实游戏账号；不连接 Gaijin 服务器 |
| 证据落盘 | 验证脚本输出、关键日志摘要与 SHA-256 写入 reports/；最终结论写入 reports/verification.md |

## 0. 验证原则

1. **独立性：** 不直接复用控制面脚本的“自检成功”输出作为唯一证据；对关键状态用独立 HTTP 请求、端口/进程查询、文件校验和、官方 @wto/patcher 与 wtotools 模块 API 复核。
2. **可复现：** 所有命令固定工作目录、参数、临时数据目录与端口；记录工具版本（Node、Python、PowerShell、游戏版本、acex/gui 哈希）。
3. **保持原件不变：** 验证前后计算 E:/WarThunder 核心文件哈希；构建目标放在独立副本/临时目录；只在验证专用临时数据目录中注册测试账号。
4. **证据优先：** 通过项附日志/时间/返回码；未执行或证据不足的项标为“未验证”或“未通过”，不以 README 声明替代实测。
5. **阶段门禁：** P0 资产与基线 → P1 补丁命中 → P2 构建 → P3 启动/健康 → P4 注册/登录 API → P5 配置覆盖 → P6 停止/重启 → P7 备份/恢复/回滚 → P8 交付与文档审查。前序 P0–P1 失败时，仍可对后续做只读/预检，但最终结论必须是未达到可交付标准。

## 1. 预检发现（只读基线，2026-12-17）

| 编号 | 观察 | 证据 | 对后续验证的影响 |
|---|---|---|---|
| PRE-1 | 官方上游锁为 755f9844f44ca561da462b5686e417d11bcf597f（2026-12-15T19:00:55+08:00），来源 git.wto-project.net/Sh3ll_in_Sh3ll/WT-Offline；工作树无 .git | upstream/WT-Offline-official/.upstream-source.json | 交付审查以该锁与文件哈希为准，不把上游当作 Git 仓库 |
| PRE-2 | 官方上游 patches/versions 只有 2.61.0.37/.43/.55/.58/.64/.66/.69，尚无 2.63.0.13 记录 | 目录清单 | 2.63.0.13 属于本次 compat 适配范围，最终必须出现独立核对记录并明确“补丁命中/游戏内实测”的区别 |
| PRE-3 | 当前 compat/patches-263 尚未完成适配时，对 E:/WarThunder 2.63.0.13 的只读基线检查：EXE 12/14、GUI 44/50、native 0/23 命中；缺失项与 task-6..10 适配范围对应 | 官方 @wto/patcher checkGameBuild 与 wtotools 模块调用输出（本轮只读） | 适配完成通知后复跑，目标为 unavailable 为空、全部命中 |
| PRE-4 | 官方 tools/src/wtotools/cli/__init__.py 导入 log_commands，但该目录中无 log_commands.py；直接运行 wtotools 或 python -m wtotools.cli 报 ImportError | tools 目录与导入堆栈 | 验证器绕开缺陷 CLI，直接调用 wtotools.exepatch / wtotools.gui_check 与 Node @wto/patcher API；同时将该上游缺陷写入验证报告与已知限制 |
| PRE-5 | .venv 中 wtotools 可编辑安装指向 upstream/WT-Offline-latest/tools，不是 official | pip show wtotools | 验证时显式设置 PYTHONPATH 指向 official/tools/src 并以模块路径调用，避免误用旧版工具 |
| PRE-6 | 本机完整客户端位于 E:/WarThunder，aces.exe 2.63.0.13，sha256 8D611A...C74DD；E:/SteamLibrary 下同名目录仅 0.90 GiB 不完整副本 | research/environment.md | 所有构建/检查以 E:/WarThunder 为原版来源，验证前复核版本与哈希；E:/SteamLibrary 副本不参与 |
| PRE-7 | 官方 README 声明单机离线、不制作也不开放局域网联机；AGPL-3.0-or-later；MinHook BSD-2-Clause | upstream/WT-Offline-official/README.md、LICENSE | 交付文档必须沿用边界，不得将本项目表述为公网多人私服或官方产品 |
| PRE-8 | Lead 实测记录（2026-12-17）：官方最新服务端直接以 2.63.0.13 stock 数据（E:/WarThunder）启动成功，所有数据集提取成功，127.0.0.1:27015 /_wto/health 正常，19/19 模式；探针已停止、端口已释放 | Lead 消息与探针日志（由 Lead 归档；端到端验证时独立复跑） | 服务端数据层已具备 2.63 兼容性证据；剩余适配集中在客户端 EXE/GUI/native 补丁。验证报告将此项列为“已有实测证据”，最终结论仍以独立复跑日志为准 |
| PRE-9 | 官方 tools/src/wtotools/gui_check.py 的 from-import 正则只识别“下一行以逗号开头”的续行；2.63 stock 有 5 处“上一行行尾逗号、下一行续名”的导入，导致旧检查器误报 5 个 Unknown variable | 原版 gui.vromfs.bin 中 5 个文件导入/使用行；tools/agents/gui/compile-check.py；修正解析后 37/37 COMPILED | 验证报告将把旧检查器的 6 条输出（5 个符号 + 1 条通用确认失败）记录为上游工具误报；独立复核器保留原始输出并只在确认误报后采用修正解析器对当前补丁重跑官方重建/编译流程 |

## 2. 详细检查项与通过标准

### P0 资产、版本与上游归属

| ID | 检查项 | 方法 | 通过标准 | 状态 |
|---|---|---|---|---|
| P0-1 | 游戏原版来源与版本 | 读取 E:/WarThunder/win64/aces.exe PE 版本/哈希；与 environment.md 对比 | 版本精确为 2.63.0.13；哈希与基线一致；验证前后 aces.exe、gui.vromfs.bin 哈希不变 | 待执行 |
| P0-2 | 官方上游锁 | 读取 .upstream-source.json；核对 README/package.json/LICENSE | commit=755f9844...；AGPL-3.0-or-later；LICENSE 为 AGPLv3 文本；三方 MinHook 许可见 | 待执行 |
| P0-3 | 上游完整性 | 清点 upstream/WT-Offline-official 关键文件；验证无本次适配者混入上游目录 | 上游目录只含官方快照与依赖/构建产物；compat 的改动独立存放 | 待执行 |
| P0-4 | 补丁集结构与数量 | 统计 compat/patches-263 的 exe/**/patch.jsonc、gui/**/patch.jsonc、native/*.jsonc、versions/*.jsonc | EXE 14、GUI 50、native 23；versions 至少包含 2.63.0.13.jsonc；与官方基线数量一致 | 待执行 |
| P0-5 | 补丁集差异边界 | 对比 compat/patches-263 与 upstream/WT-Offline-official/patches 的文件树与哈希 | 差异仅为 2.63 适配的补丁定义/版本记录；无意外删减、无把版本记录改写成虚假通过 | 待执行 |
| P0-6 | 工具链版本 | node --version、.venv/Scripts/python.exe --version、pwsh 版本、sq.exe 哈希 | Node ≥24；Python ≥3.12；sq.exe 存在且可执行检查 | 待执行 |

### P1 补丁命中与记录一致性（只读检查游戏文件）

| ID | 检查项 | 方法 | 通过标准 | 状态 |
|---|---|---|---|---|
| P1-1 | Node 全量补丁命中 | 运行 tools/verify/check-patchset.mjs --game E:/WarThunder --patches compat/patches-263 --expect-version 2.63.0.13 --require-record | checkGameBuild 返回 gameVersion=2.63.0.13；EXE 14/14、GUI 50/50、native 23/23；unavailable 为空；record 与实时检查一致 | 待执行 |
| P1-2 | Python EXE 独立复核 | 运行 tools/verify/check-wt-exe-gui.py（直接调用 official/tools/src 的 wtotools.exepatch） | 14 个定义 plan.complete=true，无失败站点；无 source/bytes 分歧 | 待执行 |
| P1-3 | Python GUI 编译复核 | 同上，调用 wtotools.gui_check.verify_gui_patches，使用 build/quirrel-cli/bin/Release/sq.exe | errors 为空；files_checked>0；50 个 GUI 补丁应用后可过 Quirrel 字节码编译 | 待执行 |
| P1-4 | 2.63.0.13 版本记录 | 解析 compat/patches-263/versions/2.63.0.13.jsonc，与实时 checkGameBuild 比较 | executable_sha256、gui_pack_sha256、exe_patches、gui_patches、native_modules 完全一致；unavailable 为空 | 待执行 |
| P1-5 | 只读副作用 | 运行 P1 前后比较原版核心文件哈希与游戏目录写入时间 | E:/WarThunder 未被改写 | 待执行 |

### P2 隔离构建

| ID | 检查项 | 方法 | 通过标准 | 状态 |
|---|---|---|---|---|
| P2-1 | 控制面构建入口 | 按 README 命令构建到独立副本（临时/运行目录，放 E 盘）；保存完整 stdout/stderr 与退出码 | 退出码 0；日志显示 EXE 14、GUI 50、native 23 全部 ready，无 FAILED | 待执行 |
| P2-2 | 构建产物完整 | 清点副本：char.vromfs.bin、aces.vromfs.bin、gui.vromfs.bin、win64/aces.exe、win64/wto_ws.dll、win64/wto_ws.cfg（以及上游需要的其它文件） | 必需文件存在且非零；wto_ws.dll 哈希与构建来源一致；副本内无账号/存档/日志 | 待执行 |
| P2-3 | 隔离与原件保护 | 对比原版 E:/WarThunder 与副本路径；验证副本不在原版/Steam 库内；复核原版核心文件哈希 | 原版未被写入或覆盖；副本与游戏原版路径不同；副本独立可写 | 待执行 |
| P2-4 | 构建配置写入 | 读取构建日志与 wto_ws.cfg（必要时用上游解析器） | 服务地址指向 127.0.0.1:<运行时端口>；端口与后续启动一致；未保留未知外网业务连接 | 待执行 |
| P2-5 | 构建失败路径（可选但建议） | 用无效/缺失原版目录或非核对版本触发构建阻断 | 返回非 0，错误信息明确，未产生半成品覆盖原版 | 待执行 |

### P3 启动、健康与监听边界

| ID | 检查项 | 方法 | 通过标准 | 状态 |
|---|---|---|---|---|
| P3-1 | 控制面启动 | 按 README 启动服务并记录退出码、PID、耗时、日志 | 启动成功；进程存活；日志含本地服务监听行与流量日志目录 | 待执行 |
| P3-2 | 监听边界 | Get-NetTCPConnection 按端口筛选；可选 netstat/Process 复核 | 仅 127.0.0.1:PORT LISTEN；不存在 0.0.0.0:PORT 或 [::]:PORT 监听；PID 与健康响应一致 | 待执行 |
| P3-3 | 健康检查 | 两次 GET http://127.0.0.1:PORT/_wto/health（间隔≥1s） | HTTP 200，JSON app=wto-server，pid 为整数并与实际进程一致，两次稳定 | 待执行 |
| P3-4 | 流量日志与数据目录 | 检查运行时数据目录、logs 子目录、启动日志；未出现真实账号凭据 | 数据目录与控制面配置一致；logs 已创建且可定位；不含明文密码 | 待执行 |
| P3-5 | 重复启动处理 | 在服务已运行时再次执行启动动作（如控制面支持） | 幂等或明确提示已运行且返回可判定状态；不产生重复监听/孤儿进程 | 待执行 |

### P4 注册与登录 API（不启动游戏）

| ID | 检查项 | 方法 | 通过标准 | 状态 |
|---|---|---|---|---|
| P4-1 | 注册成功 | POST /_wto/register，Host/Origin 合法，JSON 测试账号 | HTTP 201；返回 userId 数字串与昵称；accounts.json 增加记录且仅存哈希 | 待执行 |
| P4-2 | 注册重复/校验 | 再次提交同一登录名；再测非法 Origin、错 Content-Type、缺字段 | 重复 409；非法 Origin 403；错类型/缺字段 400；未新增脏账号 | 待执行 |
| P4-3 | 登录成功 | POST /login.php，表单 login/password/v=2，使用刚注册账号 | HTTP 200 且 JSON status=OK；user_id 对齐；token 为 32 位十六进制；jwt 为三段；expires 为未来 Unix 秒 | 待执行 |
| P4-4 | 登录失败 | 错密码、未知账号、空登录名分别请求 | HTTP 200 且 JSON status=LOGINERROR（协议错误状态），不返回 token/jwt | 待执行 |
| P4-5 | 敏感信息与并发 | 检查 accounts.json 无明文密码；重复注册 5 个账号的 userId 唯一性；API 只在使用临时数据目录时运行 | 无 plaintext password；userId 唯一；无跨目录写入 | 待执行 |

### P5 配置覆盖

| ID | 检查项 | 方法 | 通过标准 | 状态 |
|---|---|---|---|---|
| P5-1 | 自定义端口与数据目录 | 通过控制面配置/参数覆盖默认端口与数据目录，启动并健康检查 | 新端口/新目录生效；旧默认端口/默认目录未被误用；仅 127.0.0.1 监听 | 待执行 |
| P5-2 | 数值覆盖 | 在临时数据目录放置 tuning/new-profile.jsonc（例如 silverLions 特征值），注册新账号并按可用接口/存档解析验证 | 服务启动无校验错误；新账号初始货币反映覆盖值（若控制面只支持复制 config，则验证复制结果和实际生效路径） | 待执行 |
| P5-3 | 配置校验失败路径 | 提交非法端口/不合法 tuning 字段（临时目录） | 快速失败并给出具体字段/文件；不静默忽略、不破坏已有配置 | 待执行 |
| P5-4 | 配置文档一致性 | 将 README/config 示例与脚本实际解析键逐项比对 | 文档字段名、默认值、优先级（默认→用户配置/覆盖）与实现一致 | 待执行 |

### P6 停止与重启持久化

| ID | 检查项 | 方法 | 通过标准 | 状态 |
|---|---|---|---|---|
| P6-1 | 控制面停止 | 执行停止动作，记录退出码与耗时；轮询端口/进程 | 进程在超时内退出；端口释放；无孤儿控制面子进程 | 待执行 |
| P6-2 | 重启持久化 | 再次启动同一数据目录；重复健康、查询已注册账号登录 | 重启成功；原账号仍可登录；userId 与存档信息保持；日志追加新会话 | 待执行 |

### P7 备份、恢复、重置与回滚

| ID | 检查项 | 方法 | 通过标准 | 状态 |
|---|---|---|---|---|
| P7-1 | 备份 | 在账号 A 存在时执行备份；检查备份文件/清单与哈希 | 备份命令成功；备份包含 accounts.json、saves、配置/日志（按 README 声明）；清单/哈希可校验 | 待执行 |
| P7-2 | 恢复 | 备份后新增账号 B；停止服务；执行恢复；启动 | 恢复成功；B 不再存在（注册 B 可为 201 或登录 B 为 LOGINERROR），A 仍可正常登录；恢复后健康正常 | 待执行 |
| P7-3 | 重置 | 确认重置动作的保护机制（确认/force 标志）；在验证专用运行时执行重置 | 未确认时不误删；确认后只清理声明范围的数据/副本；原版 E:/WarThunder 核心哈希不变 | 待执行 |
| P7-4 | 回滚 | 按 README 的回滚流程回到构建前/备份前状态并重新启动或重建验证 | 回滚命令成功；目标状态可验证；无残留锁文件/进程；原件哈希不变 | 待执行 |
| P7-5 | 诊断 | 运行诊断命令（若交付），检查输出字段与日志位置 | 输出包含端口/进程/数据目录/版本/最近错误等可操作信息，不打印密码或令牌 | 待执行 |

### P8 交付完整性、许可与文档诚实性

| ID | 检查项 | 方法 | 通过标准 | 状态 |
|---|---|---|---|---|
| P8-1 | 交付物清单 | 清点仓库与拟交付压缩包/目录；与 README 清单比对 | 无 E:/WarThunder 游戏本体、vromfs、解包数据缓存、账号/存档/日志混入交付源码；构建输出与运行时数据被明确排除或忽略 | 待执行 |
| P8-2 | 许可与归属 | 审查 README/docs/LICENSE/第三方声明/上游锁 | 明确 AGPL-3.0-or-later、上游项目与作者、来源 URL/commit、MinHook BSD-2-Clause；无“官方授权/合作关系”的虚假暗示 | 待执行 |
| P8-3 | 边界声明 | 审查 README/docs 中关于联机、反作弊、账号、版本适配的措辞 | 明确单机离线、非公网私服、未启用官方反作弊、仅核对版本支持；无“全部版本通用”“官方安全”等过度承诺 | 待执行 |
| P8-4 | 实测诚实性 | 对照日志核实 README/交付说明里的“已验证”声明 | 只声称有证据的验证；未做的游戏内实测、未验证模块、已知缺陷（包括 wtotools CLI 缺陷）显式列出 | 待执行 |
| P8-5 | 文档可复现性 | 在干净 shell 按 README 从零执行关键命令（可只读/临时目录） | 命令、参数、路径、顺序可直接复现；错误提示与排障章节和实际输出一致 | 待执行 |
| P8-6 | 交付物校验和 | 生成交付目录/压缩包 SHA-256 与文件清单（写入 reports/） | 报告记录最终交付的哈希、生成时间与验证结论，便于复核 | 待执行 |

## 3. 自动化验证脚本清单

| 文件 | 用途 | 状态 |
|---|---|---|
| tools/verify/check-patchset.mjs | 调用官方上游 @wto/patcher 的 checkGameBuild，独立检查 2.63.0.13 的 EXE/GUI/native 命中与 2.63.0.13 版本记录一致性 | 已创建，基线试跑按预期 FAIL（12/14、44/50、0/23）；待适配完成后复跑 |
| tools/verify/check-wt-exe-gui.py | 直接调用 official/tools/src 的 wtotools.exepatch 与 gui_check，独立复核 EXE plan 与 GUI Quirrel 编译；保留官方原始误报并仅修正 from-import 续行解析后重跑 | 已更新；当前 EXE 14/14、修正解析后 GUI 37 个改动 .nut 编译全过，待 native 与版本记录完成后跑全链路 |
| tools/verify/read-tuning.mjs | 调用官方 apps/server/src/tuning/tuning.ts 的 loadTuning，验证 tuning 覆盖与非法字段拦截 | 已创建并冒烟通过 |
| tools/verify/verify-deployment.ps1 | 控制面端到端验证：静态审查 → 补丁命中 → 构建 → 启动/健康 → 注册/登录 → 配置覆盖 → 停止/重启 → 备份/恢复/回滚 → 证据归档 | 已创建，已完成 PowerShell 语法检查；待控制面落盘/适配完成后运行 |
| reports/verification.md | 最终验证结论、证据、缺陷/未验证项与交付建议 | 待执行后写入 |

## 4. 结论规则

- **PASS：** 所有适用的 P0–P8 项均有通过证据，无阻断级失败，文档声明与事实一致。
- **CONDITIONAL PASS：** 核心路径（补丁、构建、启动、health、注册/登录、停止、回滚）通过，仅有非阻断文档/边界问题且已记录。
- **FAIL：** 任一核心路径失败、补丁命中不全、原版被修改、交付包含游戏资源/敏感数据、或文档对能力/验证范围作出虚假声明。
- 每条最终结论必须引用对应的命令输出、日志文件名、HTTP 状态/响应片段、文件哈希或截图路径；未执行项一律标“未验证”，不按默认通过处理。

## 5. 最终报告结构（reports/verification.md 草拟模板）

1. 结论摘要（PASS / CONDITIONAL PASS / FAIL）与阻断问题。
2. 被验证版本、commit、客户端版本与哈希、工具链版本。
3. 分级检查结果表（P0–P8，每项证据/状态）。
4. 控制面实测记录（构建、启动、health、注册/登录、配置覆盖、停止/重启、备份/恢复/回滚，对应命令与输出摘要）。
5. 文档、许可、归属与边界审查发现。
6. 已知缺陷、未验证项与建议（包含上游 wtotools CLI 缺陷与处理方式）。
7. 交付物清单与 SHA-256。
