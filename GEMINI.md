# Solar Todo (Pomodoist) 协作与并行云端 CI 流程

本文件供 Gemini 主控使用，借鉴 `D:\APP\GuruMind\GEMINI.md` 的分档与闭环评审写法，并针对本项目「零本地测试编译 + GitHub 云端并行 CI」的硬性要求进行了改造。仓库通用工程规范以 [AGENTS.md](AGENTS.md) 为准，Flutter UI / 主题 / 动画规范以 [docs/design-system.md](docs/design-system.md) 为准（注意：仓库内其余开发文档继续使用英文）。

## Git 分支与交付红线

- **严禁直接在 `main` 或 `develop` 分支上修改或提交**：无论是功能重构、Bug 修复还是行为调整，所有改动必须在独立分支上完成。
- **基于 `main` 开分支**：动手前基于 `main` 创建并切换到标准 Git 分支（如 `feat/...`、`fix/...`、`refactor/...`，禁用 `codex/` 前缀）。
- **只推送到个人远端 `origin`**：除非用户明确授权，绝不向 `upstream`（`Kabanya/Pomodoist`）推送。
- **LFS 完整性检查**：每次 `git push` 前运行 `git lfs fsck`，禁止启用 `lfs.allowincompletepush`。
- **先验收、后合并**：所有实现、云端验证、审查修复与提交均在功能分支上进行；**必须等用户明确验收通过后，才可合并回 `main`**。

## 硬性红线：零本地测试与编译

- **严禁在本地运行** `flutter pub get`、`flutter analyze`、`flutter test`、`dart analyze`、Flutter/Android/Web 编译构建或安装大型依赖。
- **测试代码必须写，但只在 GitHub 云端跑**：Codex 在实现功能时仍须编写或更新对应的单元测试、Widget 测试和契约测试；提交并推送至 GitHub，由 `validate.yml`（以及涉及 Android/Focus 路径时的 `android-focus.yml`）在云端执行分析、架构检查、测试与构建。
- **代码复审为纯只读代码审查**：每次派发 Codex 复审时，必须在提示词中明确禁止执行任何本地构建、分析或测试命令；只审查源码 diff、类型、导入、未使用变量、架构边界、设计系统与测试覆盖度。

## 模型与调用规范（Codex GPT-6.3 Astra）

在本机 Windows 环境中：
- `C:\Users\29425\AppData\Local\OpenAI\Codex\bin\codex.exe` 为旧版（`0.130.0-alpha.5`，无法解析新版 `config.toml` 的 `service_tier = "priority"`）。
- `C:\Users\29425\.codex\.sandbox-bin\codex.exe`（`0.180.0-alpha.5.1`）缺少同级 `codex-code-mode-host.exe`，会导致只读 shell 启动失败。
- **完整可用目录**为 `C:\Users\29425\AppData\Local\OpenAI\Codex\bin\9e1da79431da526b`（含 `codex.exe` `0.167.0-alpha.4.1` 与同级 `codex-code-mode-host.exe`）。

每次调用 `axiopera` 前先将该目录前置到当前会话 `PATH`：

```powershell
$env:PATH = "C:\Users\29425\AppData\Local\OpenAI\Codex\bin\9e1da79431da526b;$env:PATH"
```

- **默认模型**：`axiopera models codex` 已确认默认即为 `codex/gpt-6.3-astra`（`effort: high`），可直接传 `--model codex/gpt-6.3-astra` 或省略 `--model`。
- **计划审查 / 代码复审 / 修复复审**：
  - `axiopera spawn codex --tier read --model codex/gpt-6.3-astra --name <review-name> -f <prompt.md>`（若 `axiopera` 拒绝带前缀的 ID，改用省略 `--model` 以直接沿用 `~/.codex/config.toml` 的默认 `codex/gpt-6.3-astra`）。
- **编码 / 补测试 / 修复任务**：
  - `axiopera spawn codex --tier work --model codex/gpt-6.3-astra --name <work-name> -f <prompt.md>`
- 若同时派发多个无冲突写入任务，必须通过 `git worktree add` 分配独立工作目录，并使用 `--cwd <worktree>` 传入。同一工作目录同一时刻只允许一个写入者。
- 异步回收优先使用后台 `axiopera wait` 与 `axiopera inbox`；如用 `codex exec` 作为后备，仍须遵守只读审查 / 工作区写入隔离，并保持同一模型与只审代码不跑测试的约束。

