# native 2.63.0.13 适配报告：计分、击杀、占点、事件

- 目标客户端：`E:\WarThunder\win64\aces.exe`（2.63.0.13，只读；未运行游戏、未改原版文件）。
- 上游基准：`upstream/WT-Offline-official`（commit `755f9844`）；可编辑副本：`compat/patches-263`。
- 负责模块：`local_mp_scores`、`local_mp_kills`、`local_mp_captures`、`local_mp_events`。
- 约束：只向目标定义追加 `written_for: "2.63.0.13"` variant，旧 `2.61.0.37` variant 逐字节保留；未提交 Git。

## 1. 结果摘要

| 模块 | 定义文件 | 站点 | 新增 2.63 variant | 最终官方诊断 | 实际构建解析器 `resolveNativeModules` |
|---|---|---:|---:|---|---|
| `local_mp_scores` | `local_mp_scores.jsonc` | 2 | 1 | 2/2 OK | AVAILABLE，2/2 |
| `local_mp_kills` | `local_mp_kills.jsonc` | 26 | 16 | 26/26 OK | AVAILABLE，26/26 |
| `local_mp_captures` | `local_mp_captures.jsonc` | 5 | 1 | 5/5 OK | AVAILABLE，5/5 |
| `local_mp_events` | `local_mp_events.jsonc` | 5 | 3 | 5/5 OK | AVAILABLE，5/5 |

四个文件相对上游均只有新增行、没有删除或改动旧行：`local_mp_scores.jsonc` +8、`local_mp_kills.jsonc` +264、`local_mp_captures.jsonc` +8、`local_mp_events.jsonc` +42。

最终命令与结果：

- `node tools/diagnose-native.mts 'E:\WarThunder\win64\aces.exe' compat/patches-263/native` → `SUMMARY sites=180 ok=174 missing=6`；上表四个模块的全部站点均为 `OK`。
- `node tools/agents/native-scores-kills/resolve.mts 'E:/WarThunder/win64/aces.exe' compat/patches-263/native --verbose` → 四个模块全部 `AVAILABLE`（scores 2/2、kills 26/26、captures 5/5、events 5/5），且 `chooseVariant` 未报多变体冲突。
- 剩余 6 个 MISSING / 8 个 resolver FAILURES 均属其他模块范围：`local_mp_ground_ai`（`ground_ai_set_lock_on`）、`local_mp_damage_notifications`（`breech_fire_update`）、`local_mp_nuke`（`shell_instant_win`）及其依赖模块。

## 2. 本适配器直接修改的站点（scores / captures / events）

### 2.1 `local_mp_scores.jsonc`

| 站点 | 使用 variant | RVA | 捕获（十进制 / 十六进制） | 2.63 变化与依据 |
|---|---|---|---|---|
| `datablock_get_real` | 新增 2.63.0.13 | `0x52a5c50` | 无 | 旧 pattern 唯一变化是包装函数之后的下一个函数 prologue：`48 89 d7 48 89 ce` 变为 `4c 89 c7 48 89 d3 48 89 ce`。新 pattern：`48 83 ec 28 f3 0f 11 54 24 24 4c 8d 44 24 24 e8 ?? ?? ?? ?? 90 48 83 c4 28 c3 cc cc cc cc cc cc 56 57 53 48 83 ec 30 4c 89 c7 48 89 d3 48 89 ce 48 8d 15`，全局唯一。包装体调用 `0x2ee5380`（DataBlock getReal 实现），下一函数 RIP 引用字符串 `datablock_getReal`。 |
| `mission_score_params` | 旧 2.61.0.37 自动命中 | `0x13acbc2` | `custom_score_params=1800 (0x708)` | 旧 within pattern 的 `48 8d 88 ?? ?? ?? ??` 在 2.63 命中 `48 8d 88 08 07 00 00`（`lea rcx,[rax+0x708]`），通配捕获自动得到新结构体偏移 `0x708`，无需新增 variant。 |

### 2.2 `local_mp_captures.jsonc`

