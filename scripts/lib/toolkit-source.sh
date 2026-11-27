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
toolkit_skills_source() {
  if [[ -n "${AGENT_BOOTSTRAP_VERSION:-}" ]]; then
    printf 'https://github.com/%s/tree/%s\n' "${toolkit_repository}" "${AGENT_BOOTSTRAP_VERSION}"
  else
    printf '%s\n' "${repo_root}"
  fi
}

# Confirm the release tag still resolves to the commit install.sh was built
# from before handing the tag to the Skills CLI. No-op for a local checkout.
verify_toolkit_skills_ref() {
  [[ -n "${AGENT_BOOTSTRAP_VERSION:-}" ]] || return 0
  if [[ -z "${AGENT_BOOTSTRAP_COMMIT:-}" ]]; then
    echo "AGENT_BOOTSTRAP_COMMIT is not set; cannot verify ${AGENT_BOOTSTRAP_VERSION}" >&2
    return 1
  fi
  local refs resolved
  refs="$(git ls-remote "https://github.com/${toolkit_repository}.git" \
    "refs/tags/${AGENT_BOOTSTRAP_VERSION}" "refs/tags/${AGENT_BOOTSTRAP_VERSION}^{}")" || refs=""
  resolved="$(printf '%s\n' "${refs}" | awk '/\^\{\}$/ { print $1; exit }')"
  [[ -n "${resolved}" ]] || resolved="$(printf '%s\n' "${refs}" | awk 'NR == 1 { print $1 }')"
  if [[ "${resolved}" != "${AGENT_BOOTSTRAP_COMMIT}" ]]; then
    echo "${toolkit_repository} ${AGENT_BOOTSTRAP_VERSION} resolved to '${resolved:-missing}', expected ${AGENT_BOOTSTRAP_COMMIT}" >&2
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
