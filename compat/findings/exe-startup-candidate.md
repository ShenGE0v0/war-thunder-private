# 2.63.0.13 启动签名校验函数确认：`0x3d22c10` = `check_vromfs_dump_signature`

结论：**证实** Lead 的候选。`E:\WarThunder\win64\aces.exe`（2.63.0.13，TimeDateStamp `0x6b22bd6f`，ImageBase `0x140000000`）中，**`0x3d22c10..0x3d23679`（大小 `0xa69`）就是资源包 VRFx 签名校验函数 `check_vromfs_dump_signature`**。返回值为 `bool`（`al`/`eax`），成功为 1，失败为 0。

`compat/patches-263/exe/startup/skip-resource-archive-signature-check/patch.jsonc` 现有的 2.63.0.13 variant（由 exe-adapter 写入，我未编辑该文件）已可唯一命中 `0x3d22c10` 并通过校验。

## 证据链

### 1. 调用者断言字符串直接点名 `check_vromfs_dump_signature`

在 `.rdata` 的 RVA `0x79c0286` 存在断言表达式字符串：`!check_vromfs_dump_signature(*checker, sections, &fileNameSpan)`；它在函数 `0x42ace50..0x42adbb2` 中被 `0x42ad70a`、`0x42ad84c` 两处引用，作为条件触发日志 `'%s(%d): condition triggered: %s'` 的表达式参数。

同函数内有两处对 `0x3d22c10` 的直接调用，调用前先判断 `VRFx` 魔数（`cmp dword ptr [rsp+0x90], 0x78465256`，即字节 `56 52 46 78` = "VRFx"，位于 `0x42ad77d` 与 `0x42ad8d9`）：

| 调用点 | 调用后指令 | 结果为 0（al=0）的去向 | 含义 |
| --- | --- | --- | --- |
| `0x42ad7c5: call 0x3d22c10` | `0x42ad7ca: test al, al` | `0x42ad7d0: je 0x42ad6d4`（失败回退分支） | 校验失败则不接受该 dump |
| `0x42ad920: call 0x3d22c10` | `0x42ad929: test al, al` | `0x42ad92b: je 0x42ad816` → 构造并打印 `!check_vromfs_dump_signature(...)` 断言路径 | 只有返回 al=1 才跳转到 `0x42adb74` 正常继续 |

```text
42ad7b3: lea rdx, [rsp+0x30]
42ad7b8: lea r8,  [rsp+0xd0]
42ad7c0: mov rcx, qword ptr [rsp+0x28]
42ad7c5: call 0x3d22c10
42ad7ca: test al, al
42ad7cc: mov ecx, dword ptr [rsp+0x24]
42ad7d0: je 0x42ad6d4
42ad7d6: ... ; success path

42ad910: lea rdx, [rsp+0x30]
42ad915: lea r8,  [rsp+0xc0]
42ad91d: mov rcx, r13
42ad920: call 0x3d22c10
42ad925: mov ecx, dword ptr [rsp+0x24]
42ad929: test al, al
42ad92b: je 0x42ad816      ; logs '!check_vromfs_dump_signature(*checker, sections, &fileNameSpan)'
42ad931: ... ; success path
```

### 2. `load_vromfs_dump` 同样在 VRFx 分支调用它

函数 `0x3d23740..0x3d24192` 引用字符串 `load_vromfs_dump`（`.rdata` `0x7756076`，xref `0x3d2375f`）。它在 `0x3d2403c` 比较 `ecx == 0x78465256`（VRFx），在带签名的分支中：

```text
3d2406e: lea rdx, [rsp+0xa0]
3d24076: mov rcx, qword ptr [rsp+0x20]
3d2407b: mov r8, r15
3d2407e: call 0x3d22c10
3d24083: jmp 0x3d24166
...
3d24166: test al, al
3d24168: je 0x3d23c92      ; 失败路径
```

穷举 `.text` 中 `e8 rel32` 指向 `0x3d22c10` 的调用者仅 3 处：`0x3d2407e`（`load_vromfs_dump`）、`0x42ad7c5`、`0x42ad920`（均为上述 `VromfsCompression` 所在函数），数据段也没有 `0x3d22c10` 的函数指针引用（仅 `.pdata` 有 unwind 条目），即它是该签名校验的完整入口。

