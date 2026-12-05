#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
skills_cli_version="1.5.23"
superpowers_upstream="https://github.com/obra/superpowers.git"
superpowers_tag="v6.3.0"
superpowers_ref="b36e0829c6d0140e93cfef2ca599b1b07d4a7797"
governance_observe_runtime_sha="20ae04d640f252201e660db977a43a41f4bfccb0"
# The unqualified human entry is deliberately stateless: every run reconciles
# observable project state. Legacy explicit operations retain their scope.
legacy_request=false
for argument in "$@"; do
  case "${argument}" in
    --target|--onboard) ;;
    --resume|--status|--json|--revisit)
      echo "Onboarding no longer stores progress. Re-run the toolkit's bootstrap.sh from your project directory; --target DIR is only needed for another target." >&2
      exit 2 ;;
    --*) legacy_request=true ;;
  esac
done
if [[ "${legacy_request}" == false ]]; then
  exec "${repo_root}/scripts/onboard.sh" "$@"
fi

target_dir="$(pwd)"
adopt_existing=false
project_agents=()
workflow=""
repository_skills_mode=""
superpowers_mode=""
ai_reviewer_mode=""
init_git=false
update_mode=false
force=false
create_github=false
configure_github=false
github_repository=""
github_visibility=""
governance_observe_mode="skip"
running_under_agent=false

# shellcheck disable=SC1091
source "${repo_root}/scripts/lib/agent-environment.sh"
# shellcheck disable=SC1091
source "${repo_root}/scripts/lib/toolkit-source.sh"
if is_agent_environment; then
  running_under_agent=true
fi

usage() {
  cat <<'EOF'
Start here (see README for prerequisites). From YOUR project directory:
  curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash

The launcher runs the pinned release from a temporary directory and removes it
afterwards; nothing is installed outside your project. With no arguments, the
wizard targets the current working directory and displays that path before you
start. Pass options after `bash -s --`, for example:
  curl -fsSL .../install.sh | bash -s -- --update
Use --target DIR only to initialize a different directory.

Explicit/advanced options:
Usage: scripts/bootstrap.sh [--target DIR] [--workflow MODE]
                            [--update [--force]]
                            [--install-skills | --skip-skills] [--init-git]
                            [--install-superpowers | --skip-superpowers]
                            [--ai-reviewer claude|codex|none]
                            [--create-github --github-repo OWNER/REPOSITORY
                             --github-visibility VISIBILITY]
                            [--configure-github --github-repo OWNER/REPOSITORY]
                            [--install-governance-observe]

Initialize Agent project policy in an empty or existing directory without overwriting files.

  --target DIR          Project directory (default: current directory)
  --agent ID            Select project clients for templates and installers (repeatable; with
                        --update it can only add CLAUDE.md for Claude Code)
  --adopt-existing      Preserve existing instructions while adding managed policy
  --workflow MODE       Active mode: none, github-workflow, superpowers, or bmad
  --install-skills      Interactively choose Curated Skills and target agents
  --skip-skills         Do not install Curated Skills during bootstrap
  --install-superpowers Advanced: install the inactive or active Superpowers pack
  --skip-superpowers    Do not install the Superpowers workflow pack
  --ai-reviewer R       github-workflow only: AI pull-request reviewer to set up
                        later, claude or codex (ChatGPT), or none. Records the
                        choice and prints setup guidance; installs nothing.
  --update              Refresh bootstrap-managed files that you have not edited
                        and offer to remove files earlier versions wrote
  --force               With --update, also overwrite files you have edited
  --init-git            Run git init when the target is not already a Git repository
  --create-github       Create the explicit repository, add origin, and push main
  --configure-github    Create or reconcile the Protect main GitHub ruleset
  --github-repo REPO    Explicit OWNER/REPOSITORY target for GitHub operations
  --github-visibility V Repository visibility: private, public, or internal
  --install-governance-observe
                        Install the observe-only thin caller pinned to the released runtime SHA
  -h, --help            Show this help
EOF
}

verify_superpowers_ref() {
  command -v git >/dev/null 2>&1 || {
    echo "git is required to verify the pinned Superpowers ref" >&2
    exit 1
  }

  remote_refs="$(
    git ls-remote "${superpowers_upstream}" \
      "refs/tags/${superpowers_tag}" "refs/tags/${superpowers_tag}^{}"
  )"
  resolved_ref="$(printf '%s\n' "${remote_refs}" | awk '/\^\{\}$/ { print $1; exit }')"
  if [[ -z "${resolved_ref}" ]]; then
    resolved_ref="$(printf '%s\n' "${remote_refs}" | awk 'NR == 1 { print $1 }')"
  fi

  if [[ "${resolved_ref}" != "${superpowers_ref}" ]]; then
    echo "Superpowers ${superpowers_tag} resolved to '${resolved_ref:-missing}', expected ${superpowers_ref}" >&2
    echo "Refusing installation until the managed integration pin is reviewed." >&2
    exit 1
  fi
}

