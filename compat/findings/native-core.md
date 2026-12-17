# native local_mp_core — 2.63.0.13 适配记录

目标：`E:\WarThunder\win64\aces.exe`（War Thunder 2.63.0.13，TimeDateStamp `0x6b22bd6f`，ImageBase `0x140000000`，SizeOfImage `0x874a000`，只读）。
编辑文件：`compat/patches-263/native/local_mp_core.jsonc`。

## 结果

`node tools/diagnose-native.mts 'E:\WarThunder\win64\aces.exe' compat/patches-263/native`：

- **local_mp_core：26/26 OK，0 missing**（修复前 17 OK / 9 MISSING，其中 3 个是依赖父站点不可用的级联）。
- 全模块：`SUMMARY sites=180 ok=124 missing=56`（其余 56 个失配位于其他模块，不属于本任务写入范围；见 `compat/evidence/native-core/diagnose-after.txt`）。
- 证据：`compat/evidence/native-core/core-after.txt`、`diagnose-after.txt`、`diagnose-before.txt`（修复前用本模块备份在 `tools/agents/native-core/before-module/` 复现）。

## 站点：旧 RVA → 2.63.0.13 RVA、差异与捕获值

| site | 2.61.0.37 RVA | 2.63.0.13 RVA | 2.63 变体 | 字节/语义差异 | 捕获值（旧 → 新） |
| --- | --- | --- | --- | --- | --- |
| do_respawn_player | 0xc6c010 | **0xd931a0** | signature | `movss xmm0,[rcx+0x6e4]` 处立即数 `e4 06` → `04 07`（+0x704）；其余签名前缀相同 | app_score_rules 0x3e0→**0x3e0**；hero `rel32`→**0x804aa28**（不变） |
| aircraft_change_result | 0xebc490 | **0xfea0a0** | signature | `add rcx,0xf578` → `add rcx,0xf5d8`（GameEconomicState 字段整体 +0x60） | econ_change_req 0xf578→**0xf5d8** |
| iground_on_dead | 0x427400 | **0x48e960** | signature | 栈帧 `a8 01`→`b8 01`，xmm 保存槽 +0x10；保存寄存器后由 `89 d3` 改为 `44 89 c5 48 89 d7 48 89 ce` | 无（直接函数入口） |
| mp_construct_local | 0x5bd960 | **0x63a190** | signature（长窗口到 `0x63a249`） | 函数被重构/内联变大（0x363 字节）：开头 `mov [rcx+0xf8],rax`，中间 `mov word [rsi+0x60],0x101` | mp_chat_host 0xf8→**0xf8**；mp_is_host 0x60→**0x60**（数值不变） |
| gui_state_update | 0x155f490 | **0x16c98f0** | signature | `ucomiss xmm0,[rcx+0x6e4]` → `[rcx+0x704]`（`0f 2e 81 e4 06 00 00` → `0f 2e 81 04 07 00 00`） | 无 |
| app_econ_state | 0x155f5b7 | **0x16c9a17** | within(gui_state_update) | 第二跳偏移改变 `mov rax,[rax+0x9a8]` → `[rax+0x960]`；第一跳 `[rax+0x3f0]` 不变 | econ_holder 0x3f0→**0x3f0**；econ_state 0x9a8→**0x960** |
| unit_change_aircraft | 0xff1020 | **0x1128cd0** | signature | `cmp byte [rsi+0xf1a],0` → `[rsi+0xe92],0`（`80 be 1a 0f` → `80 be 92 0e`） | 无 |
| unit_type | 0xff120f | **0x1128ebf** | 沿用 2.61.0.37 单变体 | 指令字节在新版完全相同：`66 83 be 8c 00 00 00 0d 0f 85 4c 01 00 00` | unit_type 0x8c→**0x8c**（不变） |
| unit_info_name | 0xff12a5 | **0x1128f55** | within(unit_change_aircraft) | `mov rax,[rsi+0x1020]` → `[rsi+0xf98]`（-0x88）；`[rax+0x10]` 不变；新版尾部仍以 `eb ??` 区别函数内第二份日志分支 | unit_info 0x1020→**0xf98**；info_name 0x10→**0x10** |

