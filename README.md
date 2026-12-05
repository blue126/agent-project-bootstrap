# Agent Project Bootstrap

**English** | [简体中文](README.zh-CN.md)

**Set up an agent coding environment that is ready to start work.**

Choose your agent clients, workflow, and Skills; establish project policies and local Git; then start your first task in your selected client. Works with both new and existing projects. Existing configuration is preserved, changes are explained before they happen, and **nothing is committed or pushed automatically**. GitHub, CI, and automated review are optional next steps—not prerequisites for working locally.

## Features

- **One entry, full setup.** Clients, workflow, Skills, project policies, and local Git are configured in a single interactive wizard.
- **Local-first and stateless.** No hidden progress is stored; rerunning the command rechecks project state. Nothing is committed or pushed automatically.
- **Existing projects are preserved.** Current configuration, branches, `origin`, and the staging area are kept; every change is explained before it happens.
- **Pluggable workflows.** Adopt `github-workflow`, Superpowers, or BMAD—or keep your existing approach.
- **Optional GitHub continuation.** CI skeleton, automated review, and branch protection are opt-in after the local summary, never prerequisites.
- **Governance scaffold included but inactive.** A sensitive-path policy is written, but it enforces nothing until real CI and a validation adapter are configured.

## Prerequisites

| Tool | Required for | Notes |
|---|---|---|
| Bash, Git | Core wizard | macOS or Linux |
| `jq` | Core wizard | JSON handling |
| Python 3.9+ | Core wizard | |
| Node.js / npm / npx | Installing Skills or workflow components | drives the native `skills` installer |
| `gh` (authenticated) | Optional GitHub continuation | only for create / connect / protection |

Missing dependencies are reported explicitly; the toolkit never installs them into your global environment.

