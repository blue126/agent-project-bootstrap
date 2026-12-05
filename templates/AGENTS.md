# AGENTS.md

This file is the cross-agent policy source for this project. Agent-specific files may add harness instructions but must not duplicate or override it.

## Project policy

Read and follow `.agent/policy.md`: core rules, workflow selection, and the Git asset, branch, and worktree policy. Use it for purpose-based asset tracking, exclusions, and pre-commit review, including shared hidden or generated assets. Installing the policy does not mean first-commit contents are verified; report what will be tracked, excluded, or reproduced and the review evidence separately.

## Repository authority

When `origin/main` exists, it is the eventual code authority. Do not assume an `origin` remote exists in a newly initialized project.

Never develop, commit, or push directly on `main` or `master`. Use a purpose-specific branch and verify changes before publishing.

Follow [Task worktree lifecycle](.agent/policy.md#task-worktree-lifecycle) for Agent-created task worktrees and local branches: inspect leftovers at task start and clean up after merge only when every check passes. Merge requires explicit user authorization; never force-push or discard user work. Preserve resources when checks fail, and leave runtime-managed worktrees to their runtime.

## Workflow mode

Known workflow modes are `none`, `github-workflow`, `superpowers`, and `bmad`. The active one is `workflow_id` in `.agent/bootstrap.yml`; without that file it is `none`. Workflow execution is opt-in and mutually exclusive: never run more than one workflow for the same task.

Installing components, detecting existing installations, and activating a workflow are separate decisions. Installed files do not authorize workflow execution. If incompatible workflows are requested, stop and ask the user to choose one.

Interactive installers must be run by the user in a regular terminal. Never run them in an Agent-owned PTY, clear `AI_AGENT` or `CODEX_*` detection variables, or add unsolicited `--all`, `-y`, or `-g`.

## Governance and review

`.agent/bootstrap.yml` exists only when it records something: an adopted workflow, the chosen AI pull-request reviewer, a verified Superpowers installation, or governance configuration.

- `components.ai_reviewer` (`claude` or `codex`) records which AI reviewer the user wants on pull requests. It is a reminder only: it does not authorize installing a GitHub App, enabling a service, configuring authentication or secrets, or changing remote settings. The user sets the reviewer up themselves.
- A `governance:` block, with `.agent/governance/sensitive-paths.txt`, appears only after governance is turned on. Read the sensitive-path list before proposing changes to CI configuration, rulesets, or bootstrap configuration; it is an input to human review, not a secret scanner. These files are not evidence that validation, review, or branch protection is active. Missing evidence stays pending or blocked and must never be reported as verified.

## Project-specific instructions

Add durable project-specific commands, architecture constraints, and validation requirements below this heading.