### 变体消歧（重要）

- `app_econ_state`：旧 2.61 variant 原 pattern 全为 `??`，在 2.63 父函数内同样命中，导致 `variants 2.61.0.37 and 2.63.0.13 all apply`。已将旧 variant 的 pattern 收紧为 2.61 实际字节 `48 8b 80 f0 03 00 00 48 8b 80 a8 09 00 00`（0x3f0/0x9a8），旧版仍命中，2.63 不再命中；2.63 variant 保留通配捕获得到 0x3f0/0x960。
- `unit_info_name`：同理，旧 variant 收紧为 `48 8b 86 20 10 00 00 48 8b 40 10 ...`（0x1020/0x10），2.63 variant 捕获 0xf98/0x10。
- `unit_type`：2.61 与 2.63 的该指令及位移字节完全一致（`0x8c`，jne 位移同为 `0x14c`），无法从函数内字节区分版本；新增同样的 2.63 variant 只会制造歧义。因此删除多余的 2.63 variant，仅保留原单变体，它在新父函数 `0x1128cd0` 内唯一命中 `0x1128ebf` 并捕获 0x8c。
- 最终 core 全部 26 个站点均恰好 1 个 variant apply。

## 定位依据 / 语义验证

- **do_respawn_player** `0xd931a0`：函数内引用字符串 `AcesApp::canRespawnHero`、`AcesApp::tryRespawn`；入口前缀在旧签名前 77 字节唯一，随后 `movss xmm0,[rcx+0x704]` 是新版唯一差异。`app_score_rules` 取自 `0xd931c3: mov rdx,[rcx+0x3e0]`；`hero` 取自 `0xd9321d: mov rdx,[rip+0x72b7804]` → `0x804aa28`。
- **aircraft_change_result** `0xfea0a0`：函数内引用日志标签 `GameSaveData::aircraftChangeResultFromHost`（`0x7690d8b`，唯一 xref `0xfea2b0`）。新版 `econ_clear`（`0x33d8a0`，仍被旧签名命中）显示字段整体 +0x60（旧向量 `0xf608/0xf610` → 新 `0xf668/0xf670`；旧 `[rsi+0xf5e0]` → 新 `[rsi+0xf640]`），与 `0xf578 → 0xf5d8` 一致。
- **iground_on_dead** `0x48e960`：函数第一条日志设置 `0x48e9b0: lea r9,[rip+0x73c40f6]` → 字符串 `IGroundModel__onBecameDead`（`0x7852aad`，唯一 xref）。旧签名因栈帧/寄存器变化整体失配；另用 kills 模块 `ground_offenders` 旧 pattern 模糊匹配，最高候选 `0x48f02a` 落在本函数 `0x48e960..0x48fac9` 内（4/38 字节差，其余候选 ≤0.53）。
- **mp_construct_local** `0x63a190..0x63a4f3`：函数内唯一引用字符串 `Multiplayer::constructLocalMP`（`0x789586f`，xref `0x63a32c`）；唯一调用者 `0xdb2bf3`（函数 `0xdb2a50`），而 `0xdb2a50` 由 LocalMP 会话创建函数 `0x191ca60` 在 `0x191cbc6` 调用。`0x63a1a0: mov [rcx+0xf8],rax` 给出 mp_chat_host=0xf8；`0x63a243: mov word [rsi+0x60],0x101` 给出 isHost=+0x60/isLocalMP=+0x61，与 `get_player_country` 的旧/新捕获 +0x61、`unit_change_aircraft` 读取 [mp+0x60] 相符。
- **gui_state_update** `0x16c98f0`：前缀 57 字节全局唯一；`0x16c9926: ucomiss xmm0,[rcx+0x704]`。`0x16c9a17: mov rax,[rax+0x3f0]; mov rax,[rax+0x960]` 紧随读取 App 全局（`0x101 .. 16c99c8` 处 `[App+0xf3]` 检查）之后，语义与 2.61 的 App→holder(+0x3f0)→GameEconomicState 链路一致，仅状态偏移 0x9a8→0x960。
- **unit_change_aircraft** `0x1128cd0`：被 `BotSystem::changeUnit`（`0x12f08a0..0x12f1f01`，`allow-local-host-bot-spawns` 所在函数）在 `0x12f1d7a` 直接调用；函数内引用 `unit already in loading`、`app->isInFlight == false`、`ignore changeUnit uid:%d (%s)`。`unit_type` 位于 `0x1128ebf`：`cmp word [rsi+0x8c],0xd; jne`；`unit_info_name` 位于 `0x1128f55`：`mov rax,[rsi+0xf98]; mov rax,[rax+0x10]`。