| 站点 | 使用 variant | RVA | 捕获（十进制 / 十六进制） | 2.63 变化与依据 |
|---|---|---|---|---|
| `capture_complete_call` | 新增 2.63.0.13 | `0x1301d5b` | `set_owner=19886032 (0x12f6fd0)` | 2.61 旧 pattern 在 2.63 失配原因是 `test rax,rax` 之后插入了 `4c 8b 74 24 30`（`mov r14,[rsp+0x30]`）。新 pattern：`e8 ?? ?? ?? ?? 48 8b 0d ?? ?? ?? ?? 48 8b 05 ?? ?? ?? ?? 48 85 c0 4c 8b 74 24 30 74 ?? 80 3d ?? ?? ?? ?? 00 75 ?? 80 3d ?? ?? ?? ?? 00 75 ?? 48 8d 50 70`，capture `set_owner` offset=1 rel32；全局唯一，捕获目标等于 `capture_set_owner` 站点 `0x12f6fd0`。该 call 的返回地址 `0x1301d60` 正是 `is_capture_completion()` 比对值，且其后加载全局并 `lea rdx,[rax+0x70]`，与旧占点完成路径一致。 |

其余站点由旧 variant 命中：`capture_cta_logic=0x12fb4e0`、`capture_set_owner=0x12f6fd0`（`owner=112 / 0x70`）、`capture_team_power=0x12f8170`、`capture_unit_power_call=0x12f82dc`（`function=19890144`）。

### 2.3 `local_mp_events.jsonc`

| 站点 | 使用 variant | RVA | 捕获 `call`（十进制 / 十六进制目标） | 2.63 变化与依据 |
|---|---|---|---|---|
| `caller_hit_crit` | 新增 2.63.0.13 | `0x113071a` | `3937008 (0x3c12f0)` | 旧 pattern 仅单位 army 字节偏移由 `0x1010` 变为 `0xf88`：`0f b6 8f 10 10 00 00` → `0f b6 8f 88 0f 00 00`。新 pattern 与旧版同构（94 字节，`lea_at` 不变，`call` capture offset=90 rel32），调用目标 `0x3c12f0` 位于 dispatch 函数群，紧跟 `dispatch_assist` 之前（相对间距与旧版一致）；全局唯一。 |
| `caller_severe_damage` | 新增 2.63.0.13 | `0x600143` | `3938784 (0x3c19e0)` | 调用序列寄存器重命名（`rsi/rdi` → `rdi/r14`），调用后 `movzx ebp,[rdi+0x674]`（旧 `[rsi+0x6d4]`）。新 pattern 从 `0f b7 47 08 25 ff 07 00 00 ...` 到 `... 0f b6 af 74 06 00 00`，`call` capture offset=82 rel32；命中 2.63 中调用 `0x3c19e0` 的同一旧路径（`0x5fff10` 函数，旧 2.61 对应 `0xe55afa`），全局唯一。 |
| `caller_naval_damage` | 新增 2.63.0.13 | `0xe2ea7a` | `3931328 (0x3bfcc0)` | 旧 pattern 两处结构体偏移变化：zone `0xf90` → `0xf08`，unit `0xae8` → `0xcf0`，其余指令序列一致。新 pattern 108 字节，`call` capture offset=104 rel32；目标 `0x3bfcc0` 与旧 `dispatch_naval_damage` 相对 `dispatch_assist` 的位置关系一致，全局唯一。 |

其余站点由旧 variant 命中：`dispatch_assist=0x3c1580`、`offender_assist=0x4d0146`（`assist_sent=328 / 0x148`）。

`caller_hit_crit` / `caller_severe_damage` / `caller_naval_damage` 的完整 2.63 pattern 见 `compat/patches-263/native/local_mp_events.jsonc` 对应 variant，反汇编证据见 `compat/evidence/native-scores-kills/disasm-caller_*.txt`。

## 3. `local_mp_kills.jsonc`（由 native-kills-stats 完成，本适配器已复核 diff 与解析结果）

### 3.1 新增 2.63.0.13 variant 的 16 个站点

