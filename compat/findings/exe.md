# EXE 补丁适配 2.63.0.13

## 结论

目标客户端：`E:\WarThunder\win64\aces.exe`（版本 2.63.0.13，只读，138,341,968 字节，SHA-256 `8d611a766daed57562f81c5ec3febbd5a83c1b87229b78008b9d17654d7c74dd`）。

`compat/patches-263/exe` 共 14 个补丁定义，现已 **14/14 ready、0 unavailable**。新增的两个 `2.63.0.13` variant：

| 补丁 | 2.63 定位站点（RVA） | 写入 RVA / 文件偏移 | 原始字节 → 写入字节 | 汇编 | 结论 |
|---|---:|---:|---|---|---|
| `battle/allow-local-host-player-respawn` | `0x117daf3` | `0x117db24` / `0x117cf24` | `72 35` → `eb 35` | `jmp 0x37` | 14/14 通过 |
| `startup/skip-resource-archive-signature-check` | `0x3d22c10` | `0x3d22c10` / `0x3d22010` | `41 57 41` → `b0 01 c3` | `mov al, 1; ret` | 14/14 通过 |

两个旧 `2.61.0.37` variant 原样保留；`patches.diff` 显示只追加了新 variant 及注释。

## 1. battle/allow-local-host-player-respawn

### 定位

- `Unit::onEvent` 函数边界：`0x1178500..0x117f9d3`（`.pdata`）。这与 `compat/patches-263/native/local_mp_core.jsonc` 的 `unit_on_event` 在本构建的解析结果一致。
- 第二级事件跳转表基址 `0x726098c`（来自 `0x1178599 + 0x60e83f3`），表项 `0xf02f - 0xf026 = 9` 的 32 位有符号相对位移为 `-0x60e6d85`（`0xf9f1927b`），分派目标 `0x1179c07`。
- 从 `0x1179c07` 经 `0x117b6de/0x117b6e5` 的共享日志/通用路径，再到 `0x117da52/0x117da66/0x117dae7` 路径，最终到达本补丁站点 `0x117daf3`。该站点仍在 `Unit::onEvent` 函数内。
- 站点处旧 2.61 特征的结构保持，只是 Unit 的本地玩家指针字段 `[r13+0xf98]` 变为 `[r13+0xf10]`，后续两个重生状态字段 `+0xbf8/+0xbf4` 变为 `+0xc08/+0xc04`。把旧完整 pattern 的这三组立即数/位移替换后，在本 EXE 仍唯一命中 `0x117daf3`。
- 实际 variant 使用从 `0x117daf3` 到第二次调用结束的 0x61 字节掩码特征（相对分支与 RIP 相对位移为 `??`）；在 `.text` 中唯一命中 `0x117daf3`。

### 目标分支

站点起始反汇编（关键部分）：

```asm
0117daf3: mov rcx, rbx
0117daf6: call 0x110aae0
0117dafb: test al, al
0117dafd: je 0x117e704
0117db03: cmp qword ptr [rip + 0x6ea15d5], 0
0117db0b: je 0x117e704
0117db11: mov eax, dword ptr [rip + 0x6ed4509]   ; game mode
0117db17: add eax, -3
0117db1a: mov rdx, qword ptr [r13 + 0xf10]        ; local player
0117db21: cmp eax, 2
0117db24: jb 0x117db5b                            ; original 72 35
0117db26: movzx ecx, byte ptr [rdx + 8]
0117db2a: cmp dword ptr [rdx + 0xc08], 0
...
0117db40: mov edx, 6
0117db45: call 0x16c9a50
0117db4a: mov rcx, r13
0117db4d: mov dl, 1
0117db4f: call 0xc1b730
0117db54: jmp 0x117ecdb
0117db59: xor edx, edx
0117db5b: ...
```

`0x117db24` 的原始两字节为 `72 35`（`jb +0x35`，目标 `0x117db5b`），variant 写入 `eb 35`（`jmp +0x35`，目标同样为 `0x117db5b`）。这与旧 2.61 补丁 `offset=49`、`bytes=eb 35`、`expect_original=72 35` 的改法一致。

## 2. startup/skip-resource-archive-signature-check

### 定位依据

旧的 2.61 入口特征在 2.63 无命中；旧函数已重构，签名检查器本体定位到 `0x3d22c10..0x3d23679`（函数长 0xa69，`.pdata`），依据如下：

