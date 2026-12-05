#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_root="$(mktemp -d)"
trap 'rm -rf "${test_root}"' EXIT

# --update replaces a managed file only while it matches a version listed in
# releases/managed-file-hashes.txt, so it can tell "the template moved on" from
# "the user edited this" without recording hashes in the project.
templates="${test_root}/templates"
cp -R "${repo_root}" "${templates}"
rm -rf "${templates}/.git"
hashes="${templates}/releases/managed-file-hashes.txt"

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}
# Pretend the file at $2 (project path $1) shipped in an earlier release.
released() { printf '%s\t%s\n' "$1" "$(sha256 "$2")" >> "${hashes}"; }
update() { "${templates}/scripts/bootstrap.sh" --target "$1" --update "${@:2}" </dev/null; }
# Answer the deletion prompt from a real terminal.
update_answering() {
  python3 - "${templates}/scripts/bootstrap.sh" "$1" "$2" "${3:-}" <<'PY'
import os, pty, sys
script, target, answer, mutate = sys.argv[1:]
pid, fd = pty.fork()
if pid == 0:
    # A user's terminal, not an Agent process: drop Agent markers for this child.
    markers = ("AI_AGENT", "CLAUDECODE", "CLAUDE_CODE", "CODEX_SANDBOX", "CODEX_CI", "CODEX_THREAD_ID",
               "CURSOR_TRACE_ID", "CURSOR_AGENT", "GEMINI_CLI", "OPENCODE_CLIENT", "REPL_ID")
    env = {k: v for k, v in os.environ.items() if k not in markers}
    os.execvpe("bash", ["bash", script, "--target", target, "--update"], env)
output = b""
answered = False
while True:
    try:
        chunk = os.read(fd, 4096)
    except OSError:
        break
    if not chunk:
        break
    output += chunk
    if not answered and b"Delete these files? [y/N]" in output:
        if mutate:  # Simulate an edit made while the prompt is open.
            with open(os.path.join(target, mutate), "a") as stream:
                stream.write("edited meanwhile\n")
        os.write(fd, (answer + "\n").encode())
        answered = True
_, status = os.waitpid(pid, 0)
sys.stdout.write(output.decode(errors="replace"))
sys.exit(os.waitstatus_to_exitcode(status))
PY
}

target="${test_root}/project"
"${templates}/scripts/bootstrap.sh" --target "${target}" --workflow github-workflow \
  --skip-skills --ai-reviewer none >/dev/null
if grep -q 'managed_files' "${target}/.agent/bootstrap.yml"; then
  echo "bootstrap recorded managed-file hashes in the project" >&2
  exit 1
fi

# 1) Nothing changed anywhere.
output="$(update "${target}")"
grep -q 'already current' <<<"${output}"

# 2) A new release changes the policy and the project copy is untouched: refresh it.
echo "- Added upstream." >> "${templates}/policies/policy.md"
output="$(update "${target}")"
grep -q 'Refreshed bootstrap-managed files' <<<"${output}"
grep -q 'Added upstream' "${target}/.agent/policy.md"
released .agent/policy.md "${templates}/policies/policy.md"

# 3) The user edited the file: keep their version and say so, every time.
echo "- Local project rule." >> "${target}/.agent/policy.md"
echo "- Added upstream too." >> "${templates}/policies/policy.md"
for _ in 1 2; do
  output="$(update "${target}")"
  grep -q 'Left alone' <<<"${output}"
  grep -q 'Local project rule' "${target}/.agent/policy.md"
  if grep -q 'Added upstream too' "${target}/.agent/policy.md"; then
    echo "update unexpectedly overwrote a user-edited file" >&2
    exit 1
  fi
done

# 4) --force replaces user edits, but only when asked.
update "${target}" --force >/dev/null
grep -q 'Added upstream too' "${target}/.agent/policy.md"
if grep -q 'Local project rule' "${target}/.agent/policy.md"; then
  echo "--force did not replace the user-edited file" >&2
  exit 1
fi

# 5) Recorded choices and governance state survive updates.
python3 "${templates}/scripts/lib/bootstrap-record.py" --project "${target}" ensure-governance >/dev/null
sed -i.bak \
  -e 's/^  reviewer: none$/  reviewer: claude/' \
  -e 's/^  validation: pending$/  validation: configured/' \
  -e 's/^  validation_mode: review_only$/  validation_mode: shadow/' \
  "${target}/.agent/bootstrap.yml"