| 站点 | RVA | 捕获（十六进制） | 定位/pattern 变化要点 |
|---|---|---|---|
| `on_unit_dead_once` | `0xf87740` | `skip_kill=0x30c8` | signature 仅在 `cmp byte ptr [rcx+disp32],0` 的偏移由 `0x3058` 变为 `0x30c8`；其余 prologue/movaps/jne/call 一致，capture offset=46。 |
| `ground_bailout` | `0x48efde` | `bailout_dead=0x38d4` | 位于 `iground_on_dead`（`0x48e960`）；新结构体偏移 `0x38d4`（旧 `0x3888`），jne 后由 `mov rcx,[rsp+0x130]` 变为 `lea rax,[rbx+0xc70]`。新 pattern：`80 be ?? ?? ?? ?? 00 0f 85 ?? ?? ?? ?? 48 8d 83 ?? ?? ?? ?? 48 85 db 48 8d 0d`。 |
| `ground_offenders` | `0x48f022` | `unit_type=0x8c`, `offenders_count=0x17b8`, `offenders=0x17a8`, `offender_size=0x160`, `killer_uid=0x1a40`, `killer=0x19e8`, `killer_pid=0x1a08` | 在 `cmp word ptr [rsi+0x8c],5` 与 `jne` 之间插入 `mov [rsp+0x150],rdi` 的 8 字节编码 `48 89 bc 24 50 01 00 00`；captures 偏移相应更新为 3/24/40/47/54/70/78。 |
| `stat_kills` | `0x125ade0` | `field=0x9e8` | 13 个 `stat_*` 共性：旧 pattern 中 `mov rcx,r14`（`4c 89 f1`）变为 `mov rcx,rbx`（`48 89 d9`）。12 个 short 字段新 pattern：`44 0f bf 86 ?? ?? ?? ?? 48 89 d9 48 8d 15 ?? ?? ?? ??`，`lea_at=11`，field offset=4。 |
| `stat_ground_kills` | `0x125adf7` | `field=0x9ee` | 同上。 |
| `stat_human_kills` | `0x125ae0e` | `field=0x9f0` | 同上。 |
| `stat_naval_kills` | `0x125ae25` | `field=0x9f2` | 同上。 |
| `stat_team_kills` | `0x125ae3c` | `field=0x9ea` | 同上。 |
| `stat_ai_kills` | `0x125ae53` | `field=0x9f4` | 同上。 |
| `stat_ai_ground_kills` | `0x125ae6a` | `field=0x9f6` | 同上。 |
| `stat_ai_naval_kills` | `0x125ae81` | `field=0x9f8` | 同上。 |
| `stat_assists` | `0x125ae98` | `field=0x9fc` | 同上。 |
| `stat_deaths` | `0x125aeaf` | `field=0x9ec` | 同上。 |
| `stat_capture_zone` | `0x125aec6` | `field=0x9fe` | 同上。 |
| `stat_score` | `0x125aef3` | `fallback=0x2d8`, `score=0x8f8` | pattern：`44 0f bf 86 ?? ?? ?? ?? 8b 86 ?? ?? ?? ?? 44 39 c0 44 0f 4f c0 48 89 d9 48 8d 15 ?? ?? ?? ??`，`lea_at=24`，field offsets 4/10 保持。 |
| `stat_award_damage` | `0x125af17` | `field=0xa10` | pattern：`44 8b 86 ?? ?? ?? ?? 48 89 d9 48 8d 15 ?? ?? ?? ??`，`lea_at=10`，field offset=3。 |

注意：Lead 早期模糊匹配给出的 `0x125b60c/623/63a` 是 `footballGoals/footballAssists/footballSaves`，已人工否定；真实通用字段全部位于 `0x125ade0..0x125af28` 的 scoreboard 字段写入块。

### 3.2 依赖 core 恢复或旧 variant 自动命中的站点（未新增 variant）

