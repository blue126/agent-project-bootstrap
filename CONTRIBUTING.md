# Contributing

欢迎通过 GitHub issue 和 pull request 参与改进。

## 开发原则

- 先阅读 `AGENTS.md`；它是跨 Agent 的项目规则。
- 从远端默认分支创建独立 branch/worktree，不直接修改默认分支。
- Agent 不得未经用户授权 merge，不得 force push 或清理用户改动。任务开始时检查遗留 worktree，PR 合并后按 [Task worktree lifecycle](policies/policy.md#task-worktree-lifecycle) 验证并清理 Agent 自建任务 worktree 和本地分支；全部条件满足后无需逐次询问。
- 保持 public core 技术栈无关；项目专属 validation 放在 consumer adapter。
- 新第三方内容必须记录 source、immutable ref、license、copyright 和本地修改。
- 不提交 secret、个人资料、内部 URL、consumer 配置、对话转录或持久 memory。
- 外部 mutation、release 和 GitHub 设置变更必须获得单独明确授权。

## 验证

本地检查用于尽早获得反馈，应按改动范围选择；它们不能替代 CI。本地工具链需要 `shellcheck`、`ripgrep`（`rg`）、`jq` 和 Python 3；缺少依赖时检查会明确失败，不会静默跳过——安全与就绪类断言依赖 `rg`，缺失时它们无法安全地给出结论。修改 Shell 脚本时优先运行静态检查和语法检查，修改特定功能时优先运行对应测试；准备提交 PR 或需要完整本地确认时，再运行全部仓库测试。

```bash
shellcheck -S style scripts/*.sh scripts/lib/*.sh tests/*.sh
```

```bash
bash -n scripts/*.sh scripts/lib/*.sh tests/*.sh
```

```bash
python3 -m compileall -q scripts tests
```

修改 `github/rulesets/protect-main.json` 后，运行：

```bash
jq empty github/rulesets/protect-main.json
```

准备提交 PR 或需要完整本地确认时，运行：

```bash
for test_file in tests/test-*.sh; do bash "${test_file}"; done
```

无论本地运行了哪些检查，CI 都会在干净的 Ubuntu 和 macOS 环境中验证推送到 PR 的实际提交。CI 提供评审和合并所需的独立、可重跑证据。

### Onboarding 与证据

修改 onboarding 时同步检查 `AGENTS.md`、`templates/AGENTS.md`、`policies/policy.md`、`bootstrap-manifest.yml` 与 [onboarding 指南](examples/onboarding.md)。默认在用户项目根目录通过 `install.sh` 启动器运行 `bootstrap.sh`（不传 `--target`，目标为当前目录），进入本地优先的无状态向导：客户端确认 → 工作方式 → Skills → 项目规范/本地 Git → 本地总结，之后才 opt-in GitHub。不能持久化“跳过/做到第几题”；`project_agents` 是明确的项目偏好，不是权限或安装证明。重点验证每次确认客户端、精确传递原生 argv/TTY、已有 Skills 不取消添加入口、检测不激活、无 GitHub 调用的本地闭环、create/connect 不提交，以及 update 保留 metadata 且不重跑安装。新选择器用 mock PTY 测试方向键/空格/取消/终端恢复；真实 Skills 界面与新客户端会话加载仍需用户终端 UAT，不能从模拟器通过推断。

```bash
bash tests/test-policy-text.sh
```

`README.md` 默认英文，`README.zh-CN.md` 提供中文，两份文档顶部互相链接。修改时同步维护章节内容、命令、版本和安全边界，不把终端界面语言与文档语言混为一谈。

修改 README 首次使用入口时，还要运行 `tests/test-onboarding.sh` 中的中英文 README journey 回归：两种语言分别覆盖新项目与已有项目，从首页文案和命令顺序出发，模拟获取候选工具到隔离 HOME，进入新/已有项目，不带 `--target` 启动，并确认工具目录未被初始化、项目 origin/暂存区未被误改。离线回归模拟下载和安装，不代表公开 GitHub 已发布候选版本或真实客户端已加载；真实 GitHub clone 与候选覆盖快照的走查结果必须分开报告。

再运行改动对应的 bootstrap/onboarding/GitHub 测试。测试目标、模拟 Git/`gh`、本地验证 key 目录与收据都应放在 `$TMPDIR` 创建的临时目录，不写开发者的真实项目或用户状态目录，不进行真实安装或网络 mutation。新目标必须验证没有凭空出现 `origin`。自动测试可以 mock 安装器，但不能把 Agent PTY 冒充人类终端，也不能清除 Agent 检测变量绕过安全限制。

`scripts/check-bootstrap-evidence.sh --help` 说明当前证据检查接口。报告应分别说明本地验证、远端 CI、review 与保护的实际证据；会话阶段完成、安装选择或本地测试通过，都不能代替远端强制检查。缺少凭据、远端分支或检查结果时，应保留 pending/blocked 和下一步，而不是标记成功。不要把测试环境的模拟安装说成源码仓库已经安装了组件。

### 下游 Git 资产与忽略规则

项目政策通过 `policies/policy.md` 分发为 `.agent/policy.md`，由下游 Agent 入口引用。修改它或 `templates/` 下的受管文件后运行 `scripts/record-managed-hashes.sh` 并提交 `releases/managed-file-hashes.txt`，否则 `--update` 会把旧版本当作用户改动。修改政策、模板或忽略规则时，必须验证共享配置/Skills/锁文件/BMad 正式产物没有被误伤，本地状态有明确排除，既有规则和暂存区未被隐式改写。`--update`（含 `--force`）不迁移旧 Skills 忽略边界；迁移只通过另行确认的精确差异完成。

```bash
bash tests/test-git-ignore.sh
```

同时运行 `tests/test-onboarding.sh` 和 `tests/test-create-github.sh`。忽略规则测试使用临时 Git 仓库的真实 `git check-ignore` 结果；发布测试 mock Gitleaks/gh，只验证调用契约和失败边界，不能宣称真实敏感信息扫描或远端发布通过。没有真正运行的首次提交检查必须明确标记未验证。

### 本仓库的 CI 合并门槛

通用 `Protect main` 只管理 bootstrap 基础保护。本仓库另用独立的 `Self CI gates` 强制要求 `shellcheck`、`bootstrap-validation (ubuntu-latest)`、`bootstrap-validation (macos-latest)`，绑定 GitHub Actions App `15368`，并要求分支基于最新 main。重命名这些 CI 检查时，必须同步更新 `github/rulesets/self-ci-gates.json`，避免 PR 一直等待旧名称。

此 profile **仅适用于 `blue126/agent-project-bootstrap/main`**，不应用于下游项目，不改写原 `Protect main`、审批数量或 `.agent/bootstrap.yml` 的 adapter/AI 治理状态。观察型 `governance-observe` 不是硬门槛。

`repo-validation` 与 `governance-observe` 都是分发给 consumer 的可复用工作流，pin 记录在 `releases/`。**`repo-validation` 在本仓库没有 caller、不会执行**，它的结构只由单元测试按文本锁定，没有在真实 adapter 上运行过。本仓库的 `.agent/bootstrap.yml` 保持 `validation: pending` 且未绑定 adapter，所以补上 caller 会立刻停在 "Require a current trusted adapter binding" 一步。要让它在此真实运行，需先自配 validation adapter 并把治理状态改为 `configured`——那是治理敏感改动，不是配置疏漏。

先检查计划（允许远端读取，不会写 GitHub；不是离线模式）：

```bash
./scripts/configure-github.sh --repo blue126/agent-project-bootstrap --profile self --native-auto-merge enable --dry-run
```

获得本次 GitHub 设置变更的单独授权后应用；先保存远端原配置到不提交的临时文件。配置器回读验证门槛有效后才开启仓库原生 Auto-merge，重复执行不应产生多余写入：

```bash
./scripts/configure-github.sh --repo blue126/agent-project-bootstrap --profile self --native-auto-merge enable
```

仓库能力开启不代表任何 PR 已自动入队。非治理敏感 PR 仍须获得逐 PR 授权，再在 GitHub 或 agent 中启用原生自动合并；治理敏感改动由人工处理，不能交给自动 fixer 或自动合并。CI 负责验证，agent 负责修复和协调，GitHub 负责强制检查与最终合并，不在 CI 中添加合并机器人或扩大写权限。

需要暂停能力时，只关闭原生 Auto-merge，保留所有检查和 Ruleset（即使门槛损坏也可执行）。这不是撤销已合并 PR，也不是完整配置快照恢复：

```bash
./scripts/configure-github.sh --repo blue126/agent-project-bootstrap --profile self --native-auto-merge disable
```

profile 拒绝不明 bypass、模糊范围或冲突的检查生产者；应先人工核对，不用关闭检查、管理员绕过或 `--enforcement disabled` 来解决。

### 发布 bootstrap 启动器

用户不再 clone 本仓库，而是运行发布资产里的 `install.sh`。仓库中的 `install.sh` 是带占位符的未发布副本，直接运行会拒绝下载。发布步骤：

1. 在 main 上完成合并并通过 CI 后，打 `vMAJOR.MINOR.PATCH` 标签并推送（需要单独授权）。发布工作流会拒绝不在 main 上、或 `self-ci-gates.json` 要求的检查未成功的提交。
2. `.github/workflows/release.yml` 运行 `scripts/build-release.sh <tag> <dir>`：用 `git archive` 生成 `agent-project-bootstrap-<tag>.tar.gz`，把标签、提交 SHA 和压缩包 SHA-256 写入 `install.sh`，然后创建 GitHub Release 并上传两个资产。
3. 用户命令 `curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash` 自动指向最新 Release；压缩包校验失败时启动器拒绝运行。Curated Skills 按发布提交的完整 SHA 安装，`skills-lock.json` 记录该 SHA，rehydrate 按它恢复。

本地验证启动器时不要发布，使用测试覆盖：

```bash
bash tests/test-install.sh
```

### 准备发布分发物

准备发布 Skills 分发物时，在完成相关本地检查后运行：

```bash
./scripts/package-skills.sh
```

该命令生成被 Git 忽略的 `dist/*.zip`；它不会上传产物、创建发布或修改版本号。普通 PR、文档修改和日常治理脚本修改不需要为了打包而重复执行此命令。

Pull request 应说明行为变化、风险、验证结果和未执行的检查。治理敏感路径不能由自动 fixer 修改或自动合并。