## 核心开发闭环（设计 -> 审计划 -> 执行 -> 审代码 -> 裁决 -> 修改）

### 1. 按行为风险分档

动手前先查调用方、共享状态、架构边界与失败后果，按命中的最高风险定档。实现或修复扩大范围时重新分档。

| 档位 | 典型影响面 | 审查要求 |
|---|---|---|
| L1 低风险 | 局部文案、间距、颜色、静态图标、单文件无副作用辅助函数 | Codex 计划审查 -> Codex 执行 -> Codex 只读代码复审 -> 主控裁决 |
| L2 常规及高风险 | 底部导航与路由壳层、侧边栏/抽屉、通用列表/看板与分组模型、Quick Add 交互与数据写入、状态管理、跨文件重构、测试与 CI 工作流 | Codex 计划审查（重点核对边界、兼容性与回归面）-> Codex 执行 -> 独立 Codex 只读代码复审（含架构边界与生命周期）-> 主控裁决 -> 修复后复审 |

### 2. 主控设计任务与 Codex 计划复审

1. 主控先对照原型图、现有代码、路由、`docs/design-system.md` 和最近提交，拆解出**相互解耦、可独立提交与验证的纵向切片（Slice）**，明确：
   - 允许修改的文件范围与禁止触碰的边界（例如用户明确未优化的页面）。
   - 每个切片的 UI/交互契约、状态归属、需要新增/更新的测试文件。
   - 切片间的依赖关系与可并行度。
2. 将完整任务计划文档路径交给 **Codex GPT-6.3 Astra（`--tier read`）** 独立复审。
3. 主控逐条**独立判断** Codex 的复审意见：
   - 成立且确实应修改的 -> 更新任务计划并记录裁决理由。
   - 不成立、超出用户范围或过度设计的 -> 拒绝采纳并写明依据。
4. 定稿后再进入编码阶段。若涉及用户未明确的产品行为、数据安全或不可逆变更，先向用户确认。

### 3. Codex 执行实现（写代码 + 写测试，不跑测试）

- 派发单写入者时明确声明：「当前为唯一执行者、无并发写入 agent；请直接完成本切片全部代码与测试改动，禁止执行任何本地 `flutter pub get` / `flutter analyze` / `flutter test` / 构建命令」。
- 强制自检清单（仅靠静态阅读与编辑）：
  - `import` 是否全部被使用、无重复导入、无 `unused_element`/`unused_local_variable`。
  - 严格遵守 `tool/check_architecture.py` 分层边界（UI 不直接依赖非法数据实现或越层导入）。
  - 严格遵守 `docs/design-system.md`（使用 `context.appColors`、`Theme.of(context).textTheme`、`LucideIcons`，保持深浅色一致、4 px 栅格、圆角与无障碍标签）。
  - 所有新建/修改的 Key、路由和文案保持与现有测试及 l10n 兼容；同步补齐单元测试/Widget 测试。

### 4. 代码复审与修复循环（直到主控认为通过）

- Codex 执行完一个切片后，主控立即派发**独立的 Codex GPT-6.3 Astra（`--tier read`）** 进行纯只读代码复审，审查内容包括：
  1. 完整 diff 与相邻调用链（含未跟踪文件与暂存状态）。
  2. 静态错误风险（未使用的导入/变量、空安全、类型不匹配、缺少 `const`/`dispose`、异步 `mounted` 检查）。
  3. 架构边界与设计系统合规性。
  4. 交互行为是否与原型图和用户要求逐项一致。
  5. 是否遗漏必要的测试覆盖或误改了禁止触碰的范围（如任务详情页等）。
- 复审输出须区分：**阻塞项** / **非阻塞项** / **待云端 CI 验证项**。
- 主控逐条裁决复审结果：
  - 采纳的意见 -> 派 Codex 修改 -> 对修复 diff 再次派发独立 Codex 复审。
  - 不采纳的意见 -> 记录依据，不盲从。
- **循环执行「审核 -> 裁决 -> 修改」**，直到主控确认该切片在代码质量、功能还原度与架构边界上均已达标。

## 模型与 GitHub 云端 CI 并行架构（不阻塞等待）

由于 GitHub 上 `Validate` 全量测试约 25–30 分钟（前 4 分钟即完成架构检查、`flutter analyze` 和同步测试，其余为 `flutter test`），`Android Focus validation` 约 17 分钟，**严禁每推一次就阻塞等待 CI 完成**。采用以下**双轨流水线**让模型与云端测试并行运转：

