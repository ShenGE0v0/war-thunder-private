# native players / ground_ai / loadout / damage / nuke — 2.63.0.13 适配记录

目标：`E:\WarThunder\win64\aces.exe`（War Thunder 2.63.0.13，只读）。官方上游 `upstream/WT-Offline-official`（commit 755f9844）为唯一基准；可编辑补丁在 `compat/patches-263/native/`。

## 结果总览

最终 `node tools/diagnose-native.mts 'E:\WarThunder\win64\aces.exe' compat/patches-263/native`：

- **全模块：`SUMMARY sites=180 ok=174 missing=6`**（本轮开始前为 ok=110 missing=70；随后 core 就绪后为 ok=141 missing=39）。
- 本任务负责的 9 个模块中，**8 个模块的全部站点已 OK**：local_mp_players、local_mp_atgm_launch、local_mp_loadout、local_mp_decal_slots、local_mp_hit_feedback、local_mp_nav_boundary 站点级 OK；local_mp_ground_ai 缺 1 个根站点（连带 1 个 within）；local_mp_damage_notifications 缺 1 个根站点（连带 1 个 within）；local_mp_nuke 缺 2 个根站点。
- 证据：`compat/evidence/native-players-ground/diagnose-before.txt`、`diagnose-after.txt`、`my-modules-after.txt`、`key-bytes.txt`。
- 本轮只修改了分配范围内的 9 个 `compat/patches-263/native/local_mp_*.jsonc`；未改原版游戏、上游、其他模块；未运行游戏；未提交 Git。

## 已追加的 2.63.0.13 变体（14 个，全部 diagnose OK）

| 模块 | 站点 | 2.63 RVA | 定位方法 | 关键字节/语义变化 | 2.63 捕获值 |
| --- | --- | --- | --- | --- | --- |
| players | mplayer_init_matching | 0x61b150 | signature | `mov [rcx+0xc90],rdx` → `[rcx+0xca0]`（`a0 0c 00 00`），其余前缀同旧签名 | — |
| players | mplayer_clear_before_lobby | 0x6160b0 | signature | 首个 `cmp dword [rcx+0xc0c],0` → `[rcx+0xc1c],0`（`1c 0c 00 00`） | — |
| ground_ai | ground_ai_mission_binding | 0xb3c750 | string_ref `call_mission_action`, lea_at=0 | 绑定注册尾：`or byte [rsi+0x130],4; mov [rsi+0x1b0],rax` → `[rsi+0x120]` / `[rsi+0x198]` | action = 0xb3c6c0（thunk 入口） |
| ground_ai | ground_ai_move_annotation | 0xae0f63 | signature | `inactive` 字面量仍为 `movabs rax,'inactive'`；`[rbx+0x1a8]`→`[rbx+0x190]`，`[rsp+0xa0]`→`[rsp+0x80]`；r9d 立即数保持通配 | inactive = 0x51 (81) |
| atgm_launch | atgm_weapon_update_binding | 0xc877b0 | string_ref `updateGunsAndCannons`, lea_at=0 | 同 ground_ai 绑定注册尾变化（0x120/0x198） | thunk = 0xc87790（jmp 0x15e1ad0） |
| nav_boundary | nav_boundary_binding | 0xb3fbc0 | string_ref `::bind_dascript::das_is_in_battle_area_ex`, lea_at=7 | 同绑定注册尾变化；pattern 起点为前一条 lea，字符串 lea 位于 +7 | inside = 0xb3fbb0 |
| decal_slots | decal_slot_rule | 0xdf8699 | signature | `lea edx,[rax*2+2]`（`8d 14 45`）→ `lea eax,[rax*2+2]`（`8d 04 45`），随后 `mov [rsi+0x374],eax` | settings=0x804a900, option=0x2030 (8240), eligible=0x9ba0e0 |
| damage_notifications | avionics_damage | 0x1101d40 | signature | 栈帧 `sub rsp,0x58`→`sub rsp,0x88`；保存 `xmm6` 于 `[rsp+0x70]`；函数体首个 case `mov rax,[rsi+8]` | unit = 0x08 |
| loadout | refl_targeting | 0x11290bc | within unit_change_aircraft | `movss xmm1,[rsi+0xb20]` → `[rsi+0xa98]`；rdx 字段偏移仍 0xdc | gun_convergence = 0xdc (220) |
| loadout | refl_vertical_targeting | 0x11290fc | within unit_change_aircraft | `movzx eax,byte [rdx+0xe0]`→`[rdx+0xe1]`；`cmp [rsi+0xb48],al`→`[rsi+0xac0],al` | vertical_targeting = 0xe1 (225) |
| loadout | refl_bomb_fuse | 0x1129131 | within unit_change_aircraft | `movss xmm1,[rsi+0xb70]` → `[rsi+0xae8]`；rdx 字段偏移仍 0xe4 | bomb_fuse = 0xe4 (228) |
| loadout | change_req_bullets | 0x33d9ff | within econ_clear | 向量 `[rsi+0xf608]/[rsi+0xf610]`→`[rsi+0xf668]/[rsi+0xf670]`；尾部 `lea rcx,[rsi+0xf5e0]`→`[rsi+0xf640]` | bullets_begin=0xf668 (63080), bullets_end=0xf670 (63088) |
| hit_feedback | hit_mark_send | 0x205fe80 | string_ref `CmdShowHitMark`, lea_at=0 | Clang 重写 CmdShowHitMark 单播包装体：同字符串 3 处引用中仅此处 `lea rdx,[CmdShowHitMark]` 且后接 `movq xmm1,rdx`；完整掩码到调用公共发送器 | send = 0x4cfad70 (80719216) |
| nuke | mission_vars_value | 0x12fc286 | within cta_logic_action | 旧尾部 `mov rbp,rcx` 变为 `mov [rsp+0x1a0],rcx`；pattern 收敛到 `mov rcx,rax` 前 | value = 0x08 |

