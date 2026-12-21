# Git 仓库使用规范

本文档说明本工作区（战争雷霆本机离线控制面）的标准 Git 使用方式，适用于日常开发、调试与版本管理。

## 1. 仓库概况

| 项目 | 说明 |
|---|---|
| 工作区根目录 | `<REPO_ROOT>` |
| 主分支 | `main` |
| 基线提交 | `c4a4d35 chore: establish clean baseline for WT offline 2.63.0.15` |
| 基线标签 | `baseline-2.63.0.15` |
| 远程仓库 | 默认未配置，需要时通过 `git remote add origin <URL>` 添加 |
| 上游目录 | `upstream\WT-Offline-official` 直接纳入本仓库跟踪，不是 Git 子模块 |
| 外部运行目录 | `<GAME_COPY>` 不属于本仓库 |

## 2. 不入库的内容

以下路径已在 [.gitignore](.gitignore) 中排除，不应强制提交：

| 路径 | 原因 |
|---|---|
| `runtime/` | 本地账号存档、备份、日志、状态文件与临时脚本 |
| `.venv/` | 本地 Python 虚拟环境 |
| `build/` | 本地构建产物 |
| `upstream/*/node_modules/` | Node.js 依赖目录 |
| `upstream/*/build/` | 上游原生构建输出 |
| `__pycache__/`、`*.pyc` | Python 缓存 |
| `*.log`、`*.tmp` | 日志与临时文件 |

> 游戏本体、Patcher 生成的游戏副本、账号存档、服务日志均不要提交到 Git；补丁定义、源码与配置模板应入库。

## 3. 首次配置

```powershell
cd <REPO_ROOT>
git config user.name "Your Name"
git config user.email "you@example.com"
git status
```

如需关联远程仓库：

```powershell
git remote add origin <REMOTE_URL>
git fetch origin
git branch --set-upstream-to=origin/main main
```

## 4. 日常开发流程

建议每次改动前先检查工作区，改动范围较大时从 `main` 新建分支：

```powershell
# 查看当前修改
git status --short
git diff

# 新建功能分支（可选）
git switch -c feat/<short-description>

# 查看提交历史
git log --oneline --decorate -10
```

完成修改后：

```powershell
# 只暂存本次要提交的文件，避免把临时文件带进去
git add <files...>
# 或明确检查后暂存所有已跟踪修改
git add -u

git diff --cached
git commit -m "feat: <简短描述>"
```

推送并合并（已配置远程时）：

```powershell
git push -u origin main
```

## 5. 提交信息规范

采用 Conventional Commits 风格，主题行简洁明确：

| 前缀 | 含义 | 示例 |
|---|---|---|
| `feat:` | 新功能 | `feat: unlock all vehicles for local account` |
| `fix:` | 修复缺陷 | `fix: keep APFSDS loaded for ground bots` |
| `refactor:` | 不改变行为的重构 | `refactor: simplify native hook registry` |
| `docs:` | 文档更新 | `docs: add git repository guide` |
| `test:` | 测试相关 | `test: cover SPAA pool selection` |
| `chore:` | 构建、配置、杂项 | `chore: update build helper script` |

一个提交尽量只做一件事；大改动拆成可回滚的小提交。提交前先运行相关测试或构建检查。

## 6. 分支与版本

- `main`：稳定可运行分支。
- 功能分支命名：`feat/<topic>`；修复分支：`fix/<topic>`。
- 发布或里程碑可打标签：

```powershell
git tag -a v0.2.0 -m "描述本次版本"
git push origin v0.2.0
```

## 7. 回滚与恢复

```powershell
# 查看某文件修改历史
git log --oneline -- <file>
git diff <commit> -- <file>

# 工作区恢复某个已跟踪文件
git restore <file>

# 将已暂存改动撤出暂存区（保留工作区修改）
git restore --staged <file>

# 回退最近一次提交但保留修改
git reset --soft HEAD~1

# 生成可撤销的回滚提交（已推送分支优先使用）
git revert <commit>
```

> 不要对已推送到共享远程的分支执行 `git reset --hard` 强推；本地实验分支除外。

## 8. 本项目的特别约定

| 场景 | 操作方式 |
|---|---|
| 查看游戏服务状态 | `pwsh -NoProfile -File .\scripts\wt.ps1 status -Json` |
| 重建并启动 | `pwsh -NoProfile -File .\scripts\wt.ps1 build` 后 `start` |
| 停服备份 | 先 `stop`，再 `backup -BackupPath .\runtime\backups\<name>.zip` |
| 调参改动 | 受管理的模板可入库（如 `config/tuning/\*.jsonc`）；本机 `runtime/data/tuning` 不入库 |
| 上游来源 | `upstream/WT-Offline-official` 的官方补丁与源码改动直接由本仓库跟踪；同步上游时单独提交，便于审查与回滚 |
| 大文件 | 二进制游戏文件、完整日志、存档与 ZIP 备份不要提交；如确需版本化请使用外部制品存储 |
| 构建验证 | 修改服务端 TypeScript 后运行 `npx tsc -p upstream/WT-Offline-official/tsconfig.json --noEmit` 与对应单测；修改原生代码后运行 `native/wto-net/build.ps1` 并检查 DLL |

## 9. 提交前检查清单

- [ ] `git status` 中没有误加入的 `runtime/`、`build/`、存档、日志或大文件。
- [ ] `git diff --cached` 只包含预期改动。
- [ ] 相关类型检查、单元测试或原生构建已通过。
- [ ] 提交信息符合规范，粒度合理。
- [ ] 未把本机绝对路径、账号密码、Token 或私钥写入被跟踪文件。