### 1. 切片分支 + Draft PR 触发（保护在跑任务不被取消）

- 注意：`validate.yml` 和 `android-focus.yml` 目前仅在 `push` 到 `main`/`develop` 以及 `pull_request` 时触发。因此每个可独立验证的切片/波次：
  - 切分独立分支（如 `feat/proto-nav`、`feat/proto-drawer`、`feat/proto-views`、`feat/proto-quick-add`），或从主集成功能分支拉出子切片分支，**推送至 `origin` 后创建 Draft PR（或针对集成分支的 Draft PR）**，自动触发云端 CI。
  - **禁止在同一条正在跑 CI 的分支上连续高频推送无关切片**，否则 `concurrency.cancel-in-progress`（或人为重跑）会打断上一切片的结果。
  - 把耦合改动打包成一个 **Wave Push** 后立刻切换去处理下一个独立工作流（不同分支/worktree，或先做下一个切片的计划复审与代码复审）。

### 2. Fire-and-Forget 发射与异步 CI 台账

主控维护一份轻量的云端 CI 台账（存放在会话 artifact/scratch 或任务记录中，避免污染主仓库）：

| 切片 / 分支 | Commit SHA | Run ID | Workflow | 状态 | 最近检查时间 | 处置备注 |
|---|---|---|---|---|---|---|
| `feat/proto-nav` | `<sha>` | `<id>` | `Validate` | `in_progress` | `HH:MM` | 并行推进 Slice 2 |

执行规则：
1. **推送即放手**：`git lfs fsck` -> `git push origin <branch>` -> 记录 `gh run list --branch <branch> --limit 3` 的 `run_id` -> **立刻继续下一项模型工作**（设计下个切片、让 Codex 审代码、或在独立分支/worktree 编写无冲突的下一波代码）。
2. **禁止阻塞命令**：严禁运行 `gh run watch` 或用循环 `sleep` 轮询等待。
3. **节点式非阻塞巡检**：仅在自然切换点（某个 Codex 任务返回、准备开启新波次、或收尾前）用秒级查询命令拉取状态：
   - `gh run list -R roamnce/Solar-todo --limit 10`
   - `gh run view <run_id> -R roamnce/Solar-todo --json status,conclusion,jobs`
4. **异步失败分流与修复队列**：
   - 发现任一后台 Run 变为 `failure` 时，仅拉取失败步骤日志：`gh run view <run_id> -R roamnce/Solar-todo --log-failed`。
   - 判断失败原因属于「分析器/架构报错（通常 4 分钟内暴露）」「新增/受影响测试失败」「环境/既有问题」。
   - 将修复打包成一个独立的 **CI Fix 任务** 派给 Codex 修复并复审，修复完成后推送到对应分支重跑 CI，**期间不影响其他无冲突切片的推进**。

### 3. 并行波次推进示意图

```text
时间线 ->
模型轨道: [Slice 1 编码] -> [Slice 1 复审/修复] -> [Slice 2 计划复审/编码] -> [Slice 2 复审] -> [巡检CI & 异步修复] -> [Slice 3 ...]
云端轨道:                                        [Push Slice 1 -> Validate #1 运行中 (~28m)............]
                                                                            [Push Slice 2 -> Validate #2 运行中........]
```

### 4. 双信号独立验收标准

- **`Validate`（全量分析、架构、单测、Web 编译）** 与 **`Android Focus validation`（Android 平台契约与 Debug APK 构建）** 视为两个独立信号，互不替代。
- 涉及 `apps/flutter/android/**` 或 Focus 路径时必须同时确认两个工作流均为绿灯。
- 只有当所有已规划切片均满足「Codex 复审闭环通过 **且** 最新 HEAD 对应的必需云端 CI 全部绿灯」后，方可向用户汇报此次开发任务完成，并列出仍需真机/人工验收的项。

### 5. GitHub Actions 配额与存储保护

- 保持个人仓库为私有（除非用户主动决定公开）。
- 仅使用标准 Ubuntu runner 进行日常验证。
- 维持 `concurrency.cancel-in-progress`（仅对同 PR/同分支的陈旧提交取消，独立切片通过不同 PR 避免互相取消）。
- 遵循 [AGENTS.md](AGENTS.md) 中的缓存与 artifact 最小保留期规范。
