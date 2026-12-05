#!/usr/bin/env bash
set -euo pipefail

# Offline tests for the curl | bash launcher and the release build. A mock
# curl serves locally built assets; nothing touches the network.

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/test-install.XXXXXX")"
trap 'rm -rf "${work}"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

# Strip Agent markers so bootstrap's explicit flag path behaves as for a user.
clean_env=(env -u AI_AGENT -u CLAUDECODE -u CLAUDE_CODE -u CODEX_SANDBOX -u CODEX_CI -u CODEX_THREAD_ID
  -u CURSOR_TRACE_ID -u CURSOR_AGENT -u GEMINI_CLI -u OPENCODE_CLIENT -u REPL_ID)

leftovers() { find "$1" -maxdepth 1 -name 'agent-project-bootstrap.*' | wc -l | tr -d ' '; }

# 1. The committed copy is unreleased and refuses to download anything.
unset BOOTSTRAP_INTEGRATION_TESTING AGENT_BOOTSTRAP_SOURCE
status=0
output="$(bash "${repo_root}/install.sh" 2>&1 </dev/null)" || status=$?
[[ "${status}" -eq 2 ]] || fail "unreleased install.sh exited ${status}"
[[ "${output}" == *"unreleased copy"* ]] || fail "unreleased message missing: ${output}"

# 2. Build release assets from a throwaway clone with a test tag.
clone="${work}/clone"
git clone -q --no-local "${repo_root}" "${clone}"
# Include uncommitted work so the test exercises the current tree.
(cd "${repo_root}" && git ls-files -co --exclude-standard -z) | (cd "${repo_root}" && xargs -0 tar -cf -) | tar -xf - -C "${clone}"
git -C "${clone}" add -A
git -C "${clone}" -c user.name=test -c user.email=test@example.invalid commit -qm 'release candidate' --allow-empty
git -C "${clone}" tag v9.9.9
dist="${work}/dist"
"${clone}/scripts/build-release.sh" v9.9.9 "${dist}" >/dev/null
built="${dist}/install.sh"
archive="${dist}/agent-project-bootstrap-v9.9.9.tar.gz"
[[ -f "${archive}" && -x "${built}" ]] || fail "release assets missing"
grep -q '__AGENT_BOOTSTRAP_' "${built}" && fail "placeholders left in built install.sh"
grep -q 'local version="v9.9.9"' "${built}" || fail "version not substituted"
commit="$(git -C "${clone}" rev-parse "v9.9.9^{commit}")"
grep -q "local commit=\"${commit}\"" "${built}" || fail "commit not substituted"
if command -v sha256sum >/dev/null 2>&1; then sha="$(sha256sum "${archive}" | cut -d' ' -f1)"
else sha="$(shasum -a 256 "${archive}" | cut -d' ' -f1)"; fi
grep -q "local tarball_sha256=\"${sha}\"" "${built}" || fail "checksum not substituted"
status=0
"${clone}/scripts/build-release.sh" not-a-tag "${work}/bad" >/dev/null 2>&1 || status=$?
[[ "${status}" -eq 2 ]] || fail "invalid tag accepted"

# Mock curl: serve the archive for the pinned release URL only.
bin="${work}/bin"
mkdir -p "${bin}"
cat >"${bin}/curl" <<EOF
#!/usr/bin/env bash
set -eu
out=""; url=""
while [[ \$# -gt 0 ]]; do
  case "\$1" in
    -o) out="\$2"; shift 2 ;;
    -*) shift ;;
    *) url="\$1"; shift ;;
  esac