hash_file() {
  # macOS ships shasum but not sha256sum.
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target)
      [[ $# -ge 2 ]] || { echo "--target requires a directory" >&2; exit 2; }
      target_dir="$2"
      shift 2
      ;;
    --agent)
      [[ $# -ge 2 ]] || { echo "--agent requires a client ID" >&2; exit 2; }
      case "$2" in claude-code|codex|opencode|universal) ;; *) echo "Unknown project agent: $2" >&2; exit 2 ;; esac
      if [[ ${#project_agents[@]} -gt 0 ]]; then
        for client in "${project_agents[@]}"; do
          [[ "${client}" != "$2" ]] || { echo "Duplicate project agent: $2" >&2; exit 2; }
        done
      fi
      project_agents+=("$2")
      shift 2
      ;;
    --adopt-existing)
      adopt_existing=true
      shift
      ;;
    --workflow)
      [[ $# -ge 2 ]] || { echo "--workflow requires a mode" >&2; exit 2; }
      workflow="$2"
      shift 2
      ;;
    --install-skills)
      [[ -z "${repository_skills_mode}" || "${repository_skills_mode}" == install ]] || {
        echo "--install-skills conflicts with --skip-skills" >&2
        exit 2
      }
      repository_skills_mode="install"
      shift
      ;;
    --skip-skills)
      [[ -z "${repository_skills_mode}" || "${repository_skills_mode}" == skip ]] || {
        echo "--skip-skills conflicts with --install-skills" >&2
        exit 2
      }
      repository_skills_mode="skip"
      shift
      ;;
    --install-understand-anything)
      echo "Understand Anything is no longer part of this toolkit; install it from its upstream project if you need it" >&2
      exit 2
      ;;
    --skip-understand-anything)
      # Accepted for older scripts; there is nothing to skip any more.
      shift
      ;;
    --install-superpowers)
      [[ -z "${superpowers_mode}" || "${superpowers_mode}" == install ]] || {
        echo "--install-superpowers conflicts with --skip-superpowers" >&2
        exit 2
      }
      superpowers_mode="install"
      shift
      ;;
    --skip-superpowers)
      [[ -z "${superpowers_mode}" || "${superpowers_mode}" == skip ]] || {
        echo "--skip-superpowers conflicts with --install-superpowers" >&2
        exit 2
      }
      superpowers_mode="skip"
      shift
      ;;
    --ai-reviewer|--select-claude-auto-review|--skip-claude-auto-review)
      case "$1" in
        --ai-reviewer)
          [[ $# -ge 2 ]] || { echo "--ai-reviewer requires claude, codex, or none" >&2; exit 2; }
          choice="$2"; shift 2 ;;
        # Older spellings of the Claude-only question.
        --select-claude-auto-review) choice="claude"; shift ;;
        *) choice="none"; shift ;;
      esac
      case "${choice}" in claude|codex|none) ;; *) echo "--ai-reviewer must be claude, codex, or none" >&2; exit 2 ;; esac
      [[ -z "${ai_reviewer_mode}" || "${ai_reviewer_mode}" == "${choice}" ]] || {
        echo "Conflicting AI reviewer choices: ${ai_reviewer_mode} and ${choice}" >&2
        exit 2
      }
      ai_reviewer_mode="${choice}"
      ;;
    --init-git)
      init_git=true
      shift
      ;;
    --update)
      update_mode=true
      shift
      ;;
    --force)
      force=true
      shift
      ;;
    --create-github)
      create_github=true
      shift
      ;;
    --configure-github)
      configure_github=true
      shift
      ;;
    --github-repo)
      [[ $# -ge 2 ]] || { echo "--github-repo requires OWNER/REPOSITORY" >&2; exit 2; }
      github_repository="$2"
      shift 2
      ;;
    --github-visibility)
      [[ $# -ge 2 ]] || { echo "--github-visibility requires private, public, or internal" >&2; exit 2; }
      github_visibility="$2"
      shift 2
      ;;
    --install-governance-observe)
      governance_observe_mode="install"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

# Which modes came from the command line, before any default or prompt fills
# them in.
cli_ai_reviewer_mode="${ai_reviewer_mode}"
record_helper=(python3 "${repo_root}/scripts/lib/bootstrap-record.py")

if [[ "${update_mode}" == true ]]; then
  command -v python3 >/dev/null || { echo "python3 is required to preserve update metadata" >&2; exit 2; }
  if [[ "${repository_skills_mode}" == install || "${superpowers_mode}" == install ||
        "${governance_observe_mode}" == install ||
        "${init_git}" == true || "${create_github}" == true || "${configure_github}" == true ||
        -n "${github_repository}" || -n "${github_visibility}" || "${adopt_existing}" == true ]]; then
    echo "--update cannot install components, initialize Git, publish, or change GitHub settings" >&2
    exit 2
  fi
  [[ -d "${target_dir}" ]] || {
    echo "--update requires an existing project directory: ${target_dir}" >&2
    exit 1
  }
  target_dir="$(cd "${target_dir}" && pwd -P)"
  if [[ ! -f "${target_dir}/.agent/policy.md" && ! -f "${target_dir}/.agent/policies/git.md" &&
        ! -f "${target_dir}/.agent/bootstrap.yml" ]]; then
    echo "--update requires a project bootstrapped earlier; no .agent/policy.md in ${target_dir}" >&2
    exit 1
  fi
  if [[ -n "${cli_ai_reviewer_mode}" || -n "${workflow}" ]]; then
    echo "--update keeps the recorded workflow and reviewer; use onboarding to change them" >&2
    exit 2
  fi
  record_state="$("${record_helper[@]}" --project "${target_dir}" read)" || exit 1
  workflow="$(printf '%s' "${record_state}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["workflow"])')"
  repository_skills_mode="skip"
  superpowers_mode="skip"
elif [[ "${force}" == true ]]; then
  echo "--force applies to --update only" >&2
  exit 2
fi

if [[ -n "${workflow}" && "${workflow}" != superpowers && -z "${superpowers_mode}" ]]; then
  superpowers_mode="skip"
fi

if [[ "${running_under_agent}" == true ]]; then
  if [[ "${repository_skills_mode}" == install || "${superpowers_mode}" == install ]]; then
    echo "Interactive Skill installation must be run by the user in a regular terminal, not by an Agent process." >&2
    echo "Do not unset Agent or Codex detection variables to bypass this guard." >&2
    exit 2
  fi
  if [[ -z "${workflow}" || -z "${repository_skills_mode}" || ( "${workflow}" == superpowers && -z "${superpowers_mode}" ) || ( "${update_mode}" == false && "${workflow}" == github-workflow && -z "${ai_reviewer_mode}" ) ]]; then
    echo "An Agent process cannot host the interactive bootstrap selectors." >&2
    echo "Give the user the command to run in a regular terminal; do not claim a selector is waiting in an Agent PTY." >&2
    exit 2
  fi
fi

if [[ -z "${repository_skills_mode}" ]]; then
  if [[ -t 0 && -t 1 ]]; then
    read -r -p "Open the Curated Skills selector now? [y/N]: " skills_choice
    case "${skills_choice}" in
      y|Y|yes|YES) repository_skills_mode="install" ;;
      *) repository_skills_mode="skip" ;;
    esac
  else
    echo "Interactive Curated Skills choice is required." >&2
    echo "Guide the user to run this script in a terminal so npx can present the selector." >&2
    exit 2
  fi