rm -f "${target}/.agent/bootstrap.yml.bak"
update "${target}" >/dev/null
grep -q '^workflow_id: github-workflow$' "${target}/.agent/bootstrap.yml"
grep -q '^  reviewer: claude$' "${target}/.agent/bootstrap.yml"
grep -q '^  validation: configured$' "${target}/.agent/bootstrap.yml"
grep -q '^  validation_mode: shadow$' "${target}/.agent/bootstrap.yml"
test -f "${target}/.agent/governance/sensitive-paths.txt"

# 6) An update keeps choices; changing them is onboarding's job.
for flags in "--ai-reviewer claude" "--select-claude-auto-review" "--workflow none"; do
  # shellcheck disable=SC2086
  if update "${target}" ${flags} >/dev/null 2>&1; then
    echo "--update unexpectedly accepted ${flags}" >&2
    exit 1
  fi
done
if update "${test_root}/never-bootstrapped" >/dev/null 2>&1; then
  echo "--update unexpectedly accepted a project that was never bootstrapped" >&2
  exit 1
fi
if "${templates}/scripts/bootstrap.sh" --target "${target}" --force >/dev/null 2>&1; then
  echo "--force unexpectedly accepted without --update" >&2
  exit 1
fi

# 7) A project in the earlier layout migrates. Build it from files this test
#    declares "released", the way an older toolkit version left them.
legacy_layout() {
  local project="$1"
  mkdir -p "${project}/.agent/policies" "${project}/.agent/runtime" "${project}/.agents/skills" \
    "${project}/.agent/governance"
  printf 'Read .agent/policies/core.md and .agent/policies/git.md\n' > "${project}/AGENTS.md"
  printf 'Read AGENTS.md\n' > "${project}/CLAUDE.md"
  for name in core git workflow-selection; do
    printf 'Old %s policy\n' "${name}" > "${project}/.agent/policies/${name}.md"
  done
  printf '*\n!.gitignore\n' > "${project}/.agent/runtime/.gitignore"
  cp "${templates}/templates/skills.gitignore" "${project}/.agents/skills/.gitignore"
  cp "${templates}/templates/sensitive-paths.txt" "${project}/.agent/governance/sensitive-paths.txt"
  cat > "${project}/.agent/bootstrap.yml" <<'EOF'
schema_version: 5
source: blue126/agent-project-bootstrap
workflow_id: none
governance:
  reviewer: none
  fixer: none
  validation: pending
  validation_mode: review_only
  validation_adapter_manifest: none
  validation_adapter_sha256: none
  auto_merge: disabled
  sensitive_paths: .agent/governance/sensitive-paths.txt
  runtime_sha: none
components:
  curated_skills: skip
  workflow_pack: none
  governance_observe: skip
  claude_auto_review: skipped
integrations:
  understand_anything:
    installation: skip
managed_files:
  AGENTS.md: AGENTS_HASH
project_agents: ["claude-code"]
EOF
  sed -i.bak "s/AGENTS_HASH/$(sha256 "${project}/AGENTS.md")/" "${project}/.agent/bootstrap.yml"
  rm -f "${project}/.agent/bootstrap.yml.bak"
  for relative in AGENTS.md CLAUDE.md .agent/policies/core.md .agent/policies/git.md \
      .agent/policies/workflow-selection.md .agent/runtime/.gitignore; do
    released "${relative}" "${project}/${relative}"
  done
}

migrated="${test_root}/migrated"
legacy_layout "${migrated}"
# The root ignore rule that makes the nested runtime ignore file redundant.
printf '/.agent/runtime/\n' > "${migrated}/.gitignore"
printf 'My own addition\n' >> "${migrated}/.agent/policies/core.md"
before="$(cd "${migrated}" && find . -type f | LC_ALL=C sort)"
output="$(update "${migrated}")"
# Unedited managed files are replaced; the new policy file is created.
cmp "${templates}/templates/AGENTS.md" "${migrated}/AGENTS.md"
cmp "${templates}/policies/policy.md" "${migrated}/.agent/policy.md"
grep -q 'they stay (edited, or still referenced)' <<<"${output}"
grep -q '.agent/policies/core.md' <<<"${output}"
# Without a terminal nothing is deleted; the leftovers are listed.
grep -q 'No longer needed' <<<"${output}"
grep -q 'Left in place' <<<"${output}"
for relative in .agent/policies/git.md .agent/policies/workflow-selection.md .agent/runtime/.gitignore \
    .agents/skills/.gitignore .agent/governance/sensitive-paths.txt .agent/bootstrap.yml; do
  grep -q "  ${relative}$" <<<"${output}" || { echo "not offered: ${relative}" >&2; exit 1; }
  test -f "${migrated}/${relative}"