## 复现命令

```powershell
# 适配后诊断（只读）
node tools/diagnose-native.mts 'E:\WarThunder\win64\aces.exe' compat/patches-263/native

# 反汇编（自写只读 pefile+capstone 工具，因官方仓库未分发 tools/re/cli.py）
.\.venv\Scripts\python.exe tools/agents/native-core/acre.py dis 0x48e960 --fn
.\.venv\Scripts\python.exe tools/agents/native-core/acre.py dis 0x63a190 --fn
.\.venv\Scripts\python.exe tools/agents/native-core/acre.py dis 0x1128cd0 --fn
.\.venv\Scripts\python.exe tools/agents/native-core/xrefs.py 0x7852aad 0x7690d8b 0x789586f
.\.venv\Scripts\python.exe tools/agents/native-core/acre.py callers 0x63a190
.\.venv\Scripts\python.exe tools/agents/native-core/acre.py callers 0x1128cd0

# 修复前基线（用本模块旧版备份重建临时模块目录）
node tools/diagnose-native.mts 'E:\WarThunder\win64\aces.exe' tools/agents/native-core/before-module
```

## 证据文件（compat/evidence/native-core/）

| 文件 | 内容 |
| --- | --- |
| `diagnose-before.txt` / `diagnose-after.txt` | 修复前/后全量诊断输出 |
| `core-after.txt` | local_mp_core 26 站点全 OK 段 |
| `key-rva-bytes.txt` | 上表所有关键指令的 RVA、原始字节、首条反汇编 |
| `dis-do_respawn_player.txt` | `0xd931a0..0xd937f3` 完整反汇编 |
| `dis-aircraft_change_result.txt` | `0xfea0a0..0xfea307` 完整反汇编 |
| `dis-iground_on_dead.txt` | `0x48e960..0x48fac9` 完整反汇编 |
| `dis-mp_construct_local.txt` | `0x63a190..0x63a4f3` 完整反汇编 |
| `dis-gui_state_update.txt` | `0x16c98f0..0x16c9a4b` 完整反汇编 |
| `dis-unit_change_aircraft.txt` | `0x1128cd0..0x1129316` 完整反汇编 |
| `dis-localmp_session_0x191ca60.txt` | LocalMP 会话创建函数（调用链证据） |

## 临时脚本（tools/agents/native-core/）

`acre.py`（签名搜索/反汇编/调用者）、`xrefs.py`（rip-relative 交叉引用）、`pk.py`（掩码 pattern 生成）、`check_new.py`（命中唯一性与捕获值校验）、`apply.py` / `disambiguate.py`（写入变体与消歧）、`evidence.py`（字节证据）。备份 `local_mp_core.before.jsonc` 与 `before-module/` 用于复现修复前状态。

## 剩余工作/说明

- 本任务只改 `local_mp_core.jsonc`；未改原版客户端、上游仓库或其他模块。未运行游戏、未提交 Git。
- 其他模块仍有 56 个失配（如 local_mp_kills 的 iground 子站点、local_mp_loadout、local_mp_players 等），由对应模块负责人处理；core 现已全部就绪，可解除它们对 local_mp_core 的依赖阻塞。