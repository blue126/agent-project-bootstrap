# shellcheck shell=bash disable=SC2154
# How this toolkit refers to itself in anything that outlives the current run.
#
# A release run (install.sh) executes from a temporary directory that is
# deleted on exit, so nothing written to the project or printed for later use
# may point at ${repo_root}. install.sh exports AGENT_BOOTSTRAP_VERSION and
# AGENT_BOOTSTRAP_COMMIT for releases and AGENT_BOOTSTRAP_EPHEMERAL=1 for every
# temporary run. A plain checkout sets none of them and keeps local paths.
# Requires ${repo_root}.

toolkit_repository="blue126/agent-project-bootstrap"

# Source for `npx skills add`. The Skills CLI records it in skills-lock.json.
# Releases use the exact commit install.sh was built from: the Skills CLI
# clones a 40-character SHA directly, so neither a same-named branch nor a
# moved tag can substitute different content, and the lock records that SHA.
toolkit_skills_source() {
  if [[ -n "${AGENT_BOOTSTRAP_COMMIT:-}" ]]; then
    printf 'https://github.com/%s/tree/%s\n' "${toolkit_repository}" "${AGENT_BOOTSTRAP_COMMIT}"
  else
    printf '%s\n' "${repo_root}"
  fi
}

# A release run must carry a full commit SHA before any Skills install; a
# local checkout installs from itself and needs nothing.
verify_toolkit_skills_ref() {
  [[ -n "${AGENT_BOOTSTRAP_VERSION:-}${AGENT_BOOTSTRAP_COMMIT:-}" ]] || return 0
  if [[ ! "${AGENT_BOOTSTRAP_COMMIT:-}" =~ ^[0-9a-f]{40}$ ]]; then
    echo "Release ${AGENT_BOOTSTRAP_VERSION:-unknown} has no valid commit pin ('${AGENT_BOOTSTRAP_COMMIT:-}'); refusing to install its Skills" >&2
    return 1
  fi
}

# URL of the launcher a user re-runs later.
toolkit_install_url() {
  if [[ -n "${AGENT_BOOTSTRAP_VERSION:-}" ]]; then
    printf 'https://github.com/%s/releases/download/%s/install.sh\n' "${toolkit_repository}" "${AGENT_BOOTSTRAP_VERSION}"
  else
    printf 'https://github.com/%s/releases/latest/download/install.sh\n' "${toolkit_repository}"
  fi
}

# Print a shell command that re-runs a toolkit script with the given arguments.
# Usage: toolkit_command SCRIPT [ARG...]   (SCRIPT is a name under scripts/, without .sh)
toolkit_command() {
  local script="$1"
  shift
  local -a parts=()
  if [[ "${AGENT_BOOTSTRAP_EPHEMERAL:-}" == 1 ]]; then
    if [[ "${script}" != bootstrap ]]; then
      parts=(--script "${script}")
    fi
    parts+=("$@")
    if [[ ${#parts[@]} -eq 0 ]]; then
      printf 'curl -fsSL %s | bash\n' "$(toolkit_install_url)"
    else
      printf 'curl -fsSL %s | bash -s --' "$(toolkit_install_url)"
      printf ' %q' "${parts[@]}"
      printf '\n'
    fi
  else
    printf '%q' "${repo_root}/scripts/${script}.sh"
    [[ $# -eq 0 ]] || printf ' %q' "$@"
    printf '\n'
  fi
}
