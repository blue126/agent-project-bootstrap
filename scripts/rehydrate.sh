#!/usr/bin/env bash
set -euo pipefail

# List what a freshly cloned project still needs before agents can use it:
# Skills and workflow packs that were installed but are not tracked in Git.
# It never runs an installer itself; it prints the commands for a human
# terminal. Run this after cloning a project onto a new machine.

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
target_dir="$(pwd)"
# shellcheck disable=SC1091
source "${repo_root}/scripts/lib/toolkit-source.sh"

usage() {
  cat <<'EOF'
Usage: scripts/rehydrate.sh [--target DIR]

Print the restore steps for Skills and workflow packs recorded in the
project's skills-lock.json and optional .agent/bootstrap.yml.

  --target DIR   Project directory (default: current directory)
  -h, --help     Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target)
      [[ $# -ge 2 ]] || { echo "--target requires a directory" >&2; exit 2; }
      target_dir="$2"
      shift 2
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

[[ -d "${target_dir}" ]] || { echo "Target directory does not exist: ${target_dir}" >&2; exit 1; }
target_dir="$(cd "${target_dir}" && pwd)"
if [[ ! -f "${target_dir}/.agent/policy.md" && ! -f "${target_dir}/.agent/policies/git.md" &&
      ! -f "${target_dir}/.agent/bootstrap.yml" ]]; then
  echo "No .agent/policy.md or .agent/bootstrap.yml in ${target_dir}; this project was not bootstrapped" >&2
  exit 1
fi

# All restoration selections come from the same read-only metadata parser.
# Require the matching toolkit distribution; an older fallback could disagree.
for helper in onboarding-project.py merge-bootstrap-config.py bootstrap-record.py; do
  [[ -f "${repo_root}/scripts/lib/${helper}" ]] || {
    echo "Missing shared metadata helper: ${helper}; restore the complete toolkit distribution" >&2
    exit 2
  }
done
restoration="$(python3 -B - "${repo_root}" "${target_dir}" <<'PY'
import json
from pathlib import Path
import subprocess
import sys

repo, target = map(Path, sys.argv[1:])
result = subprocess.run([sys.executable, '-B', str(repo / 'scripts/lib/onboarding-project.py'),
                         '--project', str(target), 'metadata'], stdout=subprocess.PIPE, text=True)
if result.returncode:
    sys.exit(result.returncode)
data = json.loads(result.stdout)
# Emit only validated identifiers/known action tokens, never arbitrary scalar
# contents into the line-oriented shell transport. Unknown values stay on disk.
print(data['workflow'])
print(data['workflow_pack'] if data['workflow_pack'] in ('bmad', 'superpowers', 'github-workflow') else 'none')
for field in ('curated_skills', 'superpowers'):
    print('install' if data[field] == 'install' else 'skip')
print('\n'.join(data['selected']))
PY
)"
agents=()
{
  IFS= read -r workflow
  IFS= read -r workflow_pack
  IFS= read -r curated_skills
  IFS= read -r superpowers
  while IFS= read -r agent; do
    [[ -n "${agent}" ]] || continue
    agents+=("${agent}")
  done
} <<< "${restoration}"
skills_agent_flags=()
if [[ ${#agents[@]} -gt 0 ]]; then
  skills_agent_flags=(--agent "${agents[@]}")
fi

echo "Project: ${target_dir}"
echo "Recorded workflow: ${workflow:-unknown}"

# Never launch an interactive selector in an Agent-owned process. Quote every
# argument for copy/paste into a human terminal, including unusual project paths.
print_command() {
  python3 -B - "${target_dir}" "$@" <<'PY'
import shlex
import sys
print('  cd ' + shlex.quote(sys.argv[1]) + ' && ' + shlex.join(sys.argv[2:]))
PY
}
# Distinct refs recorded in skills-lock.json for Skills from this toolkit's
# GitHub repository, one per line. Local-path entries carry no ref.
# shellcheck disable=SC2154  # toolkit_repository comes from toolkit-source.sh
recorded_toolkit_refs() {
  python3 -B - "${target_dir}/skills-lock.json" "${toolkit_repository}" <<'LOCK'
import json
import re
import sys
from pathlib import Path
path, repository = Path(sys.argv[1]), sys.argv[2].lower()
try:
    data = json.loads(path.read_text())
except (OSError, ValueError):
    raise SystemExit(0)
refs = set()
def walk(node):
    if isinstance(node, dict):
        source = ' '.join(str(node.get(k, '')) for k in ('source', 'sourceUrl')).lower()
        ref = node.get('ref')
        if repository in source and isinstance(ref, str) and re.fullmatch(r'[0-9A-Za-z._-]+', ref):
            refs.add(ref)
        for value in node.values():
            walk(value)
    elif isinstance(node, list):
        for value in node:
            walk(value)
walk(data)
for ref in sorted(refs):
    print(ref)
LOCK
}
pending=false
# skills-lock.json records Curated Skills installed from a release; older
# projects recorded the choice in .agent/bootstrap.yml instead.
if [[ -n "$(recorded_toolkit_refs)" ]]; then
  curated_skills=install
fi
if [[ "${curated_skills}" == install ]]; then
  pending=true
  echo
  echo "Curated Skills restore pending. Run in your own terminal:"
  # Restore the revision the project recorded, not whichever release is
  # running now: skills-lock.json keeps the ref each Curated Skill came from.
  recorded_refs=()
  while IFS= read -r ref; do
    [[ -z "${ref}" ]] || recorded_refs+=("${ref}")
  done < <(recorded_toolkit_refs)
  if [[ ${#recorded_refs[@]} -gt 0 ]]; then
    for ref in "${recorded_refs[@]}"; do
      # shellcheck disable=SC2154
      print_command npx skills@1.5.23 add "https://github.com/${toolkit_repository}/tree/${ref}" ${skills_agent_flags[@]+"${skills_agent_flags[@]}"}
    done
  else
    print_command npx skills@1.5.23 add "$(toolkit_skills_source)" ${skills_agent_flags[@]+"${skills_agent_flags[@]}"}
    if [[ -n "${AGENT_BOOTSTRAP_COMMIT:-}" ]]; then
      echo "  skills-lock.json records no revision for these Skills; this installs ${AGENT_BOOTSTRAP_VERSION:-the running release}, which may differ from the original."
    fi
  fi
fi

if [[ "${superpowers}" == install ]]; then
  pending=true
  echo
  echo "Superpowers workflow-pack restore pending. Run in your own terminal:"
  print_command npx skills@1.5.23 add https://github.com/obra/superpowers/tree/v6.3.0 ${skills_agent_flags[@]+"${skills_agent_flags[@]}"}
elif [[ "${workflow}" == superpowers || "${workflow_pack}" == superpowers ]]; then
  pending=true
  echo "Superpowers availability check pending: its local source/ref was not verified; inspect the selected clients before restoring."
fi
if [[ "${workflow}" == github-workflow && "${curated_skills}" != install ]]; then
  pending=true
  echo "github-workflow availability check pending: confirm its approved installation scope in the selected clients."
fi

if [[ "${workflow}" == bmad || "${workflow_pack}" == bmad || -e "${target_dir}/_bmad" || -L "${target_dir}/_bmad" ]]; then
  pending=true
  echo
  echo "BMAD manual restore pending: use the installbmad Skill to inspect the existing installation,"
  echo "plan the module/tool union and run the pinned installer in your own terminal."
  echo "BMAD files and session loading have not been verified; universal is not a BMAD tool."
fi

echo
if [[ "${pending}" == true ]]; then
  echo "Rehydration pending: complete the manual steps above and verify the selected clients in new sessions."
else
  echo "Rehydration complete."
fi