fi

if [[ -z "${workflow}" ]]; then
  if [[ -t 0 && -t 1 ]]; then
    echo "Select the one active workflow for this project:"
    echo "  1) none"
    echo "  2) github-workflow"
    echo "  3) superpowers"
    echo "  4) bmad"
    echo "This path records the chosen workflow only; bmad has no installer here. Use the onboarding wizard to install one."
    while [[ -z "${workflow}" ]]; do
      read -r -p "Workflow [1-4]: " workflow_choice
      case "${workflow_choice}" in
        1) workflow="none" ;;
        2) workflow="github-workflow" ;;
        3) workflow="superpowers" ;;
        4) workflow="bmad" ;;
        *) echo "Choose 1, 2, 3, or 4." >&2 ;;
      esac
    done
  else
    echo "Interactive bootstrap choices are required." >&2
    echo "Guide the user to run this script in a terminal; do not choose a workflow or create a chat questionnaire." >&2
    exit 2
  fi
fi

case "${workflow}" in
  none|github-workflow|superpowers|bmad) ;;
  *)
    echo "Invalid workflow '${workflow}'; choose none, github-workflow, superpowers, or bmad" >&2
    exit 2
    ;;
esac

if [[ "${workflow}" != github-workflow && -n "${cli_ai_reviewer_mode}" && "${cli_ai_reviewer_mode}" != none ]]; then
  echo "--ai-reviewer requires --workflow github-workflow" >&2
  exit 2
