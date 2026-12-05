<!-- Managed by agent-project-bootstrap. `--update` replaces this file only while it matches a released version; put project rules in AGENTS.md. -->
# Agent project policy

## Core

- Treat the project-root `AGENTS.md` as the cross-agent policy source.
- Follow the user's current request and the project's verified state; do not invent missing repository, remote, or deployment context.
- Inspect before editing, keep changes scoped, and preserve unrelated user work.
- Verify changes in proportion to their risk before claiming completion.
- Do not expose credentials, private data, or generated personal records.
- Agent-specific instruction files may add harness guidance but must not duplicate or override cross-agent policy.

## Workflow selection

Workflow frameworks are explicit, mutually exclusive execution modes.

- Known values are `none`, `github-workflow`, `superpowers`, and `bmad`.
- A generic bootstrap request selects no active workflow. Guide the user to the terminal onboarding wizard; do not choose for them or recreate it as a chat questionnaire.
- The wizard detects only `github-workflow`, `superpowers`, and `bmad`. Keep detected workflows without activating, reinstalling, or overwriting them. Detection is not permission to execute them.
- If no known workflow is found, offer an explicit adopt-and-install choice for one known workflow or the skip option. Confirm the installation and later configuration write; neither runs workflow tasks. When artifacts exist but no active choice is recorded, the user may preserve activation state or explicitly adopt one installed pack. Never take the first detected pack as the active choice. Do not classify unknown/custom workflows; skipping does not disable their rules or remove instructions.
- Installation and activation are separate decisions. Multiple packs may be installed by explicit request outside the wizard, but only one workflow may be active for a task. Bootstrap never activates multiple workflows together.
- Activate a workflow only when the user explicitly opts in or `.agent/bootstrap.yml` records an explicit `workflow_id`. Without that file the active workflow is `none`. Component inventory alone is not activation.
- If instructions request incompatible workflows, stop workflow execution and ask the user to choose one.
- Selecting an active workflow is not permission to install components. Confirm project clients first, then obtain an explicit installation choice and scope. Ordinary Skills are always offered separately, even if a workflow or other Skills already exist; they are not a workflow mode. Reuse confirmed client targets without suppressing native scope/method prompts. A saved preference does not authorize a later install.
- Superpowers is the managed pack for `superpowers`, not a general third-party Skill category. BMAD is the `bmad` workflow; its installation likewise does not start a BMAD workflow.
- A selected workflow may not weaken `AGENTS.md`, safety constraints, or explicit user instructions.
- Changing an existing active selection is a deliberate configuration change and should be reviewed like code; resuming onboarding must not silently replace it.

## Authority and authorization

- When `origin/main` exists, it is the eventual code authority. Fetch and compare before publishing work.
- Do not assume an `origin` remote, a GitHub repository, or even an initialized Git repository exists.
- Never develop, commit, or push directly on `main` or `master`. Create a purpose-specific branch first.
- Do not create commits, push branches, open pull requests, or mutate remote state without user authorization.
- Standard stateless onboarding may explicitly create or connect a repository using `--create-only` or `--attach-only`; it does not stage, commit, or push. Re-running onboarding reinspects actual state, not a saved wizard position.
- The separate legacy explicit bootstrap `--create-github` invocation, with repository and visibility supplied by the user, authorizes only its generated bootstrap commit, repository creation, `origin`, and initial `main` push. This exception does not authorize unrelated files or bypass the pre-commit review below.
- Installing this policy is not evidence that the first commit's contents have been reviewed or verified. Report policy installation, asset review, local validation, CI, review, and protection as separate evidence; leave missing evidence pending or blocked.
- Do not discard, overwrite, or rewrite user work unless the user explicitly authorizes the exact destructive action. A merged branch or pull request never justifies deleting uncommitted, untracked, or ignored work; inspect and preserve it before branch or worktree cleanup.

## Task worktree lifecycle

This is an Agent behavior policy, not a local cleanup CLI, daemon, or schedule. Once adopted by the project, it authorizes cleanup without asking for permission each time, but only when every check below passes. It does not authorize merging a PR: merge still requires explicit user authorization.

### Scope and timing

- Apply only to worktrees and local branches created by an Agent for an identified task in this repository. Establish ownership and the associated repository/PR from reliable task records; a branch name or directory name alone is not proof.
- Never remove the primary checkout, user-created worktrees or branches, worktrees used by another running session, or remote branches. Remote branch cleanup belongs to governance's remote cleanup. If ownership or session use cannot be established, preserve the resource and report why.
- Worktrees with a runtime-managed lifecycle, such as Claude Code's `.claude/worktrees/`, belong to that runtime. Exclude them from this procedure; do not duplicate its cleanup.
- At the start of each task, inspect `git worktree list --porcelain` for eligible leftovers from PRs merged while their session was absent. When a PR merges while its task session is still present, clean up immediately after the checks pass and the session has finished using the worktree. Run removal from a surviving checkout, not from inside the worktree being removed.
- `git worktree prune` may run at any time: it removes stale administrative records, not worktree directories or branches. It does not establish that a live worktree is safe to remove.