1. 函数入口 `0x3d22c10` 直接调用 `0x3d21ea0`；后者在 `0x3d21eb7` 比较 `dword ptr [rax] == 0x78465256`（ASCII `VRFx`，小端 `56 52 46 78`），并检查 VRFx 头部长度/标志，是归档头解析辅助函数。
2. 直接调用 `0x3d22c10` 的站点（`.text` 中搜索 `e8 rel32`）：
   - `0x3d2407e`：位于 `0x3d23740..0x3d24192` 内；该函数在 `0x3d2375f` 加载 `0x7756076` 的字符串 `load_vromfs_dump`。调用后 `0x3d24166` 执行 `test al, al; je 0x3d23c92`。
   - `0x42ad7c5` 与 `0x42ad920`：位于 `0x42ace50..0x42adbb2` 内；该函数解析 VRFx 头/段表，并引用 `!check_vromfs_dump_signature(*checker, sections, &fileNameSpan)`（字符串 RVA `0x79c0286`）。调用后 `0x42ad7ca` 执行 `test al, al; je 0x42ad6d4`，失败时走错误日志/返回路径。
3. `0x3d22c10` 是返回布尔的检查函数：成功路径在 `0x3d2352b` 置 `bpl, 1`，失败路径在 `0x3d22d03/0x3d2351a/0x3d23636` 等清 `ebp`，结尾 `0x3d2364e` 为 `mov eax, ebp` 后返回。因此入口直接返回 1 的改法与 2.61 原补丁语义一致。

### 新 variant

- `written_for: "2.63.0.13"`
- 入口 0x66 字节掩码特征：8 个保存寄存器 push、`sub rsp, 0x148`、参数搬移、取全局分配器、`mov edx, 0x4000` 调虚函数、保存返回指针、初始化栈上 0x4000/0x4000 结构、清零 xmm；RIP 相对位移掩码为 `??`。在 `.text` 中唯一命中 `0x3d22c10`。
- 原始入口前 3 字节 `41 57 41`（`push r15; push r14; push r13` 的前三字节）；写入 `b0 01 c3`（`mov al, 1; ret`）。与旧 variant 的写入字节一致。
- 副作用检查：完整反汇编中该函数只读取 `rdx/r8` 输入并将它们保存在栈/寄存器中，未通过调用者传入的指针写回必需输出；调用者在 `al != 0` 后直接继续原有归档挂载流程。因此入口提前返回 `true` 不会遗漏调用者依赖的输出副作用。

## 验证

| 检查 | 结果 |
|---|---|
| 适配前基线 `check-patches` | 12 ready / 2 unavailable（respawn、startup 均 site not found），退出码 1 |
| 仅写入 respawn 后 | 13 ready / 1 unavailable（startup 仍失败），退出码 1 |
| 两个 variant 均写入后：`.venv\\Scripts\\wtotools.exe check-patches --exe 'E:\\WarThunder\\win64\\aces.exe' --patches compat/patches-263/exe` | **14 ready / 0 unavailable，退出码 0**；输出确认每个 variant 的 asm/data 与 bytes 一致 |
| 官方引擎独立验证 `tools/agents/exe-adapter/verify_official.py` | 从 `upstream/WT-Offline-official/tools/src`（快照 commit `755f9844`）直接导入 `wtotools.pe`、`wtotools.exepatch`；14 ready / 0 unavailable，source_problems=0，14 个补丁的 payload 均在内存中成功应用 |
| 内存应用范围 | 415 个实际变化字节，全部落在计划写入区间；计划外无修改；输入 EXE 前后 SHA-256 相同、原始文件未改动 |
| 新增 variant 选中情况 | respawn 选中 `2.63.0.13` @ `0x117db24`；startup 选中 `2.63.0.13` @ `0x3d22c10`；唯一命中，无歧义错误 |
| 静态证据充分性 | 未运行游戏（按任务要求）；未获得 2.61 二进制，因此旧 variant 回归仅通过“旧 variant 保留 + 新 pattern 包含 2.63 特有栈帧/字段位移”保证，未在 2.61 EXE 上实跑 |

### 独立复核（native-core-adapter，task-13）

native-core-adapter 对启动补丁做了独立只读复核并给出 **CONFIRMED** 结论，已并入本报告结论：