done
if grep -q '  .agent/policies/core.md$' <<<"$(sed -n '/No longer needed/,$p' <<<"${output}")"; then
  echo "an edited legacy file was offered for deletion" >&2
  exit 1
fi
[[ "$(cd "${migrated}" && find . -type f | LC_ALL=C sort)" == "$(printf '%s\n./.agent/policy.md' "${before}" | LC_ALL=C sort)" ]]
# The record was rewritten without hashes or retired fields.
for retired in managed_files understand_anything curated_skills claude_auto_review; do
  if grep -q "${retired}" "${migrated}/.agent/bootstrap.yml"; then
    echo "record still holds ${retired}" >&2
    exit 1
  fi
done

# Confirming in a terminal deletes exactly the offered files.
output="$(update_answering "${migrated}" y)"
grep -q 'Deleted. Nothing was staged or committed.' <<<"${output}"
expected="$(printf '%s\n' .agent/policies/core.md .agent/policy.md .gitignore AGENTS.md CLAUDE.md)"
[[ "$(cd "${migrated}" && find . -type f | sed 's|^\./||' | LC_ALL=C sort)" == "${expected}" ]] || {
  echo "unexpected files after deletion:" >&2
  (cd "${migrated}" && find . -type f) >&2
  exit 1
}
test ! -e "${migrated}/.agents"
test ! -e "${migrated}/.agent/runtime"

# Declining in a terminal keeps everything.
declined="${test_root}/declined"
legacy_layout "${declined}"
update_answering "${declined}" n | grep -q 'Left in place'
test -f "${declined}/.agent/policies/git.md"

# 8) While governance is on, its files and the record stay.
governed="${test_root}/governed"
legacy_layout "${governed}"
sed -i.bak 's/^  validation: pending$/  validation: configured/' "${governed}/.agent/bootstrap.yml"
rm -f "${governed}/.agent/bootstrap.yml.bak"
output="$(update "${governed}")"
if grep -Eq '  \.agent/(governance/sensitive-paths\.txt|bootstrap\.yml)$' <<<"${output}"; then
  echo "governance files were offered for deletion while governance is on" >&2
  exit 1
fi

# 9) A selected Claude Auto Review carries over as the AI reviewer.
selected="${test_root}/selected"
legacy_layout "${selected}"
sed -i.bak 's/^  claude_auto_review: skipped$/  claude_auto_review: selected/' "${selected}/.agent/bootstrap.yml"
rm -f "${selected}/.agent/bootstrap.yml.bak"
output="$(update "${selected}")"
grep -q '^  ai_reviewer: claude$' "${selected}/.agent/bootstrap.yml"
if grep -q '/install-github-app' <<<"${output}"; then
  echo "--update unexpectedly repeated reviewer setup guidance" >&2
  exit 1
fi

# 10) An edited AGENTS.md that still points at the old policy paths is kept,
#     and the user is told to update the reference.
pointing="${test_root}/pointing"
legacy_layout "${pointing}"
printf 'Project rule\n' >> "${pointing}/AGENTS.md"
output="$(update "${pointing}")"
grep -q 'AGENTS.md still points at .agent/policies/' <<<"${output}"
grep -q 'Project rule' "${pointing}/AGENTS.md"
# The policies the preserved AGENTS.md names are not offered for deletion.
grep -q '.agent/policies/core.md (still referenced by AGENTS.md)' <<<"${output}"
grep -q '.agent/policies/git.md (still referenced by AGENTS.md)' <<<"${output}"
grep -q '  .agent/policies/workflow-selection.md$' <<<"$(sed -n '/No longer needed/,$p' <<<"${output}")"
# Without a root rule the nested runtime ignore file stays.
grep -q 'Kept .agent/runtime/.gitignore' <<<"${output}"