### 说明 / 复用旧变体（未新增，避免歧义）

- **mplayer_used_spares**：父站点 mplayer_clear_before_lobby 修复后，旧 within pattern 在新函数 `0x6160b0..0x616c18` 内直接命中 `0x616b39`，`used_spares=0x520`（`cmp dword [rsi+0x520],0; je; lea rcx,[rsi+0x500]`），数值未变。
- **avionics_exit_optic**：旧 within pattern 在新父函数内字节完全相同，旧 variant 直接命中 `0x1101f9c`；新增 2.63 variant 会触发 `2.61.0.37 and 2.63.0.13 all apply` 歧义，已回退为仅保留旧 variant。capture call = `0x1740660`（`add rcx,0xb28; mov ebx,edx; mov edx,1; mov r8b,1; call`）。
- **hit_event_offender / hit_watched_hero / hit_parts_feedback / hit_shell_hint_call / respawn_spawn / change_req_slot / refl_objects / refl_names / mplayer_gui_state / mission_*_country**：core 的 2.63 锚点就绪后旧 within 变体直接命中，无需改动。

### 定位要点（可复现）

- 工具：`tools/agents/native-players-ground/wt.py`（pefile+capstone 反汇编/模式搜索/函数范围）、`xref.mjs`（逐字节扫描 .text 的 RIP-relative/rel32 引用）、`patgen.py`（按指令自动掩码生成 pattern）、`apply_variants.py`（向 JSONC 的 variants 数组追加对象，备份在 `before/`）、`make_evidence.py`。
- 三个 daScript 成员绑定（call_mission_action / updateGunsAndCannons / das_is_in_battle_area_ex）在 2.63 的注册 thunk 形态相同：`lea rdx,[字符串]; lea r8,[…]; call 0x3a8c430; or byte [rsi+0x120],4; lea rax,[vtable]; mov [rsi],rax; lea rax,[thunk]; mov [rsi+0x198],rax`。因此旧 pattern 的 `30 01`、`b0 01` 失配；新 variant 通配 thunk/字符串位移并在 offset 39 捕获 thunk。
- 注意 `call_mission_action` 在 .rdata 中与 `::bind_dascript::das_call_mission_action` 后缀合并，`lea rdx` 指向后缀地址 `0x776b4df`；string_ref 的 `string` 仍写 `call_mission_action`（保持与旧 variant 一致）。nav 的字符串 lea 是 `lea r8`（位于 pattern +7），故 `lea_at=7`，pattern 起点为前一条 `lea rdx`。
- `hit_mark_send` 的 CmdShowHitMark 有 3 处 lea 引用（0x205fd33 lea r10、0x205fe80 lea rdx、0x20680ab lea r10）；Clang 重写后旧长 pattern 失效，新 variant 用完整 156 字节掩码，string_ref 过滤后仅 0x205fe80 命中。

## 未解决站点（4 个）与阻塞分析

