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
- **测试代码必须写，但只在 GitHub 云端跑**：执行模型在实现功能时仍须编写或更新对应的单元测试、Widget 测试和契约测试；提交并推送至 GitHub，由 `validate.yml`（以及涉及 Android/Focus 路径时的 `android-focus.yml`、`solar-android-release.yml`）在云端执行分析、架构检查、测试与构建。
- **代码复审为纯只读代码审查**：每次派发复审时，必须在提示词中明确禁止执行任何本地构建、分析或测试命令；只审查源码 diff、类型、导入、未使用变量、架构边界、设计系统与测试覆盖度。

## 模型与调用规范（OpenCode DeepSeek V4.1 Flash 1214）

> 按用户明确指令，**停用 Codex / GPT 模型**，所有计划审查、编码执行、纯代码复审与修复均统一改用 **OpenCode `magpie/openkodo/deepseek-v4.1-flash-1214`**。

- **默认模型**：`axiopera models opencode openkodo` 已确认默认即为 `magpie/openkodo/deepseek-v4.1-flash-1214`。
- **权限层级**：按 `axiopera guide --host agy`，`opencode` 仅接受 `--tier read` 或 `--tier full`：
  - **计划审查 / 代码复审 / 修复复审（只读）**：
    - `axiopera spawn opencode --tier read --model magpie/openkodo/deepseek-v4.1-flash-1214 --name <review-name> --cwd <dir> -f <prompt.md>`
  - **编码 / 补测试 / 修复任务（写入）**：
    - `axiopera spawn opencode --tier full --model magpie/openkodo/deepseek-v4.1-flash-1214 --name <work-name> --cwd <dir> -f <prompt.md>`
- 若同时派发多个无冲突写入任务，必须通过 `git worktree add` 分配独立工作目录，并使用 `--cwd <worktree>` 传入。同一工作目录同一时刻只允许一个写入者。
- 异步回收统一使用后台 `axiopera wait` 与 `axiopera inbox`；如用 `axiopera send <task>` 续跑，保持同一只读/写入边界。

## 核心开发闭环（设计 -> 审计划 -> 执行 -> 审代码 -> 裁决 -> 修改）

### 1. 按行为风险分档

动手前先查调用方、共享状态、架构边界与失败后果，按命中的最高风险定档。实现或修复扩大范围时重新分档。

| 档位 | 典型影响面 | 审查要求 |
|---|---|---|
| L1 低风险 | 局部文案、间距、颜色、静态图标、单文件无副作用辅助函数 | OpenCode 计划审查 -> OpenCode 执行 -> OpenCode 只读代码复审 -> 主控裁决 |
| L2 常规及高风险 | 底部导航与路由壳层、侧边栏/抽屉、通用列表/看板与分组模型、Quick Add 交互与数据写入、状态管理、启动与发布构建、跨文件重构、测试与 CI 工作流 | OpenCode 计划审查（重点核对边界、兼容性与回归面）-> OpenCode 执行 -> 独立 OpenCode 只读代码复审（含架构边界与生命周期）-> 主控裁决 -> 修复后复审 |

### 2. 主控设计任务与计划复审

1. 主控先对照原型图、现有代码、路由、`docs/design-system.md` 和最近提交，拆解出**相互解耦、可独立提交与验证的纵向切片（Slice）**，明确：
   - 允许修改的文件范围与禁止触碰的边界（例如用户明确未优化的页面）。
   - 每个切片的 UI/交互契约、状态归属、需要新增/更新的测试文件。
   - 切片间的依赖关系与可并行度。
2. 将完整任务计划文档路径交给 **OpenCode DeepSeek V4.1 Flash 1214（`--tier read`）** 独立复审。
3. 主控逐条**独立判断**复审意见：
   - 成立且确实应修改的 -> 更新任务计划并记录裁决理由。
   - 不成立、超出用户范围或过度设计的 -> 拒绝采纳并写明依据。
4. 定稿后再进入编码阶段。若涉及用户未明确的产品行为、数据安全或不可逆变更，先向用户确认。

### 3. 执行实现（写代码 + 写测试，不跑测试）