# 11) A blanket Skills ignore still ignores files, so it is never offered for
#     deletion; that boundary change goes through the reviewed migration.
blanket="${test_root}/blanket"
legacy_layout "${blanket}"
printf '*\n!.gitignore\n' > "${blanket}/.agents/skills/.gitignore"
released .agents/skills/.gitignore "${blanket}/.agents/skills/.gitignore"
output="$(update "${blanket}" --force)"
grep -q 'Preserved Skill ignore boundary' <<<"${output}"
[[ "$(cat "${blanket}/.agents/skills/.gitignore")" == "$(printf '*\n!.gitignore')" ]]

# 12) A policy directory linked outside the project is never read or deleted.
linked="${test_root}/linked"
legacy_layout "${linked}"
shared="${test_root}/shared-policies"
mv "${linked}/.agent/policies" "${shared}"
ln -s "${shared}" "${linked}/.agent/policies"
output="$(update_answering "${linked}" y)"
if grep -q '  .agent/policies/' <<<"$(sed -n '/No longer needed/,$p' <<<"${output}")"; then
  echo "a policy behind a symbolic link was offered for deletion" >&2
  exit 1
fi
test -f "${shared}/git.md"

# 13) Edits made while the prompt is open cancel the deletion.
racing="${test_root}/racing"
legacy_layout "${racing}"
output="$(update_answering "${racing}" y .agent/policies/git.md)"
grep -q 'nothing was deleted' <<<"${output}"
test -f "${racing}/.agent/policies/workflow-selection.md"

# 14) The project's own recorded baseline wins over the release list: a file
#     changed to some other released version after the recorded one is an edit.
baseline="${test_root}/baseline"
legacy_layout "${baseline}"
printf 'A different released AGENTS.md\n' > "${baseline}/AGENTS.md"
released AGENTS.md "${baseline}/AGENTS.md"
output="$(update "${baseline}")"
grep -q 'Left alone' <<<"${output}"
grep -q 'A different released AGENTS.md' "${baseline}/AGENTS.md"

# 15) A governance caller installed by hand keeps its inputs.
caller="${test_root}/caller"
legacy_layout "${caller}"
mkdir -p "${caller}/.github/workflows"
cp "${templates}/templates/github/governance-observe.yml" "${caller}/.github/workflows/agent-governance-observe.yml"
output="$(update "${caller}")"
if grep -Eq '  \.agent/(governance/sensitive-paths\.txt|bootstrap\.yml)$' <<<"${output}"; then
  echo "governance inputs were offered for deletion while a caller is installed" >&2
  exit 1
fi

# 16) A checkout-installed Curated Skills choice survives migration for rehydrate.
curated="${test_root}/curated"
legacy_layout "${curated}"
sed -i.bak 's/^  curated_skills: skip$/  curated_skills: install/' "${curated}/.agent/bootstrap.yml"
rm -f "${curated}/.agent/bootstrap.yml.bak"
output="$(update "${curated}")"
grep -q '^  curated_skills: install$' "${curated}/.agent/bootstrap.yml"
if grep -q '  .agent/bootstrap.yml$' <<<"${output}"; then
  echo "a record holding a Curated Skills install was offered for deletion" >&2
  exit 1
fi

# 17) Recorded clients decide CLAUDE.md on an argument-free update.
recorded="${test_root}/recorded-clients"
legacy_layout "${recorded}"
rm "${recorded}/CLAUDE.md"
update "${recorded}" >/dev/null
test -f "${recorded}/CLAUDE.md"

# 18) Records the helper cannot merge safely are refused, and keys it does not
#     know keep the record.
odd="${test_root}/odd"
legacy_layout "${odd}"
printf 'components: {ai_reviewer: codex}\n' > "${odd}/.agent/bootstrap.yml"
if update "${odd}" >/dev/null 2>&1; then
  echo "an inline components mapping was rewritten" >&2
  exit 1
fi
grep -q '^components: {ai_reviewer: codex}$' "${odd}/.agent/bootstrap.yml"
custom="${test_root}/custom"
legacy_layout "${custom}"
python3 - "${custom}/.agent/bootstrap.yml" <<'PY'
import sys
from pathlib import Path
path = Path(sys.argv[1])
path.write_text(path.read_text().replace("  governance_observe: skip\n", "  governance_observe: skip\n  custom_provider: local\n"))
PY
output="$(update "${custom}")"
grep -q '^  custom_provider: local$' "${custom}/.agent/bootstrap.yml"
if grep -q '  .agent/bootstrap.yml$' <<<"${output}"; then
  echo "a record with an unknown key was offered for deletion" >&2
  exit 1
fi

echo "bootstrap update tests passed"