- 穷举直接调用者为 `0x3d2407e`、`0x42ad7c5`、`0x42ad920`，未发现数据函数指针引用。
- 调用方在调用前均比较 VRFx 魔数 `0x78465256`；`0x42ace50` 内引用断言字符串 `!check_vromfs_dump_signature(*checker, sections, &fileNameSpan)`（字符串 RVA `0x79c0286`），其两个调用点分别位于 `0x42ad7c5`、`0x42ad920`。
- 函数内部在 `0x3d22f82` 引用 `%02x` 做摘要十六进制格式化，并有两次对 `0x3d224b0` 的调用；成功/失败返回路径与本报告一致（`0x3d2352b mov bpl,1`、`0x3d23636 xor ebp,ebp`、`0x3d2364e mov eax,ebp`）。
- 字符串 `Vromfs signature checker`（RVA `0x773455e`）的唯一代码 xref 是 `0x3d24f50` 的 getter；对应函数指针位于描述表 `0x6c2f9d0 + 0x30 = 0x6c2fa00`，而检查器在 `0x3d22d38`、`0x3d232cc` 两处加载同一描述表基址作为栈上对象的类型描述符。
- 独立复核确认当前 2.63.0.13 variant 的 pattern 唯一命中 `0x3d22c10`，edit 为 `b0 01 c3`，三处调用点均只测试 `al`，入口直接返回时栈平衡；独立运行 check-patches 同为 14 ready / 0 unavailable。

独立报告：`compat/findings/exe-startup-candidate.md`；独立证据目录：`compat/evidence/exe-startup-helper/`（`key-bytes.txt`、`strings-xrefs-table.txt`、`call-windows.txt`、检查器完整反汇编、`check-patches.txt`）。

### 工具环境备注

`.venv\\Scripts\\wtotools.exe` 当前可运行并通过 14/14；其安装入口指向 `WT-Offline-latest`。从 `upstream/WT-Offline-official/tools/src` 以 `-m wtotools.cli` 启动会因其 `cli/__init__.py` 导入缺失的 `log_commands` 而失败，因此官方源码验证改为直接导入 `wtotools.pe` 与 `wtotools.exepatch` 模块（`verify_official.py`）。官方模块的规划结果同样是 14/14，与 `wtotools.exe` 一致。

## 复现

在仓库根目录 `<REPO_ROOT>` 执行：

```powershell
# 1) 适配后整包检查（写操作仅来自内存规划，不改 EXE）
.venv\Scripts\wtotools.exe check-patches --patches compat/patches-263/exe --exe 'E:\WarThunder\win64\aces.exe'

# 2) 官方源码模块独立验证（含内存应用与 hash 不变检查）
.venv\Scripts\python.exe tools\agents\exe-adapter\verify_official.py

# 3) 重生/启动目标分析与唯一性
.venv\Scripts\python.exe tools\agents\exe-adapter\dump_evidence.py
.venv\Scripts\python.exe tools\agents\exe-adapter\dump_function.py 0x3d22c10

# 4) 补丁差异
.venv\Scripts\python.exe tools\agents\exe-adapter\make_diff.py
```

## 证据文件

以下路径相对 `compat/evidence/exe/`：

| 文件 | 内容 |
|---|---|
| `check-patches-before.txt` | 适配前 12/14，两个失配项 |
| `check-patches-respawn.txt` | 写入 respawn 后 13/14 |
| `check-patches-14-of-14.txt` | 最终 14/14、退出码 0 |
| `official-exepatch-verify.txt` | 官方模块规划、source 一致性、内存应用、415 字节变更、hash 不变 |
| `targets-analysis.txt` | 两个站点的控制流/调用关系、字节、掩码特征唯一性 |
| `startup-checker-0x3d22c10.disasm.txt` | 启动签名检查函数完整反汇编（仅函数边界内） |
| `patches.diff` | 相对官方 2.61 补丁文件，只追加 2.63 variant |
| `sha256.txt` | 目标 EXE、两个补丁定义、官方验证脚本的 SHA-256 |

临时脚本位于 `tools/agents/exe-adapter/`：`re_disasm.py`（pefile+capstone 只读定位/反汇编/调用者搜索）、`dump_evidence.py`、`dump_function.py`、`verify_official.py`、`make_diff.py`。