fi

if [[ "${update_mode}" == false && "${workflow}" == github-workflow && -z "${ai_reviewer_mode}" ]]; then
  if [[ -t 0 && -t 1 ]]; then
    echo "AI pull-request reviewer to set up later (this records the choice and prints guidance; it installs nothing):"
    echo "  1) none"
    echo "  2) claude  - Claude GitHub App, installed with /install-github-app in Claude Code"
    echo "  3) codex   - ChatGPT Codex code review, enabled in Codex settings"
    while [[ -z "${ai_reviewer_mode}" ]]; do
      read -r -p "Reviewer [1-3]: " reviewer_choice
      case "${reviewer_choice}" in
        1|"") ai_reviewer_mode="none" ;;
        2) ai_reviewer_mode="claude" ;;
        3) ai_reviewer_mode="codex" ;;
        *) echo "Choose 1, 2, or 3." >&2 ;;
      esac
    done
  else
    echo "Interactive AI reviewer choice is required for github-workflow." >&2
    echo "Guide the user to run this script in a terminal; do not choose on their behalf." >&2
    exit 2
  fi
fi

if [[ -z "${superpowers_mode}" ]]; then
  if [[ "${workflow}" != superpowers ]]; then
    superpowers_mode="skip"
  elif [[ -t 0 && -t 1 ]]; then
    read -r -p "Install the pinned Superpowers workflow pack now? [Y/n]: " superpowers_choice
    case "${superpowers_choice}" in
      n|N|no|NO) superpowers_mode="skip" ;;
      *) superpowers_mode="install" ;;
    esac
  else
    echo "Interactive Superpowers workflow-pack choice is required." >&2
    echo "Guide the user to run this script in a terminal so npx can present the pinned selector." >&2
    exit 2
  fi
fi

if [[ "${repository_skills_mode}" == install && ( ! -t 0 || ! -t 1 ) ]]; then
  echo "--install-skills requires an interactive terminal so npx can present Skill and agent choices." >&2
  echo "Run bootstrap in a TTY or guide the user to run the npx installer directly." >&2
  exit 2
fi

if [[ "${superpowers_mode}" == install && ( ! -t 0 || ! -t 1 ) ]]; then
  echo "--install-superpowers requires an interactive terminal so npx can present Skill and agent choices." >&2
  echo "Run bootstrap in a TTY or guide the user to run the pinned Superpowers npx installer directly." >&2
  exit 2
fi

if [[ "${superpowers_mode}" == install ]]; then
  verify_superpowers_ref
fi

if [[ ( "${create_github}" == true || "${configure_github}" == true ) && -z "${github_repository}" ]]; then
  echo "GitHub operations require explicit --github-repo OWNER/REPOSITORY" >&2
  exit 2
fi
if [[ "${create_github}" == false && "${configure_github}" == false && -n "${github_repository}" ]]; then
  echo "--github-repo requires --create-github or --configure-github" >&2
  exit 2
fi
if [[ "${create_github}" == true && -z "${github_visibility}" ]]; then
  echo "--create-github requires --github-visibility private, public, or internal" >&2
  exit 2
fi
if [[ "${create_github}" == false && -n "${github_visibility}" ]]; then
  echo "--github-visibility requires --create-github" >&2
  exit 2
fi

mkdir -p "${target_dir}"
target_dir="$(cd "${target_dir}" && pwd -P)"
git_root="$(git -C "${target_dir}" rev-parse --show-toplevel 2>/dev/null || true)"
if [[ -n "${git_root}" && "$(cd "${git_root}" && pwd -P)" != "${target_dir}" ]]; then
  echo "Target is inside another Git repository; review the project boundary first: ${git_root}" >&2
  exit 1
fi

files=(
  "templates/AGENTS.md:AGENTS.md"
  "policies/policy.md:.agent/policy.md"
)
# CLAUDE.md belongs to Claude Code. Explicit --agent IDs decide; on an update
# without them, recorded project_agents decide, then the file's presence. With
# no selection at all a fresh run keeps the old default of writing it. An update
# can add CLAUDE.md for a newly selected Claude Code but never removes it.
recorded_agents=()
if [[ "${update_mode}" == true ]]; then
  while IFS= read -r client; do
    [[ -z "${client}" ]] || recorded_agents+=("${client}")
  done < <(printf '%s' "${record_state}" | python3 -c 'import json,sys; print("\n".join(json.load(sys.stdin)["project_agents"]))')