- 派发单写入者时明确声明：「当前为唯一执行者、无并发写入 agent；请直接完成本切片全部代码与测试改动，禁止执行任何本地 `flutter pub get` / `flutter analyze` / `flutter test` / 构建命令」。
- 强制自检清单（仅靠静态阅读与编辑）：
  - `import` 是否全部被使用、无重复导入、无 `unused_element`/`unused_local_variable`。
  - 严格遵守 `tool/check_architecture.py` 分层边界（UI 不直接依赖非法数据实现或越层导入）。
  - 严格遵守 `docs/design-system.md`（使用 `context.appColors`、`Theme.of(context).textTheme`、`LucideIcons`，保持深浅色一致、4 px 栅格、圆角与无障碍标签）。
  - 所有新建/修改的 Key、路由和文案保持与现有测试及 l10n 兼容；同步补齐单元测试/Widget 测试。

### 4. 代码复审与修复循环（直到主控认为通过）

- 执行完一个切片后，主控立即派发**独立的 OpenCode DeepSeek V4.1 Flash 1214（`--tier read`）** 进行纯只读代码复审，审查内容包括：
  1. 完整 diff 与相邻调用链（含未跟踪文件与暂存状态）。
  2. 静态错误风险（未使用的导入/变量、空安全、类型不匹配、缺少 `const`/`dispose`、异步 `mounted` 检查）。
  3. 架构边界与设计系统合规性。
  4. 交互行为是否与原型图和用户要求逐项一致。
  5. 是否遗漏必要的测试覆盖或误改了禁止触碰的范围（如任务详情页等）。
- 复审输出须区分：**阻塞项** / **非阻塞项** / **待云端 CI 验证项**。
- 主控逐条裁决复审结果：
  - 采纳的意见 -> 派 OpenCode 修改 -> 对修复 diff 再次派发独立 OpenCode 复审。
  - 不采纳的意见 -> 记录依据，不盲从。
- **循环执行「审核 -> 裁决 -> 修改」**，直到主控确认该切片在代码质量、功能还原度与架构边界上均已达标。

## 模型与 GitHub 云端 CI 并行架构（不阻塞等待）

由于 GitHub 上 `Validate` 全量测试耗时较长（前 4 分钟即完成架构检查、`flutter analyze` 和同步测试，其余为 `flutter test`），`Solar Android Release` 约 16 分钟，**严禁每推一次就阻塞等待 CI 完成**。采用以下**双轨流水线**让模型与云端测试并行运转：

### 1. 切片分支 + Draft PR 触发（保护在跑任务不被取消）

- 每个可独立验证的切片/波次：
  - 切分独立分支并推送至 `origin`，创建 Draft PR 自动触发云端 CI。
  - **禁止在同一条正在跑 CI 的分支上连续高频推送无关切片**，避免打断在跑任务。
  - 把耦合改动打包成一个 **Wave Push** 后立刻切换去处理下一个独立工作流（不同分支/worktree，或先做下一个切片的计划复审与代码复审）。

### 2. Fire-and-Forget 发射与异步 CI 台账

1. **推送即放手**：`git lfs fsck` -> `git push origin <branch>` -> 记录 `gh run list --branch <branch> --limit 3` 的 `run_id` -> **立刻继续下一项模型工作**。
2. **禁止阻塞命令**：严禁运行 `gh run watch` 或用循环 `sleep` 轮询等待。
3. **节点式非阻塞巡检**：仅在自然切换点（某个模型任务返回、准备开启新波次、或收尾前）用秒级查询命令拉取状态。
4. **异步失败分流与修复队列**：发现任一后台 Run 变为 `failure` 时，仅拉取失败步骤日志 `gh run view <run_id> --log-failed`，打包为独立 CI Fix 任务交 OpenCode 修复并复审。

### 3. Android Release 打包红线

- 个人发版使用 [.github/workflows/solar-android-release.yml](.github/workflows/solar-android-release.yml) 与 `solar-v*` 标签（避免误触上游 `v*.*.*` 的 macOS / Play 生产流水线）。
- **严禁在缺少 `TURNSTILE_SITE_KEY` 时构建 `POMODOIST_ENVIRONMENT=production`**：`RuntimePublicConfig._validated` 会在 `runApp()` 之前抛出 `FormatException('turnstileSiteKey is required')`，导致 Android 端白屏后永久黑屏。个人离线/本地优先 Release 包必须使用 `development` flavor + `POMODOIST_ENVIRONMENT=local`（或提供完整后端公开配置），并在发布前通过云端配置与 Android 平台测试校验。

### 4. GitHub Actions 配额与存储保护

- 保持个人仓库为私有（除非用户主动决定公开）。
- 仅使用标准 Ubuntu runner 进行日常验证与 Android 打包。
- 维持 `concurrency.cancel-in-progress`（仅对同 PR/同分支的陈旧提交取消）。
- 遵循 [AGENTS.md](AGENTS.md) 中的缓存与 artifact 最小保留期规范。