**First time here? Follow the full quick start below.** If you only want a few skills rather than project initialization, see [Skills-only installation](#only-want-to-install-skills).

## Quick start: initialize a project

Use a regular terminal on macOS or Linux. The basic wizard requires **Bash, Git, jq, and Python 3.9+**. Installing Skills or workflow components also requires the appropriate Node.js/npm/npx environment. An authenticated `gh` is needed only for the optional GitHub continuation. Missing dependencies are reported; the toolkit does not automatically install them into your global environment.

Run the commands yourself in Terminal.app, iTerm, or another regular terminal. Do not have an agent launch real interactive installers in a tool-owned PTY, or clear detection variables such as `AI_AGENT`, `CLAUDECODE`, or `CODEX_*` to bypass the guard.

### 1. Enter your own project directory

For a **new project**, create an empty directory. `my-agent-project` is an example name; replace it as needed. If the directory already exists, treat it as an existing project—do not empty it:

```bash
mkdir "$HOME/my-agent-project"
```

```bash
cd "$HOME/my-agent-project"
```

For an **existing project**, do not create another directory. Enter its project root instead, replacing the path below with your actual project path. For an existing Git project, use its Git root rather than a subdirectory:

```bash
cd "/path/to/your/project"
```

### 2. Start the wizard in the current project

```bash
curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash
```

**You do not clone or keep the toolkit.** The launcher downloads the pinned release into a temporary directory, verifies its SHA-256 checksum, runs the wizard against the current directory, and deletes the temporary directory when it exits. It needs `curl` and `tar` in addition to the prerequisites above. To pin a specific release, replace `latest/download` with `download/vX.Y.Z`. Prefer to read the script first? Download it, inspect it, then run `bash install.sh`.

**No directory argument is needed: the target defaults to the current working directory.** The opening screen displays the actual target path; check it before starting. Pass options after `bash -s --`, as in the examples below.

### 3. Start working after setup

The summary shows your clients, workflow, actual Skill entries, project policies, and Git state, together with guidance for your first task.

Open the project in a **new session of your selected client**. Confirm that the agent has read the project policies and discovered the Skills before authorizing development. Installed files do not prove that the client has loaded them. Uncommitted assets are explicitly reported as local-only; the first commit still requires file-scope and sensitive-information review.

If you do not need GitHub, finish at the final prompt. To add clients, Skills, or collaboration capabilities later, rerun the same command from the project directory. Existing state is reinspected; the wizard does not resume a hidden “last completed question.”

## What the wizard does

| Stage | Your decision | What the project receives |
|---|---|---|
| 1. Agent clients | Claude Code, Codex, OpenCode, or Universal; multiple selections allowed | Explicit project installation targets; saved choices are preselected, not automatically confirmed |
| 2. Workflow | Keep your existing approach, or explicitly adopt github-workflow, Superpowers, or BMAD | A selected working method; detection or installation does not execute tasks |
| 3. Skills | Install workflow components and add ordinary Skills | Project entries discoverable by the selected clients; existing Skills do not prevent additions |
| 4. Project policies and local Git | Confirm configuration, ignore-rule changes, and local Git initialization | Shared agent policies, Git asset rules, an inactive governance scaffold, and a local repository; no automatic commits or pushes |
| 5. Local summary | Check readiness and pending items; decide whether to continue with GitHub | First-task guidance; CI setup is not required to finish the basic flow |

At the opening prompt, `i` displays the full **Checks / Possible changes / Will not do** explanation. Reading this page does not launch installers or write project files. `NO_COLOR`, narrow terminals, and `TERM=dumb` have readable fallbacks, but do not turn an agent-owned process into a human terminal. The wizard currently displays Chinese guidance; changing the README language does not change the terminal UI language.

- **Client selection appears on every run.** Subsequent Skills calls reuse your selected `--agent` targets. Native scope, installation-method, and confirmation prompts may still appear for each installation. `skills@1.5.23 add` has no `--project` flag; do not hide prompts using `-y` or `--all`. Selecting Global does not establish project-local readiness.
- **Adopt one workflow.** `github-workflow` covers Git branches, review, and later GitHub collaboration; Superpowers covers feature design, implementation, and validation; BMAD covers requirements, architecture, and structured iteration. Keeping your existing approach does not disable unknown rules or require classifying an unknown framework.
- **Local setup comes before collaboration.** GitHub is offered only after the local summary. Declining ends the flow without a CI/review/ruleset questionnaire. Even an existing GitHub origin is not contacted through `gh` before that opt-in.
- **A small footprint.** A basic run writes `AGENTS.md`, `.agent/policy.md` and, for Claude Code, `CLAUDE.md`. `.agent/bootstrap.yml` appears only when there is something to record: an adopted workflow, the AI reviewer, a verified Superpowers install, or governance. Governance files (`.agent/governance/sensitive-paths.txt` and a `governance:` block) are written only once governance is turned on, and even then enforce nothing until the project has real CI and a configured validation adapter.

Client paths and compatibility:

| Client or mode | Project Skill path | Notes |
|---|---|---|
| Claude Code | `.claude/skills/` | `CLAUDE.md` references the shared `AGENTS.md` |
| Codex | `.agents/skills/` | Uses the shared project Skill directory |
| OpenCode | `.agents/skills/` | BMAD also requires `.opencode/commands` pointers |
| Universal | `.agents/skills/` | Shared-directory mode, not a client application or “install all”; BMAD 6.12.0 does not support this tool ID |

See the [onboarding guide (Chinese)](examples/onboarding.md) for more interaction details and existing-project guidance.

## Usage examples

These recipes map a goal to the wizard decisions and the command section that covers it. Run the commands in a regular terminal, not an agent-owned PTY.

- **Start a brand-new project with Claude Code + GitHub workflow.** Follow the [quick start](#quick-start-initialize-a-project): `cd` into an empty project directory, run `curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash`, then choose `claude-code` and `github-workflow`. The summary reports installed Skill entries, policies, and Git state; open the project in a new Claude Code session and let the agent confirm what it loaded before authorizing work.
- **Bootstrap an existing project without disturbing staged work.** `cd` into the project's Git root (not a subdirectory) and run the same bootstrap command. Existing `origin`, branches, index, and `AGENTS.md` / `.gitignore` content are preserved; staged files stay staged.
- **Add a Skill to an already-set-up project.** Use the [Skills-only entry point](#only-want-to-install-skills): `npx skills add https://github.com/blue126/agent-project-bootstrap` from the project root. This does not re-run project policy or Git setup.
- **Refresh managed files after the toolkit updates.** From the project directory run `curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash -s -- --update` (see [Updating and restoring](#updating-and-restoring)). Files you edited are preserved and listed; nothing is committed.
- **Reuse a project on a new machine.** Clone the project, enter it, then run `curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash -s -- --script rehydrate` to rebuild recoverable runtimes and client entries; Skills and BMAD steps that need a human terminal are printed, not silently completed.

Each recipe ends in a local, reviewable state. GitHub, CI, and protection are separate, opt-in continuation steps.

## Only want to install Skills?

**This is a separate Skills-only entry point. It does not establish the complete project policies or Git environment.** To bootstrap a project, use the [quick start](#quick-start-initialize-a-project) instead.

Enter the project where you want to install Skills, then run:

```bash
npx skills add https://github.com/blue126/agent-project-bootstrap
```

You do not need to clone the toolkit first. The native installer handles Skill, client, scope, and installation-method choices; it may omit questions that do not apply to the detected environment. Completing Skill installation is not the same as completing project initialization.

<details>
<summary>Maintainers: install, list, or link Skills from a local checkout</summary>

These examples are for developing this toolkit from a local clone; replace `/path/to/agent-project-bootstrap` with its path. Run installation from the target project:

```bash
npx skills@1.5.23 add /path/to/agent-project-bootstrap
```

```bash
npx skills@1.5.23 add /path/to/agent-project-bootstrap --list
```

Use the following tool only when user-level links are explicitly wanted. Its links point into the clone, so keep that clone in place. It is not the default project bootstrap path:

```bash
"/path/to/agent-project-bootstrap/scripts/link-skills.sh"
```

```bash
"/path/to/agent-project-bootstrap/scripts/link-skills.sh" --agent claude
```

</details>

## Updating and restoring

### Update a bootstrapped project

First enter the target project directory. Refresh only managed files you have not modified:

```bash
curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash -s -- --update
```

`--update` replaces a managed file only while it matches a version this toolkit has shipped (listed in `releases/managed-file-hashes.txt`); files you edited are preserved and listed, as are recorded selections and unknown metadata. It also lists unedited files that earlier versions wrote, such as `.agent/policies/*.md`, and deletes them only if you confirm in the terminal. `--update` does not rerun installers, start the wizard, or authorize Git or remote operations. If you need to replace your own edits, inspect the diff and explicitly decide whether to use `--force`; even that flag does not silently open a legacy Skills ignore boundary.

### Restore local artifacts on a new machine

Project-owned or customized Skills should be reviewed and committed. Third-party content may be committed where licensing permits, or reproduced through a pinned, verifiable process. Not every installed Skill is a disposable local artifact.

After cloning your project and entering its directory:

```bash
curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash -s -- --script rehydrate
```

The tool reads `skills-lock.json` and any `.agent/bootstrap.yml`, prints the Skills/Superpowers commands you must run in a regular terminal at the recorded revisions, and lists manual BMAD or other pending work honestly. It runs no installer itself. Installation facts, version provenance, and new-session loading cannot be inferred from a single installation record.

## Version-control policies for downstream projects

`policies/policy.md` is distributed as `.agent/policy.md` in the target project; it holds the core rules, workflow selection, and the Git policy. The project's `AGENTS.md` requires agents to read it before initialization, staging, committing, changing ignore rules, or cleanup; no additional Skill is needed.

- **Put project capabilities in Git:** shared configuration, Skills, agents, commands, hooks, workflows, dependency lockfiles, and formal requirements, designs, research, or sanitized validation records. Review sensitive content, portability, and licensing before committing; review shared automation as code.
- **Keep personal state local:** credentials, personal overrides, sessions, caches, and nested worktrees. Runtime directories use local ignore rules; links confirmed to be reproducible receive exact-path exclusion proposals.
- **Preserve existing rules:** generate a minimal root `.gitignore` if it is absent, or append only confirmed changes to an existing file. Report overly broad rules that hide assets rather than deleting rules or untracking files automatically. `.gitignore` is not a secret scanner.
- **Migrate legacy Skills boundaries separately:** `--update`, including `--force`, preserves differing existing Skills ignore files. The wizard separately shows the legacy whole-directory-ignore migration and affected candidates, then requests confirmation. Custom rules are not migrated automatically.
- **Keep acceptance stages separate:** policy installation, rule application, client loading, first-commit validation, and remote publication are different states. See the complete [project policy](policies/policy.md).

<details>
<summary>Advanced: preview or apply ignore rules separately</summary>

```bash
curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash -s -- --script configure-git-ignore --project "$PWD"
```

After reviewing the exact diff, replace `TOKEN` with the reported snapshot token to apply it. Stale snapshots are rejected:

```bash
curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash -s -- --script configure-git-ignore --project "$PWD" --apply --expect TOKEN
```

Legacy Skills migration requires `--migrate-skills` in both the preview and application commands. This helper's required `--project` differs from the main wizard's optional `--target`.

</details>

## Optional GitHub collaboration

After the local summary, you can create or connect a GitHub repository and establish CI collaboration safeguards. The wizard first inspects project workflows instead of guessing a test command or technology stack.

For a project without a workflow, an explicitly confirmed setup writes only `.github/workflows/ci.yml`: a marked CI skeleton with `workflow_dispatch`, read-only permissions, and a visibly failing `CI setup pending — not a merge gate` job. It neither checks out code nor installs dependencies, runs a guessed command, creates a green check, commits, or pushes. Once the project has real implementation, replace it with the project's real triggers and validation, review and publish that change, then rerun bootstrap to verify the resulting GitHub Actions evidence.

A workflow file is configuration, not proof. Required checks and merge protection remain pending until a current GitHub Actions run succeeds for the project’s actual commit; bootstrap never turns a placeholder into a merge gate.

You can choose Claude or ChatGPT (Codex) to review pull requests. Claude needs the official `/install-github-app`, run by you in the project's Claude Code session; Codex needs code review turned on for the repository in ChatGPT's Codex settings (comment `@codex review` on a PR to request one). The wizard records your choice and shows the steps; it does not authorize an agent to install an App, enable a service, configure authentication or secrets, enable auto-merge, or approve code. When an actual project workflow, commit, and GitHub repository exist, enter an explicit PR number to verify bot feedback on its current revision. This verifies feedback availability only—not merge approval or which review service posted it. Governance-sensitive changes require human handling.

### Create a GitHub repository

The default wizard creates or connects repositories without publishing code. When calling the underlying tools separately, specify both the project and repository:

```bash
curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash -s -- --script create-github --source "$PWD" --repo owner/repository --visibility private --create-only
```

```bash
curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash -s -- --script create-github --source "$PWD" --repo owner/existing-repository --attach-only
```

Neither mode stages, commits, pushes, or replaces a conflicting `origin`. Confirm the repository name, creation visibility, and operation explicitly. Publishing code later still requires separate authorization.

### Configure GitHub main protection

Once the remote project and branch exist, and this remote change has been authorized:

```bash
curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash -s -- --script configure-github --repo owner/repository
```

This idempotently configures the baseline Protect main ruleset: pull requests, resolved review threads, and squash merges, without requiring a positive approval count. Project CI gates use the downstream project's own evidence: a required check must report on every PR, so a workflow that filters `pull_request` by paths or a job skipped by a job-level `if` is refused. Once those strict gates are verified, the repository's "Update branch" button (`allow_update_branch`) is turned on. Before an existing ruleset is replaced, its restorable JSON is saved under `.agent/runtime/github-backups/`. This repository's self profile is not the downstream default. Governance starts with `validation: pending` and `auto_merge: disabled`; auto-merge is not enabled by default.

<details>
<summary>Advanced: explicit options, other target directories, and legacy publication</summary>

**Use the main entry point's `--target` only when operating on a project outside your current directory:**

```bash
curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash -s -- --target "/path/to/another/project"
```

Use the bounded explicit-options entry point only when the user has already specified all choices. Agents should not request a configuration string just to bypass interaction:

```bash
curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash -s -- --workflow github-workflow --skip-skills --ai-reviewer none
```

`--install-skills` and `--install-superpowers` require a real interactive terminal. Superpowers installation verifies the pinned tag against its known-good commit first. When configuring a project adapter, use the project's own validation entry point. The public runtime bundles no technology-stack adapters and does not accept verbal claims as evidence:

```bash
curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash -s -- --script configure-validation --project "$PWD" --manifest .agent/validation/adapter.json --mode shadow
```

**Legacy publication creates a commit and uploads code; it is not the basic wizard.** Use it only after the user explicitly authorizes these actions, reviews the file scope, and completes pre-publication checks:

```bash
curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash -s -- --workflow github-workflow --skip-skills --ai-reviewer none --create-github --github-repo owner/repository --github-visibility private
```

It automatically stages only the bootstrap skeleton, including a reviewed root `.gitignore`, and rejects unrelated unreviewed changes or pre-existing staged content. A temporary index is used to check the candidate tree before publication. Unsafe links, nested repositories, current files over 10 MiB, and invalid JSON/YAML/TOML/Shell syntax are rejected. YAML checks require PyYAML; TOML requires Python 3.11+. Local Gitleaks 8.19+ must scan the candidate content and existing main history. A missing scanner, shallow history, or failed scan stops publication without automatically installing dependencies.

Project ignore/allow comments cannot silently narrow that scan. Projects with active hooks must use their normal publication workflow; hooks are not bypassed to publish. Failed checks leave the real index unchanged. Passing checks does not prove the absence of secrets or replace application-schema and functional validation.

</details>

## Project structure and maintenance

- `AGENTS.md` is the shared policy entry point; when Claude is selected, `CLAUDE.md` references it.
- `.agent/policy.md` is the downstream project policy. `.agent/bootstrap.yml`, when present, records explicit choices (workflow, AI reviewer), verified installation information, and governance state—not wizard progress, file hashes, or authorization. `.agent/governance/` exists only once governance is turned on and enforces nothing on its own.
- Superpowers uses managed `v6.3.0` and an immutable ref. BMAD installation is separate from workflow execution.
- Other third-party provenance, licensing, and customization are recorded in `third-party-sources.yml`; managed integrations live in `integrations/`. `human-3-development-assessor` has no upstream license and is listed as `Visit upstream` only: it is not bundled, copied, patched, automatically downloaded, or installed with one click.

## Contributing

Contributions via GitHub issues and pull requests are welcome. Before contributing:

1. Read `AGENTS.md`—it is the cross-agent project policy.
2. Branch from the default remote branch; never commit directly to it.
3. Keep the public core tech-stack-agnostic; put project-specific validation in consumer adapters.
4. Record source, immutable ref, license, and copyright for any new third-party content.
5. Never commit secrets, personal data, internal URLs, consumer config, transcripts, or persistent memory.

Local checks (`shellcheck`, `bash -n`, `python3 -m compileall`) give early feedback; the full test suite and CI provide independent evidence for review and merge. See the full [contribution guide](CONTRIBUTING.md) for maintenance, testing, and packaging.

Governance-sensitive paths are not modified by auto-fixers or auto-merge; PRs should state behavior changes, risks, verification results, and any checks not run.

## License

This repository distributes toolkit source; it does not mean components are installed or active in this checkout. Original project code is MIT-licensed; bundled third-party content retains its original licenses—see [third-party notices](THIRD_PARTY_NOTICES.md). Do not commit credentials, personal state, or private transcripts. Preserve formal project reports after review, sanitization, and license checks.