fi
include_claude=true
if [[ "${update_mode}" == true && ${#project_agents[@]} -eq 0 && ${#recorded_agents[@]} -gt 0 ]]; then
  include_claude=false
  [[ ! -e "${target_dir}/CLAUDE.md" ]] || include_claude=true
  for client in "${recorded_agents[@]}"; do [[ "${client}" != claude-code ]] || include_claude=true; done
elif [[ "${update_mode}" == true && ${#project_agents[@]} -eq 0 ]]; then
  [[ -e "${target_dir}/CLAUDE.md" ]] || include_claude=false
elif [[ "${update_mode}" == true && -e "${target_dir}/CLAUDE.md" ]]; then
  include_claude=true
elif [[ ${#project_agents[@]} -gt 0 ]]; then
  include_claude=false
  for client in "${project_agents[@]}"; do [[ "${client}" != claude-code ]] || include_claude=true; done
fi
[[ "${include_claude}" == false ]] || files+=("templates/CLAUDE.md:CLAUDE.md")
# The observe caller is governance; an update keeps managing it once installed.
if [[ "${update_mode}" == true ]] &&
   [[ "$(printf '%s' "${record_state}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["governance_observe"])')" == install ]]; then
  governance_observe_installed=true
else
  governance_observe_installed=false
fi
observe_caller=".github/workflows/agent-governance-observe.yml"
if [[ "${governance_observe_mode}" == install || "${governance_observe_installed}" == true ]]; then
  files+=("templates/github/governance-observe.yml:${observe_caller}")
fi

# Files earlier versions wrote that this version no longer manages. --update
# offers to remove the ones still byte-identical to a released version.
legacy_files=(
  .agent/policies/core.md
  .agent/policies/git.md
  .agent/policies/workflow-selection.md
  .agent/runtime/.gitignore
  .agents/skills/.gitignore
)

# True when no component of the project-relative path is a symbolic link, so
# reading, replacing, or deleting it cannot reach outside the project.
inside_project() {
  local path="${target_dir}/$1"
  while [[ "${path}" != "${target_dir}" ]]; do
    [[ ! -L "${path}" ]] || return 1
    path="$(dirname "${path}")"
  done
}

# Check every managed destination and parent before any writes, including updates.
for mapping in "${files[@]}" "manifest:.agent/bootstrap.yml" "manifest:.agent/governance/sensitive-paths.txt"; do
  if ! inside_project "${mapping#*:}"; then
    echo "Refusing symbolic-link policy path: ${target_dir}/${mapping#*:}" >&2
    exit 1
  fi
done

known_hashes="${repo_root}/releases/managed-file-hashes.txt"
updated_files=()
preserved_files=()
kept_legacy_files=()

# True when the file is unedited, so ours to replace. A hash this project
# recorded when bootstrap last wrote the file is the baseline when present;
# otherwise any version bootstrap has shipped for that path counts.
is_released_version() {
  local destination="$1" current="$2" recorded=""
  if [[ -n "${record_state:-}" ]]; then
    recorded="$(printf '%s' "${record_state}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["managed_files"].get(sys.argv[1], ""))' "${destination}")"
  fi
  if [[ "${recorded}" =~ ^[0-9a-f]{64}$ ]]; then
    [[ "${recorded}" == "${current}" ]]
    return
  fi
  awk -F'\t' -v path="${destination}" -v hash="${current}" '$1 == path && $2 == hash { found = 1 } END { exit !found }' "${known_hashes}"
}

install_managed_file() {
  local source="$1" destination="$2"
  mkdir -p "$(dirname "${target_dir}/${destination}")"
  cp "${repo_root}/${source}" "${target_dir}/${destination}"
}

if [[ "${update_mode}" == true ]]; then
  for mapping in "${files[@]}"; do
    source="${mapping%%:*}"
    destination="${mapping#*:}"
    destination_path="${target_dir}/${destination}"
    if [[ ! -e "${destination_path}" ]]; then
      install_managed_file "${source}" "${destination}"
      updated_files+=("${destination} (created)")
      continue
    fi
    current="$(hash_file "${destination_path}")"
    if [[ "${current}" == "$(hash_file "${repo_root}/${source}")" ]]; then
      continue
    elif [[ "${force}" == true ]] || is_released_version "${destination}" "${current}"; then
      install_managed_file "${source}" "${destination}"
      updated_files+=("${destination}")
    else
      preserved_files+=("${destination}")
    fi
  done

else
  conflicts=()else
  conflicts=()
  for mapping in "${files[@]}"; do
    destination="${mapping#*:}"
    if [[ -e "${target_dir}/${destination}" || -L "${target_dir}/${destination}" ]]; then
      [[ "${adopt_existing}" == true && ! -L "${target_dir}/${destination}" ]] || conflicts+=("${destination}")
    fi
  done
  for legacy in .agent/bootstrap.yml .agent/policies/git.md; do
    [[ ! -e "${target_dir}/${legacy}" ]] || conflicts+=("${legacy}")
  done
  if [[ ${#conflicts[@]} -gt 0 ]]; then
    echo "Refusing to overwrite existing project files:" >&2
    printf '  %s\n' "${conflicts[@]}" >&2
    echo "Run again with --update to refresh the files bootstrap manages." >&2
    exit 1
  fi
  for mapping in "${files[@]}"; do
    source="${mapping%%:*}"
    destination="${mapping#*:}"
    if [[ "${adopt_existing}" == true && -e "${target_dir}/${destination}" ]]; then
      if ! cmp -s "${repo_root}/${source}" "${target_dir}/${destination}"; then
        preserved_files+=("${destination}")
        echo "Preserved existing file: ${destination}"
      fi
    else
      install_managed_file "${source}" "${destination}"
    fi
  done
fi

# Write .agent/bootstrap.yml only when it has something to hold: an adopted
# workflow, an AI reviewer, a verified Superpowers install, or governance.
record_args=(--project "${target_dir}" write)
if [[ "${update_mode}" == false ]]; then
  record_args+=(--workflow "${workflow}")
  [[ -z "${ai_reviewer_mode}" ]] || record_args+=(--ai-reviewer "${ai_reviewer_mode}")
  [[ ${#project_agents[@]} -eq 0 ]] || record_args+=(--agents "${project_agents[@]}")
fi
if [[ "${governance_observe_mode}" == install ]]; then
  "${record_helper[@]}" --project "${target_dir}" ensure-governance >/dev/null || exit 1
  record_args+=(--governance-observe "${governance_observe_runtime_sha}")
fi
"${record_helper[@]}" "${record_args[@]}" >/dev/null || exit 1
# Governance files are not in the released hash history; record what we wrote.
if [[ -f "${target_dir}/${observe_caller}" ]] &&
   cmp -s "${repo_root}/templates/github/governance-observe.yml" "${target_dir}/${observe_caller}"; then
  "${record_helper[@]}" --project "${target_dir}" set-managed "${observe_caller}" \
    "$(hash_file "${target_dir}/${observe_caller}")" >/dev/null || exit 1
fi

if [[ "${init_git}" == true ]] && ! git -C "${target_dir}" rev-parse --git-dir >/dev/null 2>&1; then
  # Match what --create-github requires, rather than whatever the user's
  # init.defaultBranch happens to be.
  git -C "${target_dir}" init --quiet
  git -C "${target_dir}" symbolic-ref HEAD refs/heads/main
fi

if [[ "${create_github}" == true ]]; then
  "${repo_root}/scripts/create-github.sh" \
    --source "${target_dir}" \
    --repo "${github_repository}" \
    --visibility "${github_visibility}"
fi

if [[ "${configure_github}" == true ]]; then
  "${repo_root}/scripts/configure-github.sh" --repo "${github_repository}" \
    --backup-dir "${target_dir}/.agent/runtime/github-backups"
fi

skills_agent_flags=()
if [[ ${#project_agents[@]} -gt 0 ]]; then
  skills_agent_flags=(--agent "${project_agents[@]}")
fi

if [[ "${repository_skills_mode}" == install ]]; then
  if [[ "${workflow}" == github-workflow ]]; then
    echo "github-workflow is active; select it in the Curated Skills selector unless it is already available in another approved scope."
  fi
  # A release run installs from the exact release commit so skills-lock.json
  # records a durable, immutable source instead of the temporary directory; a
  # checkout installs from itself.
  verify_toolkit_skills_ref || exit 1
  toolkit_source="$(toolkit_skills_source)"
  (
    cd "${target_dir}"
    npx "skills@${skills_cli_version}" add "${toolkit_source}" ${skills_agent_flags[@]+"${skills_agent_flags[@]}"}
  )
fi

if [[ "${superpowers_mode}" == install ]]; then
  (
    cd "${target_dir}"
    npx "skills@${skills_cli_version}" add "${superpowers_upstream%.git}/tree/${superpowers_tag}" ${skills_agent_flags[@]+"${skills_agent_flags[@]}"}
  )
  # Record the install only when the project now has its entry; a global-scope
  # choice leaves nothing in the project for rehydrate to restore.
  if python3 "${repo_root}/scripts/lib/onboarding-project.py" --project "${target_dir}" clients |
     python3 -c 'import json,sys; sys.exit(0 if "superpowers" in json.load(sys.stdin)["installed_workflows"] else 1)'; then
    superpowers_record=(--superpowers "${superpowers_upstream%.git}" "${superpowers_tag}" "${superpowers_ref}")
    [[ ${#project_agents[@]} -eq 0 ]] || superpowers_record+=(--agents "${project_agents[@]}")
    "${record_helper[@]}" --project "${target_dir}" write "${superpowers_record[@]}" >/dev/null || exit 1
  else
    echo "Superpowers left no project entry (global scope or cancelled); its installation was not recorded."
  fi
fi

# Decide which files earlier versions wrote can go, now that every record
# write for this run is done.
removals=()
removal_hashes=()
if [[ "${update_mode}" == true ]]; then
  record_state="$("${record_helper[@]}" --project "${target_dir}" read)" || exit 1
  record_flag() { printf '%s' "${record_state}" | python3 -c 'import json,sys; print(str(json.load(sys.stdin)[sys.argv[1]]).lower())' "$1"; }
  governance_active="$(record_flag governance_active)"
  # An installed governance caller reads the record and sensitive-path list.
  for caller in "${observe_caller}" .github/workflows/repo-validation.yml; do
    [[ ! -e "${target_dir}/${caller}" ]] || governance_active=true
  done
  candidates=("${legacy_files[@]}")
  [[ "${governance_active}" == true ]] || candidates+=(.agent/governance/sensitive-paths.txt)
  for destination in "${candidates[@]}"; do
    path="${target_dir}/${destination}"
    inside_project "${destination}" || continue
    [[ -f "${path}" ]] || continue
    # Removing an ignore file that still ignores something would expose those
    # files; only the comment-only Skills file is safe to drop here. Legacy
    # blanket rules go through the reviewed configure-git-ignore migration.
    if [[ "${destination}" == .agents/skills/.gitignore ]] && ! cmp -s "${path}" "${repo_root}/templates/skills.gitignore"; then
      echo "Preserved Skill ignore boundary: ${destination}; review migration with configure-git-ignore.py"
      continue
    fi
    # The runtime ignore file is redundant only once the root .gitignore covers it.
    if [[ "${destination}" == .agent/runtime/.gitignore ]] &&
       ! grep -Eqx '/?\.agent/runtime/?' "${target_dir}/.gitignore" 2>/dev/null; then
      echo "Kept ${destination}: add /.agent/runtime/ to .gitignore first (the wizard proposes it)."
      continue
    fi
    # A preserved AGENTS.md may still point at an old policy file.
    if [[ "${destination}" == .agent/policies/* && -f "${target_dir}/AGENTS.md" ]] &&
       grep -Fq "${destination}" "${target_dir}/AGENTS.md"; then
      kept_legacy_files+=("${destination} (still referenced by AGENTS.md)")
      continue
    fi
    if is_released_version "${destination}" "$(hash_file "${path}")"; then
      removals+=("${destination}")
      removal_hashes+=("$(hash_file "${path}")")
    else
      kept_legacy_files+=("${destination}")
    fi
  done
  if [[ -f "${target_dir}/.agent/bootstrap.yml" && "$(record_flag meaningful)" == false && "${governance_active}" == false ]]; then
    removals+=(.agent/bootstrap.yml)
    removal_hashes+=("$(hash_file "${target_dir}/.agent/bootstrap.yml")")
  fi
fi

if [[ "${update_mode}" == true ]]; then
  if [[ ${#updated_files[@]} -gt 0 ]]; then
    echo "Refreshed bootstrap-managed files:"
    printf '  %s\n' "${updated_files[@]}"
  else
    echo "All bootstrap-managed files are already current."
  fi
  if [[ ${#preserved_files[@]} -gt 0 ]]; then
    echo "Left alone (edited since a released version, so treated as yours):"
    printf '  %s\n' "${preserved_files[@]}"
    if [[ "${AGENT_BOOTSTRAP_EPHEMERAL:-}" == 1 ]]; then
      # shellcheck disable=SC2154  # toolkit_repository comes from toolkit-source.sh
      echo "Compare with the release copy at https://github.com/${toolkit_repository}/tree/${AGENT_BOOTSTRAP_VERSION:-main}"
    else
      echo "Compare with: diff ${target_dir}/<file> ${repo_root}/<template>"
    fi
    echo "Re-run with --force to replace them: $(toolkit_command bootstrap --target "${target_dir}" --update --force)"
  fi
  if [[ ${#kept_legacy_files[@]} -gt 0 ]]; then
    echo "Earlier versions wrote these files and they stay (edited, or still referenced). Merge anything you need into AGENTS.md, then delete them:"
    printf '  %s\n' "${kept_legacy_files[@]}"
  fi
  if [[ -f "${target_dir}/AGENTS.md" ]] && grep -q '\.agent/policies/' "${target_dir}/AGENTS.md"; then
    echo "AGENTS.md still points at .agent/policies/; the policy now lives in .agent/policy.md."
  fi
  # Removing files is a separate decision: ask, and never delete without a terminal.
  if [[ ${#removals[@]} -gt 0 ]]; then
    echo "No longer needed (unedited copies from an earlier version, or a record with nothing left to hold):"
    printf '  %s\n' "${removals[@]}"
    remove_choice=""
    if [[ -t 0 && -t 1 && "${running_under_agent}" == false ]]; then
      read -r -p "Delete these files? [y/N]: " remove_choice
    fi
    case "${remove_choice}" in
      y|Y|yes|YES)
        # Act only on what was shown: stop if anything changed while asking.
        changed=false
        for index in "${!removals[@]}"; do
          destination="${removals[${index}]}"
          if ! inside_project "${destination}" || [[ ! -f "${target_dir}/${destination}" ]] ||
             [[ "$(hash_file "${target_dir}/${destination}")" != "${removal_hashes[${index}]}" ]]; then
            changed=true
          fi
        done
        if [[ "${governance_active}" == false ]]; then
          for caller in "${observe_caller}" .github/workflows/repo-validation.yml; do
            [[ ! -e "${target_dir}/${caller}" ]] || changed=true
          done
          record_state="$("${record_helper[@]}" --project "${target_dir}" read)" || changed=true
          [[ "$(record_flag governance_active)" == false ]] || changed=true
        fi
        if [[ "${changed}" == true ]]; then
          echo "The project changed while waiting for confirmation; nothing was deleted. Run --update again."
        else
          for destination in "${removals[@]}"; do rm -f -- "${target_dir:?}/${destination}"; done
          for directory in .agent/policies .agent/runtime .agent/governance .agents/skills .agents; do
            inside_project "${directory}" && rmdir "${target_dir}/${directory}" 2>/dev/null || true
          done
          echo "Deleted. Nothing was staged or committed."
        fi ;;
      *)
        echo "Left in place. Delete them yourself when ready; nothing depends on them." ;;
    esac
  fi
fi

echo "Initialized Agent project policy in ${target_dir}"
echo "Git asset policy installed; instruction references and ignore rules still require review."
if [[ "${AGENT_BOOTSTRAP_EPHEMERAL:-}" == 1 ]]; then
  echo "Preview: rerun the wizard from the project directory; it shows the reviewed ignore-rule diff before writing."
else
  echo "Preview: python3 ${repo_root}/scripts/configure-git-ignore.py --project \"${target_dir}\""
fi
echo "Policy installation does not verify staging, secret scanning, or first publication."
echo "Selected workflow: ${workflow}"
if [[ "${create_github}" == false ]] && ! git -C "${target_dir}" remote get-url origin >/dev/null 2>&1; then
  echo "No origin remote configured; bootstrap did not create one."
fi
if [[ -z "${BOOTSTRAP_COORDINATED:-}" && "${update_mode}" == false && "${workflow}" == superpowers && "${superpowers_mode}" == skip ]]; then
  echo "Superpowers is active but project installation was skipped by explicit choice."
  echo "Confirm that pinned v6.3.0 is available through another approved scope before using the workflow."
fi
if [[ -z "${BOOTSTRAP_COORDINATED:-}" && "${update_mode}" == false && "${workflow}" == github-workflow && "${repository_skills_mode}" == skip ]]; then
  echo "github-workflow is active but Curated Skills installation was skipped by explicit choice."
  echo "Confirm that github-workflow is available through another approved scope before using it."
fi
case "$( [[ "${update_mode}" == false ]] && printf '%s' "${ai_reviewer_mode}" )" in
  claude)
    echo "AI reviewer: claude. In a Claude Code session for this project, run /install-github-app"
    echo "and choose this repository; Claude then reviews new pull requests." ;;
  codex)
    echo "AI reviewer: codex. In ChatGPT, open Codex settings, connect GitHub, and turn on"
    echo "code review for this repository; comment @codex review on a pull request to request one." ;;
esac