| 模块 | 站点 | 现状 | 已核查内容 |
| --- | --- | --- | --- |
| ground_ai | ground_ai_set_lock_on | 旧签名 0 命中 | 2.63 由 Clang 21.1.8 重编译（见 .rdata 构建路径字符串），旧 MSVC 寄存器分配/序言整体失效。已扫描所有 `mov rdx,[rax]; mov rcx,rax; call [rdx+slot]; test al,mask` 形态（30 处）及 `xor cl,1` 索引字节翻转（24 处），没有可确认的 GroundModel::setLockOn；直接地址推算（旧 0x46f8c0 + 邻近锚点位移）落入无关大函数 0x4d65a0。 |
| ground_ai | ground_ai_set_lock_on_toggle | 父站点不可用 | 旧 pattern 依赖 set_lock_on 的函数范围；一旦根站点找到，可按旧 pattern 的语义（`guidance_lock_result`、`lock_on_prev`、`lock_on_req`）在新函数内重找。 |
| damage_notifications | breech_fire_update | 旧长序言 0 命中 | 旧 pattern 前 10 个 xmm 保存前缀在新版可匹配 41 个函数，但逐一检查均非该函数（无 12 参数/3 浮点栈参/`[rcx+unit]` 读取特征）。HUD_MSG_EVENT 通知器 0x1b3da60 的 62 处直接调用中也没有旧 `b9 09… ba e4 01 00 00` 形态，推测 Clang 重排/内联或通知路径变化。 |
| damage_notifications | breech_damage_notice | 父站点不可用 | within breech_fire_update；旧 pattern `b9 09 00 00 00 ba e4 01 00 00 45 31 c0 45 31 c9 e8` 在新版无全局命中。 |
| nuke | shell_explode | 旧序言 0 命中 | 旧 `sub rsp,0x2a8` + 10 个 xmm 保存前缀在新版可匹配 14 个函数，但后续寄存器/栈帧均不同；检查外部调用者（0xd0d1c0/0x17cf4f0/0x46dffd0/0x4b75e90 等）均不像 shell 爆炸入口；Clang 重排导致无法高置信定位。 |
| nuke | shell_instant_win | 旧 within pattern 0 命中；且存在 ABI/语义变化 | 见下节。 |

### shell_launch 在 2.63 的结构性变化（需 C 侧配合，非纯 JSON 可修）

- 旧 `shell_launch` signature 仍唯一命中 `0x3521ac0`（函数范围 `0x3521ac0..0x3522ade`），但函数已被 Clang 重写为 **8 个参数**（调用点 0x35161f5、0x3518d3d、0x3522d4d 均压入 4 个栈参数）。
- 新入口：`push r15..rbx; sub rsp,0x230`；`rdi=rcx`（第1参只读输入结构），`rsi=[rsp+0x290]` 是**第5个参数**（输出记录指针），`rbx=r8`。函数从 rdi 读取浮点/标志并写入 rsi。
- 新记录标志写入：`0x3522941: c6 46 68 00`（清零）与 `0x3522a33: c6 46 68 01`（置1），即 `byte [rsi+0x68] = 1`；分支入口在 0x352243a/0x3522453/0x352261c/0x3522635/0x3522857/0x352289c（`jae 0x3522a33`）。
- 现有 `local_mp_nuke.c` 的 `ShellLaunchFn` 仍是 6 参数，`hook_shell_launch` 通过 `*(uint8_t**)((uint8_t*)launch + LMP_SHELL_LAUNCH_OFF_RECORD)` 取记录并读 `record[LMP_SHELL_REC_OFF_INSTANT_WIN]`。在 2.63 中记录指针来自第5参，标志位于 +0x68，旧 C 逻辑无法仅靠捕获值恢复。需要 C 侧把 hook 改为 8 参数并用 arg5+0x68（或等价）判断；JSON 中 `shell_instant_win` 需与 C 侧同步定义 capture。为避免写入语义错误的 variant，本轮未改该站点。
- 相关完整反汇编：`compat/evidence/native-players-ground/shell_launch_263.asm`。

## 对模块可用性的影响（供集成判断）

- `local_mp_players`、`local_mp_loadout`、`local_mp_decal_slots` 站点全 OK（但仍受 requires 链约束）。
- `local_mp_ground_ai` 因 set_lock_on 失配不可用，进而 `local_mp_atgm_launch`、`local_mp_nav_boundary`（requires ground_ai）即使自身站点全 OK 也整体不可用。
- `local_mp_damage_notifications` 因 breech_fire_update 失配不可用；`local_mp_hit_feedback` requires 它，同样受影响。
- `local_mp_nuke` 因 shell_explode/shell_instant_win 失配不可用。

## 复现命令

```powershell
# 最终诊断（只读）
node tools/diagnose-native.mts 'E:\WarThunder\win64\aces.exe' compat/patches-263/native
# 关键字节证据
.\.venv\Scripts\python.exe tools\agents\native-players-ground\make_evidence.py
# 从备份重建本轮变体（先复制 before/*.jsonc 回 compat/patches-263/native/）
.\.venv\Scripts\python.exe tools\agents\native-players-ground\apply_variants.py
```