| 站点 | variant | RVA | 捕获（十六进制） | 说明 |
|---|---|---|---|---|
| `mplayer_add_score` | 2.61.0.37 | `0x61bdc0` | — | 旧 variant 直接命中 |
| `mplayer_score` | 2.61.0.37 | `0x61bdfd` | `score=0x8f8` | 旧 variant |
| `mplayer_stat_sync` | 2.61.0.37 | `0x61c0e8` | `dirty=0xa20`, `payload=0xa40` | 旧 variant |
| `net_mark_dirty` | 2.61.0.37 | `0x2f4fbf0` | — | 旧 variant |
| `unit_severe` | 2.61.0.37 | `0xf87807` | `severe_idx=0x650`, `severe_uid=0x6a8`, `severe_pid=0x670` | 父站点 `on_unit_dead_once` 恢复后，旧 within 通配 pattern 自动定位到新函数内并捕获新偏移 |
| `ground_death_flags` | 2.61.0.37 | `0x48e9f4` | `already_dead=0x2175`, `dead_silent=0x1c89` | 父站点 `iground_on_dead` 由 core 修复为 2.63 variant 后，旧通配 pattern 自动命中 |
| `iground_award_assists` | 2.61.0.37 | `0x4cfdf0` | `choose_offender=0x498` | 旧 variant |
| `offender_fields` | 2.61.0.37 | `0x4d00e2` | `unit_army=0xf88`, `army=0x1c`, `uid=0x58`, `pid=0x20` | 旧通配 pattern 自动捕获新偏移 |
| `stat_air_severe` | 2.61.0.37 | `0x13d8f6c` | `field=0xa16` | 旧 variant |
| `stat_ship_severe` | 2.61.0.37 | `0x13d8f98` | `field=0xa18` | 旧 variant |

完整逐字节原字节/pattern 明细见 `compat/evidence/native-scores-kills/kills-263-sites.md`。

## 4. 复现与证据

```powershell
# 官方诊断（最终结果：174/180 OK；本任务四个模块全部 OK）
node tools/diagnose-native.mts 'E:\WarThunder\win64\aces.exe' compat/patches-263/native

# 实际构建解析器（带 requires 与 chooseVariant 唯一性检查）
node tools/agents/native-scores-kills/resolve.mts 'E:/WarThunder/win64/aces.exe' compat/patches-263/native --verbose
```

证据目录：`compat/evidence/native-scores-kills/`：

| 文件 | 内容 |
|---|---|
| `baseline.txt` | 适配前 2.63 原生基线诊断 |
| `final-diagnose.txt` | 最终官方诊断完整输出（四个模块全 OK，总体 174/180） |
| `final-resolver.txt` | 最终 `resolveNativeModules` 输出（四模块 AVAILABLE 及各站点 variant/RVA） |
| `disasm-datablock_get_real.txt`、`disasm-mission_score_params.txt` | scores 两个站点的反汇编证据 |
| `disasm-capture_complete_call.txt` | captures 占点完成 call 及 setArmy 参数证据 |
| `disasm-caller_hit_crit.txt`、`disasm-caller_severe_damage.txt`、`disasm-caller_naval_damage.txt` | events 三个伤害派发调用者证据 |
| `kills-263-sites.md`、`kills-263-evidence.json`、`kills-263-variants.txt`、`kills-263-old-variants.txt`、`kills-263-final-diagnose.txt`、`kills-263-resolver.txt` | kills 模块逐站点字节/pattern/捕获、旧 variant 保留与诊断证据 |

## 5. 边界与遗留

- 本适配器只修改分配范围内的四个 `compat/patches-263/native/local_mp_{scores,kills,captures,events}.jsonc` 与 `compat/findings/native-scores-kills.md`、`compat/evidence/native-scores-kills/`、`tools/agents/native-scores-kills/`、`tools/agents/native-kills-stats/`；未改原版客户端或上游。
- 四个模块的站点定位与依赖链已全部通过；其他模块（ground_ai、damage_notifications、nuke 及其依赖方）仍待各自 owner 修复后，整包 native 才全部可用。
- 本次仅做静态定位与补丁定义适配，未运行游戏进行实机战斗验收。