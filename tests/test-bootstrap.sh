#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_root="$(mktemp -d)"
trap 'rm -rf "${test_root}"' EXIT

files_in() {
  (cd "$1" && find . -path ./.git -prune -o \( -type f -o -type l \) -print | sed 's|^\./||' | LC_ALL=C sort)
}

# A bare initialization writes exactly the policy files, and nothing else.
bare_target="${test_root}/bare"
"${repo_root}/scripts/bootstrap.sh" --target "${bare_target}" --agent claude-code --workflow none --skip-skills
[[ "$(files_in "${bare_target}")" == "$(printf '%s\n' .agent/policy.md AGENTS.md CLAUDE.md)" ]] || {
  echo "bare init wrote unexpected files:" >&2
  files_in "${bare_target}" >&2
  exit 1
}
codex_target="${test_root}/codex-only"
"${repo_root}/scripts/bootstrap.sh" --target "${codex_target}" --agent codex --workflow none --skip-skills >/dev/null
[[ "$(files_in "${codex_target}")" == "$(printf '%s\n' .agent/policy.md AGENTS.md)" ]]

empty_target="${test_root}/empty"
"${repo_root}/scripts/bootstrap.sh" --target "${empty_target}" --workflow github-workflow --skip-skills --ai-reviewer none --init-git

test -f "${empty_target}/AGENTS.md"
test -f "${empty_target}/CLAUDE.md"
# The installed entry point must resolve to the complete lifecycle policy.
cmp "${repo_root}/policies/policy.md" "${empty_target}/.agent/policy.md"
grep -Fq '[Task worktree lifecycle](.agent/policy.md#task-worktree-lifecycle)' "${empty_target}/AGENTS.md"
grep -Fxq '## Task worktree lifecycle' "${empty_target}/.agent/policy.md"
grep -Fxq '## Workflow selection' "${empty_target}/.agent/policy.md"
# An adopted workflow is recorded; nothing else was chosen, so nothing else is.
[[ "$(cat "${empty_target}/.agent/bootstrap.yml")" == "$(printf '%s\n' 'schema_version: 6' \
  'source: blue126/agent-project-bootstrap' 'workflow_id: github-workflow' 'components:' '  ai_reviewer: none')" ]] || {
  echo "unexpected record:" >&2
  cat "${empty_target}/.agent/bootstrap.yml" >&2
  exit 1
}
for absent in .agent/governance .agent/policies .agent/runtime .agents .github; do
  test ! -e "${empty_target}/${absent}"
done
git -C "${empty_target}" rev-parse --git-dir >/dev/null
if git -C "${empty_target}" remote get-url origin >/dev/null 2>&1; then
  echo "bootstrap unexpectedly created origin" >&2
  exit 1
fi

mock_bin="${test_root}/mock-bin"
mkdir -p "${mock_bin}"
cat > "${mock_bin}/gh" <<'EOF'
#!/usr/bin/env bash
echo "bootstrap unexpectedly invoked gh" >&2
exit 99
EOF
chmod +x "${mock_bin}/gh"

for reviewer in claude codex; do
  reviewer_target="${test_root}/reviewer-${reviewer}"
  reviewer_output="$(PATH="${mock_bin}:${PATH}" "${repo_root}/scripts/bootstrap.sh" \
    --target "${reviewer_target}" --workflow github-workflow --skip-skills --ai-reviewer "${reviewer}")"
  grep -q "^  ai_reviewer: ${reviewer}$" "${reviewer_target}/.agent/bootstrap.yml"
  grep -q "AI reviewer: ${reviewer}" <<<"${reviewer_output}"
  test ! -e "${reviewer_target}/.github/workflows"
  if git -C "${reviewer_target}" remote get-url origin >/dev/null 2>&1; then
    echo "AI reviewer selection unexpectedly created origin" >&2
    exit 1
  fi
done
grep -q '/install-github-app' <<<"$(PATH="${mock_bin}:${PATH}" "${repo_root}/scripts/bootstrap.sh" \
  --target "${test_root}/reviewer-claude-again" --workflow github-workflow --skip-skills --ai-reviewer claude)"
grep -q '@codex review' <<<"$(PATH="${mock_bin}:${PATH}" "${repo_root}/scripts/bootstrap.sh" \
  --target "${test_root}/reviewer-codex-again" --workflow github-workflow --skip-skills --ai-reviewer codex)"

# The older Claude-only flags still work and map onto the reviewer choice.
legacy_target="${test_root}/legacy-select"
"${repo_root}/scripts/bootstrap.sh" --target "${legacy_target}" --workflow github-workflow --skip-skills \
  --select-claude-auto-review >/dev/null
grep -q '^  ai_reviewer: claude$' "${legacy_target}/.agent/bootstrap.yml"

if "${repo_root}/scripts/bootstrap.sh" --target "${test_root}/removed-ua" --workflow none --skip-skills \
  --install-understand-anything >/dev/null 2>&1; then
  echo "bootstrap unexpectedly accepted the removed Understand Anything installer" >&2
  exit 1
fi

if "${repo_root}/scripts/bootstrap.sh" \
  --target "${test_root}/conflicting-reviewer" \
  --workflow github-workflow \
  --skip-skills \
  --ai-reviewer claude \
  --ai-reviewer codex >/dev/null 2>&1; then
  echo "bootstrap unexpectedly accepted conflicting AI reviewer choices" >&2
  exit 1
fi

if "${repo_root}/scripts/bootstrap.sh" --target "${test_root}/bad-reviewer" --workflow github-workflow \
  --skip-skills --ai-reviewer copilot >/dev/null 2>&1; then
  echo "bootstrap unexpectedly accepted an unknown AI reviewer" >&2
  exit 1
