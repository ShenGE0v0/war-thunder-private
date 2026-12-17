# native lock / breech continued — 2.63.0.13

任务：继续定位 `local_mp_ground_ai.ground_ai_set_lock_on`（含 toggle）与 `local_mp_damage_notifications.breech_fire_update`（含 breech_damage_notice）。

## 结论

官方 Gitea PR #8（feat/patches support 2.63.0.11/0.13，head bb0d4852）已经提供这四个站点的完整 2.63 变体。已从本地 `upstream/WT-Offline-2.63/patches/native/` 读取，并在目标 `E:\WarThunder\win64\aces.exe`（2.63.0.13）上逐条手工验证：**四个 pattern 均全局唯一命中 1 处，捕获值与语义吻合**。按 Lead 指示，本轮**未修改 `compat/patches-263`**；之前 task-10 的改动保留为备选证据。

## 官方 2.63 变体验证结果

| 站点 | 官方 written_for | 定位方法 | 2.63.0.13 命中 RVA | 捕获值 |
| --- | --- | --- | --- | --- |
| ground_ai_set_lock_on | 2.63.0.11 | signature（Clang 表驱动查找） | 0x4dae00（全局唯一；位于无 .pdata 的叶代码区） | unit_weap=0x1038 (4152), guidance_locks=0x1388 (5000), guidance_locks_stride=0x58 (88), guidance_locks_map=0x1398 (5016), guidance_locks_count=0x13a0 (5024) |
| ground_ai_set_lock_on_toggle | 2.63.0.11 | signature（官方改为全局 signature，不再 within） | 0x4dae42（全局唯一） | guidance_lock_result=0x3c (60), lock_on_prev=0x3153 (12627), lock_on_req=0x314b (12619) |
| breech_fire_update | 2.63.0.11 | signature（Clang 栈帧 e8 01） | 0x15415c0（函数 0x15415c0..0x1542a4d） | unit=0x08 (8) |
| breech_damage_notice | 2.63.0.11 | signature（官方改为全局 signature；通知点被拆到独立函数） | 0x153cf20（函数 0x153ccf0..0x153d091） | id=0x1e4 (484), deliver=0x1b3d680 |

### 关键字节 / 语义

**ground_ai_set_lock_on @0x4dae00**

```
004dae00: 45 85 c0                test r8d, r8d
004dae03: 78 63                   js 0x4dae68
004dae05: 4c 8b 89 38 10 00 00     mov r9, qword ptr [rcx + 0x1038]   ; unit_weap
004dae0c: 45 3b 81 a0 13 00 00     cmp r8d, dword ptr [r9 + 0x13a0]   ; guidance_locks_count
004dae15: 49 8b 81 98 13 00 00     mov rax, qword ptr [r9 + 0x1398]   ; guidance_locks_map
004dae1f: 4a 0f bf 04 40           movsx rax, word ptr [rax + r8*2]
004dae29: 4d 8b 81 88 13 00 00     mov r8, qword ptr [r9 + 0x1388]    ; guidance_locks
004dae35: 4c 6b c8 58              imul r9, rax, 0x58                 ; guidance_locks_stride
```

2.63 不再内联 slot 指针，而是通过 group→slot 表、0x58 字节锁条目数组查 GuidanceLock；官方 C/值绑定相应改用 `guidance_locks_map/count/stride`（旧 2.61 变体的 `guidance_locks_slot1` 捕获名不适用于此变体）。

**ground_ai_set_lock_on_toggle @0x4dae42**

```
004dae42: 41 83 78 3c 00          cmp dword ptr [r8 + 0x3c], 0   ; guidance_lock_result
004dae47: 41 0f 9f c0             setg r8b
004dae4b: 66 83 f8 07             cmp ax, 7
004dae51: 44 30 c2                xor dl, r8b
004dae54: 74 12                   je 0x4dae68
004dae56: 0f b6 94 01 53 31 00 00  movzx edx, byte ptr [rcx + rax + 0x3153] ; lock_on_prev
004dae5e: 80 f2 01                xor dl, 1
004dae61: 88 94 01 4b 31 00 00     mov byte ptr [rcx + rax + 0x314b], dl     ; lock_on_req
004dae68: c3                      ret
```

**breech_fire_update @0x15415c0**：Clang 栈帧为 `sub rsp,0x1e8`，xmm15..xmm6 保存于 `[rsp+0x1d0]`..`[rsp+0x140]`，参数保存槽相应变化（`[rsp+0x108]`/`[rsp+0xf8]`/`[rsp+0x100]`，浮点参数 `[rsp+0x270]`），offset 147 捕获 `unit=0x08`。

**breech_damage_notice @0x153cf20**：Clang 把通知点拆出；`c7 44 24 40 e4 01 00 00`（id=0x1e4）后设置 `byte [rsp+0x38]=1`, `float [rsp+0x30]=-1.0f`, `[rsp+0x28]=0`, `[rsp+0x20]=-1`，`mov ecx,9; xor r8d,r8d; xor r9d,r9d; call 0x1b3d680`。因此官方 2.63 变体使用全局 signature 而非 within(breech_fire_update)，并捕获 `deliver=0x1b3d680`（与 barrel 通知的 deliver 0x1b3da60 不同，需配套官方 PR 的 C 侧逻辑）。

## 复现

```powershell
.\.venv\Scripts\python.exe tools\agents\native-lock-breech-continued\verify_official.py
```

脚本在只读目标 exe 上重新执行官方四个 pattern 并打印命中数、RVA、捕获值、原始字节与反汇编。

## 证据文件（compat/evidence/native-lock-breech-continued/）

- `official-verification.txt`：四站点唯一命中、捕获值、反汇编。
- `official-local_mp_ground_ai.263.jsonc`、`official-local_mp_damage_notifications.263.jsonc`：官方 PR 对应文件副本。
- 验证脚本：`tools/agents/native-lock-breech-continued/verify_official.py`。

## 说明

- 本轮遵守 Lead 最新指示，未修改 `compat/patches-263/`、未运行游戏、未提交 Git。
- 之前 task-10 手工适配的 14 个变体与证据仍保留在 `compat/findings/native-players-ground.md`、`compat/evidence/native-players-ground/`，作为 PR 基线之外的备选证据。
- 最终集成以官方 PR #8 为准；其 `patches/versions/2.63.0.13.jsonc` 已存在，2.63 变体标注为 `written_for: 2.63.0.11` 并覆盖 2.63.0.13。
