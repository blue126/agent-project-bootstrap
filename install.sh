#!/usr/bin/env bash
# One-shot launcher for agent-project-bootstrap. Run it from your project:
#
#   curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh | bash
#
# It downloads the pinned release into a temporary directory, verifies its
# SHA-256, runs the bootstrap wizard against the current directory, and removes
# the temporary directory on exit. Nothing is kept outside your project.
#
# The release workflow (scripts/build-release.sh) substitutes the placeholders
# below. This unreleased copy refuses to download anything.
#
# The whole body lives in main(), invoked on the last line, so bash has read
# the complete script before any child process can consume the piped stdin.

set -euo pipefail

main() {
  local repository="blue126/agent-project-bootstrap"
  local version="__AGENT_BOOTSTRAP_VERSION__"
  local commit="__AGENT_BOOTSTRAP_COMMIT__"
  local tarball_sha256="__AGENT_BOOTSTRAP_TARBALL_SHA256__"
  local source_override=""

  # `--script NAME [ARG...]` runs another user-facing toolkit script instead of
  # the wizard. Only scripts that leave nothing pointing into the temporary
  # directory are allowed; link-skills, for example, would create dangling links.
  local entry="bootstrap"
  if [[ "${1:-}" == --script ]]; then
    case "${2:-}" in
      rehydrate|configure-git-ignore|create-github|configure-github|configure-validation|\
      check-governance-readiness|set-governance-safe-mode|install-repo-validation-caller)
        entry="$2"; shift 2 ;;
      *)
        echo "--script supports: rehydrate, configure-git-ignore, create-github, configure-github," >&2
        echo "  configure-validation, check-governance-readiness, set-governance-safe-mode," >&2
        echo "  install-repo-validation-caller" >&2
        exit 2 ;;
    esac
  fi

  if [[ "${version}" == __* ]]; then
    # Only the unreleased template accepts a local source, for offline tests.
    # A published launcher always downloads and verifies its pinned archive.
    if [[ "${BOOTSTRAP_INTEGRATION_TESTING:-}" == 1 && -n "${AGENT_BOOTSTRAP_SOURCE:-}" ]]; then
      source_override="${AGENT_BOOTSTRAP_SOURCE}"
    else
      echo "This install.sh is an unreleased copy. Use the release URL:" >&2
      echo "  curl -fsSL https://github.com/${repository}/releases/latest/download/install.sh | bash" >&2
      exit 2
    fi
  fi

  local tool
  for tool in tar mktemp git; do
    command -v "${tool}" >/dev/null 2>&1 || { echo "${tool} is required" >&2; exit 1; }
  done

  # Several scripts require TMPDIR, which Linux often leaves unset.
  export TMPDIR="${TMPDIR:-/tmp}"
  work_dir="$(mktemp -d "${TMPDIR%/}/agent-project-bootstrap.XXXXXX")"
  trap 'rm -rf "${work_dir}"' EXIT
  # Ctrl-C and a closed terminal reach the wizard too, so the launcher exits
  # and cleans up with it. A SIGTERM sent to the launcher alone is handled only
  # after the foreground wizard exits: running the wizard in the background to
  # forward it would make the wizard ignore Ctrl-C in a non-interactive shell.
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM
  mkdir "${work_dir}/toolkit"

  if [[ -n "${source_override}" && -d "${source_override}" ]]; then
    cp -R "${source_override}/." "${work_dir}/toolkit/"
  else
    local archive="${work_dir}/toolkit.tar.gz"
    if [[ -n "${source_override}" ]]; then
      cp "${source_override}" "${archive}"
    else
      command -v curl >/dev/null 2>&1 || { echo "curl is required" >&2; exit 1; }
      curl -fsSL --retry 2 -o "${archive}" \
        "https://github.com/${repository}/releases/download/${version}/agent-project-bootstrap-${version}.tar.gz"
      local actual
      if command -v sha256sum >/dev/null 2>&1; then
        actual="$(sha256sum "${archive}" | cut -d' ' -f1)"
      else
        actual="$(shasum -a 256 "${archive}" | cut -d' ' -f1)"
      fi
      if [[ "${actual}" != "${tarball_sha256}" ]]; then
        echo "Release archive checksum mismatch: expected ${tarball_sha256}, got ${actual}" >&2
        exit 1
      fi
    fi
    tar -xzf "${archive}" -C "${work_dir}/toolkit" --strip-components=1
  fi

  local -a entry_command=()
  if [[ -x "${work_dir}/toolkit/scripts/${entry}.sh" ]]; then
    entry_command=("${work_dir}/toolkit/scripts/${entry}.sh")
  elif [[ "${entry}" != bootstrap && -f "${work_dir}/toolkit/scripts/${entry}.py" ]]; then
    entry_command=(python3 "${work_dir}/toolkit/scripts/${entry}.py")
  else
    echo "Release archive does not contain scripts/${entry}.sh" >&2
    exit 1
  fi

  # Offline tests may preset these to simulate a release; a published
  # launcher always exports its own baked values.
  if [[ -z "${source_override}" ]]; then
    export AGENT_BOOTSTRAP_VERSION="${version}"
    export AGENT_BOOTSTRAP_COMMIT="${commit}"
  fi
  export AGENT_BOOTSTRAP_EPHEMERAL=1

  # Under `curl | bash` stdin is the script pipe. The wizard and the native
  # installers need the user's terminal, so hand them /dev/tty when it can be
  # opened; otherwise keep stdin so non-interactive flag runs still work.
  local status=0
  if { : </dev/tty; } 2>/dev/null; then
    "${entry_command[@]}" "$@" </dev/tty || status=$?
  elif [[ -t 0 ]]; then
    "${entry_command[@]}" "$@" || status=$?
  else
    "${entry_command[@]}" "$@" </dev/null || status=$?
  fi
  return "${status}"
}

main "$@"