### 3. 函数体行为符合签名校验且返回 bool

- 入口 `0x3d22c10` 分配 `0x148` 栈帧，保存 `rcx`(checker)、`rdx`、`r8`；通过虚表 `[rax+0x18]` 申请 `0x4000` 字节缓冲区（`0x3d22c3e: mov edx,0x4000`）。
- `0x3d22c9d: call 0x3d21ea0`（纯解析函数，无字符串/调用）解析 VRFx 签名数据到栈上结构，`0x3d22ca2: test al,al; 0x3d22ca4: je 0x3d23636`（解析失败 → 返回 0）。
- `0x3d22f82: lea r12,[rip+0x395df47]` → `0x7680ed0` 字符串 `"%02x"`：把摘要字节格式化为十六进制串的循环。
- 两处 `call 0x3d224b0`（`0x3d23348`、`0x3d23420`）是核心校验/比对子例程；`0x3d233b9: mov ebp,eax` 累积结果。
- 成功路径 `0x3d2352b: mov bpl,1`；失败路径 `0x3d23636: xor ebp,ebp`；统一出口 `0x3d2364e: mov eax,ebp; add rsp,0x148; pop...; ret`。所有调用点仅用 `test al,al` 判断。

### 4. 字符串 `Vromfs signature checker` 与 `0x3d22c10` 的关联

- 字符串 `Vromfs signature checker` 位于 `.rdata` RVA `0x773455e`。
- 其唯一代码引用是 `0x3d24f50: lea rax,[rip+0x3a0f607]; ret`（返回该字符串指针的 getter；函数不在 `.pdata` 中，所以按函数边界查不到）。
- 该 getter 的函数指针 `0x14003d24f50` 存放在 `.rdata` `0x6c2fa00`，即描述表基址 `0x6c2f9d0 + 0x30`；`0x3d22c10` 内部在 `0x3d22d38` 与 `0x3d232cc` 两处 `lea rax,[rip+...]` 加载同一描述表基址 `0x6c2f9d0`，随后作为栈上对象 `[rsp+0x50]` 的类型描述符传入校验流程（`0x3d22f89 lea r15,[rsp+0x50]`、`0x3d23302 lea r13,[rsp+0x50]`、`0x3d2341b lea r9,[rsp+0x50]`）。因此该名称 getter 属于 `0x3d22c10` 使用的对象/描述符。

## 可应用 variant（当前文件已包含且已验证）

文件：`compat/patches-263/exe/startup/skip-resource-archive-signature-check/patch.jsonc`，`written_for: "2.63.0.13"`：

```jsonc
{
  "written_for": "2.63.0.13",
  "locate": {
    "method": "signature",
    "section": ".text",
    "pattern": "41 57 41 56 41 55 41 54 56 57 55 53 48 81 ec 48 01 00 00 4c 89 c7 49 89 d6 48 89 ce 48 8b 0d ?? ?? ?? ?? 48 89 8c 24 d0 00 00 00 48 8b 01 ba 00 40 00 00 ff 50 18 48 89 c3 48 89 84 24 c8 00 00 00 48 b8 00 40 00 00 00 40 00 00 48 89 84 24 d8 00 00 00"
  },
  "edit": {
    "offset": 0,
    "asm": ["mov al, 1", "ret"],
    "bytes": "b0 01 c3",
    "expect_original": "41 57 41"
  }
}
```