### Required checks (all must pass)

1. Verify the exact repository and task PR with `gh pr view <PR> --repo <OWNER/REPOSITORY> --json state,headRefOid,headRefName`. Require `state` to be `MERGED`, and verify the PR corresponds to the task branch. A closed PR, missing PR, unavailable `gh`, failed request, or ambiguous association is not sufficient.
2. Inspect the target with `git status --porcelain --ignored` (use `git -C <path>` when outside it). There must be no uncommitted tracked changes or untracked content. List ignored files individually, including contents of ignored directories (`git ls-files --others --ignored --exclude-standard`), and establish that every ignored artifact can be regenerated before proceeding. Unknown, private, or non-regenerable ignored content must be preserved and blocks cleanup; do not assume an ignored directory is disposable. Do not stash, reset, clean, or discard content to make a worktree qualify.
3. Read the local branch HEAD and confirm it matches the worktree HEAD. Require either exact equality with the verified PR's `headRefOid`, or that HEAD is an ancestor of `origin/<default-branch>` using `git merge-base --is-ancestor <HEAD> origin/<default-branch>`. For the ancestry check, verify origin's repository and actual default branch and fetch it successfully first; never rely on a stale tracking ref or assume the default branch is main. Exact PR head equality also handles squash/rebase merges without depending on commit ancestry. Any additional local commits require the ancestry proof; branch names or a merged PR alone are insufficient.

If any required check fails or evidence is unavailable, preserve the worktree and branch and report the specific reason. Recheck HEAD, status, and session use immediately before removal; if anything changed, stop and re-evaluate rather than using earlier evidence.

### Least destructive removal

After all checks pass, use `git worktree remove <path>` without `--force`, then `git branch -d <branch>`. If worktree removal fails, preserve the branch and report the failure; do not escalate to forced removal or direct directory deletion.

Only if exact equality with `headRefOid` passed and `git branch -d` refuses because squash merging left the branch unrecognized as merged may the Agent use `git branch -D <branch>`. Before this fallback, verify the branch still has that exact HEAD and is not checked out in another worktree. Other deletion failures, a refusal caused by a rebase merge, or ancestry-only evidence do not authorize `-D`; preserve the branch and report why. Report the resources removed and any retained resources with their reasons.

## Pull request merges

Merging, enabling auto-merge, and updating a PR branch are remote writes: each needs explicit user authorization.

- Before merging, confirm every check has finished and read the review conclusions and open threads. Resolve blocking findings first; a pending or skipped check is not a pass.
- Enable auto-merge only when required status checks are effective on the target branch; without them GitHub merges immediately. Limit it to low-risk PRs that change only documentation, planning artifacts, or tests. Never enable it for infrastructure code (Terraform, Ansible, deployment configuration): run the real plan or `--check --diff`, report the result, and leave the merge to a person.
- With strict required checks, auto-merge waits while the branch is behind the base branch and does not update it. Update with `gh pr update-branch` or the "Update branch" button, then let CI pass again.
- A required check must report on every PR. Do not propose a check whose workflow filters `pull_request` by `paths`/`paths-ignore` or whose job a job-level `if` can skip; decide inside the job and report a result. Do not require third-party app checks, matrix jobs that can be skipped, or discovery helper jobs.
- Deployment, release, and apply pipelines that write external systems are never PR validation or required checks.

## Decide by purpose, not by path or producer

Track durable assets needed to understand, reproduce, operate, or maintain the shared project, subject to sensitivity and license review. Being generated, hidden, underscore-prefixed, installed by an Agent, or located in an `output` directory is not a reason by itself to exclude a file.

| Asset purpose | Default treatment |
| --- | --- |
| Shareable project instructions, Skills, agents, hooks, commands, workflows, and portable project settings | Track the reviewed shared configuration and code, including assets in hidden directories. Keep personal overrides separate. |
| Dependency lockfiles and other reproducibility metadata | Track when used to reproduce the project's dependencies or tooling; distinguish these from temporary runtime locks. |
| Formal requirements, designs, architecture decision records (ADRs), project research, and sanitized validation/review evidence | Track reviewed, durable project records even if generated by a tool. Remove sensitive content and confirm redistribution rights first. |
| Credentials, tokens, private keys, personal overrides, conversation transcripts, personal assessments, and persistent user memory | Exclude from Git. Publish only a separately reviewed, sanitized project record where appropriate, never the private source material. |
| Runtime logs, runtime databases, PID files, mutex/lock state, caches, and reproducible build artifacts | Exclude with purpose-specific paths or patterns. A database fixture or required release asset may instead be a reviewed project asset; its extension is not the decision. |
| Nested worktrees and machine-specific/nonportable configuration | Exclude; share portable templates or documented setup instead. Do not accidentally stage a nested repository as project content. |

