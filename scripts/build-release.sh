#!/usr/bin/env bash
set -euo pipefail

# Build the release assets for an existing tag:
#   <out>/agent-project-bootstrap-<tag>.tar.gz   git archive of the tag
#   <out>/install.sh                             launcher pinned to that archive
# The release workflow uploads both. Run from a clean checkout.

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

usage() {
  echo "Usage: scripts/build-release.sh TAG OUTPUT_DIR" >&2
}

[[ $# -eq 2 ]] || { usage; exit 2; }
tag="$1"
out_dir="$2"

[[ "${tag}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
  echo "Release tags must look like vMAJOR.MINOR.PATCH, got '${tag}'" >&2
  exit 2
}
commit="$(git -C "${repo_root}" rev-parse --verify "refs/tags/${tag}^{commit}")" || {
  echo "Tag ${tag} does not exist in ${repo_root}" >&2
  exit 1
}

mkdir -p "${out_dir}"
# git -C resolves relative paths against the toolkit, so pin the caller's meaning.
out_dir="$(cd "${out_dir}" && pwd)"
archive="${out_dir}/agent-project-bootstrap-${tag}.tar.gz"
git -C "${repo_root}" archive --format=tar.gz --prefix="agent-project-bootstrap-${tag}/" -o "${archive}" "${commit}"

if command -v sha256sum >/dev/null 2>&1; then
  sha="$(sha256sum "${archive}" | cut -d' ' -f1)"
else
  sha="$(shasum -a 256 "${archive}" | cut -d' ' -f1)"
fi

# Build the launcher from the tagged copy, not the working tree.
git -C "${repo_root}" show "${commit}:install.sh" \
  | sed \
      -e "s/__AGENT_BOOTSTRAP_VERSION__/${tag}/" \
      -e "s/__AGENT_BOOTSTRAP_COMMIT__/${commit}/" \
      -e "s/__AGENT_BOOTSTRAP_TARBALL_SHA256__/${sha}/" \
  > "${out_dir}/install.sh"
chmod 0755 "${out_dir}/install.sh"

if grep -q '__AGENT_BOOTSTRAP_' "${out_dir}/install.sh"; then
  echo "Placeholder substitution failed in ${out_dir}/install.sh" >&2
  exit 1
fi
printf '%s  %s\n' "${sha}" "$(basename "${archive}")"