done
[[ "\${url}" == https://github.com/blue126/agent-project-bootstrap/releases/download/v9.9.9/agent-project-bootstrap-v9.9.9.tar.gz ]] || { echo "unexpected curl \${url}" >&2; exit 93; }
cp "\${MOCK_ARCHIVE}" "\${out}"
EOF
chmod +x "${bin}/curl"

# 3. curl | bash with explicit choices: stdin is the script pipe.
project="${work}/project"
mkdir "${project}"
git -C "${project}" init -q
tmp="${work}/tmp"
mkdir "${tmp}"
(cd "${project}" && cat "${built}" | "${clean_env[@]}" PATH="${bin}:${PATH}" TMPDIR="${tmp}" MOCK_ARCHIVE="${archive}" \
  bash -s -- --agent claude-code --workflow none --skip-skills --skip-understand-anything --skip-superpowers) \
  >"${work}/run.log" 2>&1 || { cat "${work}/run.log" >&2; fail "launcher run failed"; }
[[ -f "${project}/AGENTS.md" && -f "${project}/CLAUDE.md" ]] || fail "project files not written"
[[ "$(leftovers "${tmp}")" -eq 0 ]] || fail "temporary toolkit directory left behind"
[[ -z "$(git -C "${project}" remote)" ]] || fail "launcher invented a remote"
if grep -R -q "${tmp}/agent-project-bootstrap." "${project}" --exclude-dir=.git; then
  fail "project references the temporary toolkit directory"
fi
grep -q 'No origin remote configured' "${work}/run.log" || fail "summary missing"
grep -q "${tmp}/agent-project-bootstrap." "${work}/run.log" && fail "output points at the temporary directory"

# 4. A tampered archive is rejected and still cleaned up.
printf 'tampered' >>"${work}/tampered.tar.gz"
cat "${archive}" "${work}/tampered.tar.gz" >"${work}/bad.tar.gz"
status=0
(cd "${project}" && "${clean_env[@]}" PATH="${bin}:${PATH}" TMPDIR="${tmp}" MOCK_ARCHIVE="${work}/bad.tar.gz" \
  bash "${built}" --update </dev/null) >"${work}/bad.log" 2>&1 || status=$?
[[ "${status}" -ne 0 ]] || fail "tampered archive accepted"
grep -q 'checksum mismatch' "${work}/bad.log" || fail "checksum message missing"
[[ "$(leftovers "${tmp}")" -eq 0 ]] || fail "temporary directory left after checksum failure"

# 5. --script runs another user-facing script; names are validated.
(cd "${project}" && "${clean_env[@]}" PATH="${bin}:${PATH}" TMPDIR="${tmp}" MOCK_ARCHIVE="${archive}" \
  bash "${built}" --script rehydrate --help </dev/null) | grep -q 'Usage: scripts/rehydrate.sh' \
  || fail "--script rehydrate did not run"
for name in ../evil link-skills build-release; do
  status=0
  (cd "${project}" && "${clean_env[@]}" PATH="${bin}:${PATH}" TMPDIR="${tmp}" MOCK_ARCHIVE="${archive}" \
    bash "${built}" --script "${name}" </dev/null) >/dev/null 2>&1 || status=$?
  [[ "${status}" -eq 2 ]] || fail "--script accepted ${name}"
done
[[ "$(leftovers "${tmp}")" -eq 0 ]] || fail "temporary directory left after --script"

# A published launcher ignores the offline-test source override and still
# downloads and verifies its pinned archive.
(cd "${project}" && "${clean_env[@]}" PATH="${bin}:${PATH}" TMPDIR="${tmp}" MOCK_ARCHIVE="${archive}" \
  BOOTSTRAP_INTEGRATION_TESTING=1 AGENT_BOOTSTRAP_SOURCE="${work}/does-not-exist" \
  bash "${built}" --script rehydrate --help </dev/null) | grep -q 'Usage: scripts/rehydrate.sh' \
  || fail "published launcher honoured the test source override"

# 6. Self-references outside a checkout point at the release, never at repo_root.
check_source() {
  # shellcheck disable=SC2016
  "${clean_env[@]}" "$@" bash -c '
    repo_root=/tmp/agent-project-bootstrap.deleted
    source "'"${repo_root}"'/scripts/lib/toolkit-source.sh"
    toolkit_skills_source
    toolkit_command bootstrap --update
    toolkit_command rehydrate
    toolkit_command bootstrap'
}
released="$(check_source AGENT_BOOTSTRAP_VERSION=v9.9.9 AGENT_BOOTSTRAP_COMMIT=eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee AGENT_BOOTSTRAP_EPHEMERAL=1)"
expected="https://github.com/blue126/agent-project-bootstrap/tree/eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/download/v9.9.9/install.sh | bash -s -- --update
curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/download/v9.9.9/install.sh | bash -s -- --script rehydrate
curl -fsSL https://github.com/blue126/agent-project-bootstrap/releases/download/v9.9.9/install.sh | bash"
[[ "${released}" == "${expected}" ]] || fail "release self-references: ${released}"
# A release without a full commit pin must not reach the Skills installer.
for pin in "" v9.9.9 "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"; do
  if "${clean_env[@]}" AGENT_BOOTSTRAP_VERSION=v9.9.9 AGENT_BOOTSTRAP_COMMIT="${pin}" bash -c '
      repo_root=/nonexistent
      source "'"${repo_root}"'/scripts/lib/toolkit-source.sh"
      verify_toolkit_skills_ref' 2>/dev/null; then
    fail "verify_toolkit_skills_ref accepted commit pin '${pin}'"
  fi
done
checkout="$(check_source)"
[[ "${checkout}" == "/tmp/agent-project-bootstrap.deleted"* ]] || fail "checkout should use its own path: ${checkout}"

echo "install launcher tests passed"