Third-party tooling may either be tracked after provenance, license, and sensitivity review, or reproduced through a documented bootstrap pinned to an immutable commit or content digest, with the release version recorded where applicable and downloaded content verified against the pin. Record the source and exact pin, preserve required notices, and verify that a fresh installation reconstructs the expected assets. A floating ref, an undocumented local installation, or an untested download command is not a reproducibility substitute. Existing integration-specific runtime and licensing rules still apply; this policy does not authorize installation or redistribution.

Treat shared instructions and automation as code: review invoked commands, network destinations, downloads and their verification, and permission changes before accepting them. Portable settings must not embed credentials, personal paths, or host-specific assumptions. Track a symlink only after verifying its relative, in-repository tracked target, the target's contents, and behavior on supported platforms; reject broken, absolute, escaping, or machine-dependent links. A symlink does not make an untracked external installation reproducible.

## Ignore rules and existing projects

- Preserve existing ignore rules by default. Inspect their effects, explain proposed changes and the assets they expose or hide, and obtain confirmation before changing them. Do not silently remove a rule or force-add a hidden asset to bypass it.
- Use narrow, purpose-specific exclusions. Do not introduce blanket `/.*`, `/_*`, `*.lock`, `output/`, or `*.db` rules: these can hide shared settings, formal deliverables, dependency locks, or fixtures. Review an existing broad rule with the user rather than automatically rewriting it.
- For mixed Agent directories, use explicit local exclusions or a reviewed local allowlist maintained for the tools actually used. When negating nested ignore rules, unignore parent directories before children. New shared directories require checking the allowlist; never assume a hidden directory is personal state.
- Prefer framework-local ignore files for caches and temporary renderings. Keep BMad configuration/customizations reproducible and formal `_bmad-output/` requirements, designs and research reviewable; do not exclude them by directory name alone. Do not add irrelevant language/framework templates.
- Share portable launch/configuration files through repository-relative paths, parameters, environment variables or local overrides. Review settings individually before migrating personal configuration into shared configuration; never default to unrestricted permissions, disabled sandboxing or approval bypasses just to reduce prompts.
- `.gitignore` is neither a secret scanner nor a security boundary. It does not untrack files already in Git, prevent force-adding files, or remove secrets from history. Review content independently; if sensitive data is found, stop publication and report safe remediation without exposing the secret or rewriting history without authorization.

If committed credentials are discovered, stop further propagation. Revocation/rotation and any history cleanup require their own explicit authorization; changing ignore rules does not remediate an exposed credential. Do not stash, untrack, delete or commit unrelated work as part of bootstrap. Preserve and report unknown files, and restrict cleanup to confirmed regenerable artifacts in the authorized scope.

## Pre-commit asset review

Before any commit, including an initial or bootstrap-generated commit:

1. Inspect the repository root, branch, worktrees, status, tracked and untracked files, and relevant ignored paths. Explain what will be tracked, excluded, or reproduced and why; surface conflicting ignore rules, existing staged changes, and unresolved sensitivity or license questions.
2. Inspect candidate files and their full content, not just filenames or a diff summary. Check hidden assets, symlinks and their targets, nested repositories/worktrees, and unexpectedly large files or binaries. Do not recurse into or publish another worktree by accident.
3. Review shared instructions and automation for command, network, download, and permission impact. Validate changed configuration syntax/schema and portable references using the project's applicable tools.
4. Run the project's secret scan over the intended commit content. Verify that its configuration is valid and its coverage includes the selected hidden/generated assets; do not treat an absent scanner, invalid configuration, skipped paths, or an unrun check as a pass. Report gaps and resolve them before claiming verification or publishing.
5. Stage only explicitly reviewed paths belonging to the authorized change. Never use broad staging such as `git add .` or `git add -A`; preserve unrelated staged and unstaged work and ask about conflicts rather than silently modifying it.
6. Inspect the final staged file list and complete staged diff/content, including symlink modes/targets, deletions, and binary/large-file handling. Re-run affected checks if content changes. Report validation and scan results, limitations, and the track/exclude/reproduce decisions before requesting any missing commit or publication authorization.

## First-publication acceptance

A fresh checkout must reproduce the project's Agent capabilities through the documented process. Formal project assets must be committed, not merely present on disk; credentials, personal state, caches and nested worktrees must not be included. Existing user work must be preserved and the inclusion/exclusion decisions reviewable. Policy installation and ignore-rule preparation alone do not meet these publication criteria. Add CI secret scanning when the project supports it, without treating it as a substitute for the local pre-publication scan.