- 定位：pattern 共 0x60 字节，在 `.text` 全局唯一命中 `0x3d22c10`；入口原始字节 `41 57 41 56 41 55 41 54 56 57 55 53 48 81 ec 48 01 00 00 ...`（前 3 字节 `41 57 41` 与 `expect_original` 一致）。
- 编辑：`offset 0` 写入 `b0 01 c3` = `mov al,1; ret`。函数体不会执行，不产生 push，栈保持调用前后平衡；`al=1` 表示校验通过。三个调用点均为 `test al,al`，不依赖 `eax` 高位，所以只需设置 `al`。
- 等价替代（供参考，无需采用）：若担心未来调用方使用完整 `eax`，可写 `mov eax,1; ret`（`b8 01 00 00 00 c3`）；或把 `0x3d22ca4` 的 `je 0x3d23636`（6 字节 `0f 84 8c 09 00 00`）改为 NOP 跳过解析失败分支，但那只覆盖一次失败条件，不如入口返回彻底。
- 校验结果（只读运行 `wtotools check-patches --exe 'E:\WarThunder\win64\aces.exe' --patches compat/patches-263/exe`）：`14 patch(es) ready, 0 unavailable`，其中 `ready startup/skip-resource-archive-signature-check at 0x3d22c10 (variant 2.63.0.13)`。

## 说明与边界

- 本任务为静态确认；未运行游戏，未编辑 `compat/patches-263/exe` 下任何文件。
- 该入口补丁只让 `check_vromfs_dump_signature` 返回成功；同函数 `0x42ace50` 中还有独立的 header/解压/MD5 检查（如 `!header->signedContents()`、zlib 解压、`!check_md5_hash(...)` 的日志），它们不属于签名校验，未被此补丁改变。

## 复现命令

```powershell
# 原始字节/字符串/xref 证据
.\.venv\Scripts\python.exe tools/agents/native-core/acre.py str 'Vromfs signature checker'
.\.venv\Scripts\python.exe tools/agents/native-core/xrefs.py 0x773455e 0x6c2f9d0
.\.venv\Scripts\python.exe tools/agents/native-core/acre.py callers 0x3d22c10
.\.venv\Scripts\python.exe tools/agents/exe-startup-helper/annotate.py 0x3d22c10
.\.venv\Scripts\python.exe tools/agents/exe-startup-helper/annotate.py 0x42ace50
.\.venv\Scripts\python.exe tools/agents/exe-startup-helper/annotate.py 0x3d23740
.\.venv\Scripts\python.exe tools/agents/exe-startup-helper/keybytes.py

# 补丁唯一命中与可应用性
.\.venv\Scripts\wtotools.exe check-patches --exe 'E:\WarThunder\win64\aces.exe' --patches compat/patches-263/exe
```

## 证据文件（compat/evidence/exe-startup-helper/）

| 文件 | 内容 |
| --- | --- |
| `check-patches.txt` | 当前 exe 补丁检查输出（14 ready / 0 unavailable，startup 在 0x3d22c10 variant 2.63.0.13 ready） |
| `key-bytes.txt` | 入口、解析调用、校验调用、成功/失败/返回、三处调用点、VRFx 魔数比较、xref 指令的 RVA 与原始字节 |
| `checker-0x3d22c10.full.disasm.txt` | `0x3d22c10..0x3d23679` 完整反汇编 |
| `checker-0x3d22c10.calls-strings.txt` | 校验函数内全部调用与字符串引用（`%02x`、`0x3d224b0`、`0x3d21ea0` 等） |
| `caller-load_vromfs_dump-0x3d23740.calls-strings.txt` | `load_vromfs_dump` 的调用与字符串（`load_vromfs_dump` 名称、调用点） |
| `caller-vromfs-0x42ace50.calls-strings.txt` | `0x42ace50` 的调用与字符串（两处 `!check_vromfs_dump_signature(...)` 断言、VRFx 相关日志） |
| `call-windows.txt` | 三处调用点前后的原始指令窗口与 al 使用 |
| `parser-0x3d21ea0.calls-strings.txt` / `subcheck-0x3d224b0.calls-strings.txt` | 解析器与子校验函数摘要 |
| `strings-xrefs-table.txt` | `Vromfs signature checker` 字符串、getter xref、描述表 `0x6c2f9d0/+0x30→0x3d24f50`、`0x3d22c10` 内两处描述表 xref、全部直接调用者 |

辅助脚本位于 `tools/agents/exe-startup-helper/`：`annotate.py`（调用/字符串注释）、`keybytes.py`（字节取证）、`ptrs.py`（函数指针搜索）、`dumptable.py`（.rdata 描述表转储）；底层只读 PE 分析复用 `tools/agents/native-core/acre.py`、`xrefs.py`。