fi

if "${repo_root}/scripts/bootstrap.sh" \
  --target "${test_root}/missing-reviewer" \
  --workflow github-workflow \
  --skip-skills </dev/null >/dev/null 2>&1; then
  echo "non-interactive github-workflow bootstrap unexpectedly chose an AI reviewer" >&2
  exit 1
fi

if AI_AGENT=codex "${repo_root}/scripts/bootstrap.sh" \
  --target "${test_root}/agent-missing-reviewer" \
  --workflow github-workflow \
  --skip-skills >/dev/null 2>&1; then
  echo "Agent bootstrap unexpectedly chose an AI reviewer" >&2
  exit 1
fi

for workflow in none superpowers; do
  if "${repo_root}/scripts/bootstrap.sh" \
    --target "${test_root}/inapplicable-${workflow}" \
    --workflow "${workflow}" \
    --skip-skills \
    --skip-superpowers \
    --ai-reviewer claude >/dev/null 2>&1; then
    echo "${workflow} unexpectedly accepted an AI reviewer selection" >&2
    exit 1
  fi
done

if overwrite_output="$("${repo_root}/scripts/bootstrap.sh" --target "${empty_target}" --workflow none --skip-skills 2>&1)"; then
  echo "bootstrap unexpectedly overwrote existing files" >&2
  exit 1
fi
grep -q 'Run again with --update' <<<"${overwrite_output}"

if "${repo_root}/scripts/bootstrap.sh" --target "${test_root}/conflicting-skills" --workflow none --install-skills --skip-skills >/dev/null 2>&1; then
  echo "bootstrap unexpectedly accepted conflicting Skills choices" >&2
  exit 1
fi

if "${repo_root}/scripts/bootstrap.sh" --target "${test_root}/conflicting-superpowers" --workflow none --skip-skills --install-superpowers --skip-superpowers >/dev/null 2>&1; then
  echo "bootstrap unexpectedly accepted conflicting Superpowers choices" >&2
  exit 1
fi

if "${repo_root}/scripts/bootstrap.sh" --target "${test_root}/invalid" --workflow both --skip-skills >/dev/null 2>&1; then
  echo "bootstrap unexpectedly accepted an invalid workflow" >&2
  exit 1
fi

if "${repo_root}/scripts/bootstrap.sh" --target "${test_root}/missing-workflow" --skip-skills --skip-superpowers </dev/null >/dev/null 2>&1; then
  echo "non-interactive bootstrap unexpectedly chose a workflow" >&2
  exit 1
fi

if "${repo_root}/scripts/bootstrap.sh" --target "${test_root}/missing-skills" --workflow none --skip-superpowers </dev/null >/dev/null 2>&1; then
  echo "non-interactive bootstrap unexpectedly chose a Skills mode" >&2
  exit 1
fi

if "${repo_root}/scripts/bootstrap.sh" --target "${test_root}/missing-superpowers" --workflow superpowers --skip-skills </dev/null >/dev/null 2>&1; then
  echo "non-interactive bootstrap unexpectedly chose a Superpowers mode" >&2
  exit 1
fi

if "${repo_root}/scripts/bootstrap.sh" --target "${test_root}/noninteractive-install" --workflow none --install-skills --skip-superpowers </dev/null >/dev/null 2>&1; then
  echo "non-interactive bootstrap unexpectedly launched the interactive Skills installer" >&2
  exit 1
fi

if "${repo_root}/scripts/bootstrap.sh" --target "${test_root}/noninteractive-superpowers" --workflow none --skip-skills --install-superpowers </dev/null >/dev/null 2>&1; then
  echo "non-interactive bootstrap unexpectedly launched the interactive Superpowers installer" >&2
  exit 1
fi

if agent_install_output="$(AI_AGENT=codex "${repo_root}/scripts/bootstrap.sh" --target "${test_root}/agent-install" --workflow none --install-skills --skip-superpowers 2>&1)"; then
  echo "Agent environment unexpectedly launched interactive Skill installation" >&2
  exit 1
fi
grep -q 'must be run by the user in a regular terminal' <<<"${agent_install_output}"

if agent_prompt_output="$(CODEX_THREAD_ID=test-thread "${repo_root}/scripts/bootstrap.sh" --target "${test_root}/agent-prompt" 2>&1)"; then
  echo "Agent environment unexpectedly hosted bootstrap selectors" >&2
  exit 1
fi
grep -q 'cannot host the interactive bootstrap selectors' <<<"${agent_prompt_output}"

if "${repo_root}/scripts/bootstrap.sh" --target "${test_root}/missing-repo" --workflow none --skip-skills --configure-github >/dev/null 2>&1; then
  echo "GitHub configuration unexpectedly accepted a missing repository" >&2
  exit 1
fi

if "${repo_root}/scripts/bootstrap.sh" --target "${test_root}/unused-repo" --workflow none --skip-skills --github-repo acme/project >/dev/null 2>&1; then
  echo "GitHub repository unexpectedly accepted without explicit configuration" >&2
  exit 1
fi

if "${repo_root}/scripts/bootstrap.sh" --target "${test_root}/missing-visibility" --workflow none --skip-skills --create-github --github-repo acme/project >/dev/null 2>&1; then
  echo "GitHub repository creation unexpectedly accepted missing visibility" >&2
  exit 1
fi

if "${repo_root}/scripts/bootstrap.sh" --target "${test_root}/unused-visibility" --workflow none --skip-skills --github-visibility private >/dev/null 2>&1; then
  echo "GitHub visibility unexpectedly accepted without repository creation" >&2
  exit 1
fi

echo "bootstrap tests passed"
