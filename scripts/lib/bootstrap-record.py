#!/usr/bin/env python3
"""Read and write a project's optional .agent/bootstrap.yml.

The record exists only when it holds state that cannot be read from the
project's files: an explicitly adopted workflow, the chosen AI PR reviewer, a
verified Superpowers installation, or governance configuration. A bare
initialization writes none. Managed-file hashes are no longer recorded here;
released template hashes live in releases/managed-file-hashes.txt.

This edits bootstrap's small block-mapping format, not general YAML, through
merge-bootstrap-config.py. Unknown entries are preserved verbatim.
"""
import argparse
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import stat
import sys
import tempfile

sys.dont_write_bytecode = True
SOURCE = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("bootstrap_merge", SOURCE / "scripts/lib/merge-bootstrap-config.py")
merger = importlib.util.module_from_spec(spec)
spec.loader.exec_module(merger)

RECORD = ".agent/bootstrap.yml"
SENSITIVE_PATHS = ".agent/governance/sensitive-paths.txt"
SCHEMA = "schema_version: 6\n"
SOURCE_LINE = "source: blue126/agent-project-bootstrap\n"
REVIEWERS = ("none", "claude", "codex")
WORKFLOWS = ("none", "github-workflow", "superpowers", "bmad")
GOVERNANCE_DEFAULTS = [
    ("reviewer", "none"), ("fixer", "none"), ("validation", "pending"),
    ("validation_mode", "review_only"), ("validation_adapter_manifest", "none"),
    ("validation_adapter_sha256", "none"), ("auto_merge", "disabled"),
    ("sensitive_paths", SENSITIVE_PATHS), ("runtime_sha", "none"),
]
# Files earlier versions recorded in managed_files. Their state now comes from
# the released hash history, so the entries are dropped on the next write.
LEGACY_MANAGED = {
    "AGENTS.md", "CLAUDE.md", ".agent/policy.md", ".agent/policies/core.md",
    ".agent/policies/git.md", ".agent/policies/workflow-selection.md",
    ".agent/runtime/.gitignore", ".agents/skills/.gitignore", SENSITIVE_PATHS,
}
KNOWN_TOP = {"schema_version", "source", "workflow_id", "project_agents", "components",
             "superpowers", "governance", "managed_files", "integrations"}


def blocks(lines, indent=0):
    return merger.entries(lines, indent)


def bare(key):
    return key.strip().strip("'\"")


def meaningful_lines(lines):
    return [line for line in lines if line.strip() and not line.lstrip().startswith("#")]


def find(found, key):
    """Look a key up whether or not the file quoted it."""
    for name, block in found.items():
        if bare(name) == key:
            return name, block
    return None, None


def get(lines, *path, indent=0):
    _, found = blocks(lines, indent)
    _, block = find(found, path[0])
    if block is None or len(path) == 1:
        return block
    return get(block[1:], *path[1:], indent=indent + 2)


def inline(block):
    return re.split(r"\s+#", block[0].split(":", 1)[1], maxsplit=1)[0].strip()


def value(lines, *path):
    block = get(lines, *path)
    if not block:
        return None
    return inline(block).strip("'\"") or None


def drop(lines, *path, indent=0):
    prefix, found = blocks(lines, indent)
    key, block = find(found, path[0])
    if key is None:
        return lines
    if len(path) == 1:
        del found[key]
    else:
        inner = drop(block[1:], *path[1:], indent=indent + 2)
        if meaningful_lines(inner):
            found[key] = block[:1] + inner
        else:
            del found[key]
    return prefix + [line for entry in found.values() for line in entry]


def check_supported(lines):
    """Refuse flow-style mappings we cannot merge without losing their contents."""
    _, top = blocks(lines)
    for name, block in top.items():
        if bare(name) != "project_agents" and inline(block)[:1] in ("{", "["):
            raise ValueError(f"Unsupported inline value for {bare(name)} in .agent/bootstrap.yml; edit it into block form first")


def prune(lines):
    """Drop entries this version no longer owns and convert renamed ones."""
    check_supported(lines)
    if value(lines, "components", "claude_auto_review") == "selected" and not get(lines, "components", "ai_reviewer"):
        lines = merger.merge(lines, ["components:\n", "  ai_reviewer: claude\n"])
    retired = [("components", "claude_auto_review"), ("components", "workflow_pack"),
               ("integrations", "understand_anything")]
    # A checkout-installed Curated Skills choice has no lock entry; keep it for rehydrate.
    if value(lines, "components", "curated_skills") != "install":
        retired.append(("components", "curated_skills"))
    for path in retired:
        lines = drop(lines, *path)
    managed = get(lines, "managed_files")
    if managed is not None:
        _, entries = blocks(managed[1:], 2)
        for name in entries:
            if bare(name) in LEGACY_MANAGED:
                lines = drop(lines, "managed_files", bare(name))
    return lines


# Entries that carry no information when they hold these values.
DISPOSABLE = {
    "components": {"ai_reviewer": {"none"}, "governance_observe": {"skip"}, "curated_skills": {"skip"},
                   "workflow_pack": None, "claude_auto_review": {"skipped"}},
    "superpowers": {"installation": {"skip"}, "upstream": None, "tag": None, "ref": None},
    "governance": {key: {default} for key, default in GOVERNANCE_DEFAULTS},
}


def governance_active(lines):
    if value(lines, "components", "governance_observe") == "install":
        return True
    if value(lines, "components", "repo_validation") == "install":
        return True
    if get(lines, "managed_files") and meaningful_lines(get(lines, "managed_files")[1:]):
        return True
    for key, default in GOVERNANCE_DEFAULTS:
        current = value(lines, "governance", key)
        if key != "sensitive_paths" and current is not None and current != default:
            return True
    governance = get(lines, "governance")
    return governance is not None and any(
        bare(key).startswith("repo_validation") for key in blocks(governance[1:], 2)[1])


def meaningful(lines):
    """Whether the record holds anything a project's files cannot tell us.

    Only entries known to be disposable defaults count as empty; anything else,
    including keys a user or a later version added, keeps the record."""
    _, top = blocks(lines)
    for name, block in top.items():
        key = bare(name)
        if key in ("schema_version", "source", "project_agents"):
            continue
        if key == "workflow_id":
            if (value(lines, "workflow_id") or "none") != "none":
                return True
            continue
        if key == "managed_files":
            if meaningful_lines(block[1:]):
                return True
            continue
        if key == "integrations":
            if meaningful_lines(drop(block[1:], "understand_anything", indent=2)):
                return True
            continue
        allowed = DISPOSABLE.get(key)
        if allowed is None:
            return True
        for child_name, child_block in blocks(block[1:], 2)[1].items():
            child = bare(child_name)
            if child not in allowed:
                return True
            values = allowed[child]
            if values is not None and inline(child_block).strip("'\"") not in values:
                return True
    return False


def safe(project, relative):
    """Refuse a path any component of which is a symbolic link."""
    path = project
    for part in Path(relative).parts:
        path = path / part
        if path.is_symlink():
            raise ValueError(f"Refusing symbolic-link path: {relative}")
    return path


def read(project):
    path = safe(project, RECORD)
    if not path.exists():
        return [], False
    if not path.is_file():
        raise ValueError("Bootstrap record must be a regular file")
    return path.read_text().splitlines(keepends=True), True


def write(project, lines):
    path = safe(project, RECORD)
    path.parent.mkdir(parents=True, exist_ok=True)
    mode = stat.S_IMODE(path.stat().st_mode) if path.exists() else 0o644
    with tempfile.NamedTemporaryFile("w", prefix=".bootstrap-", dir=path.parent, delete=False) as stream:
        os.fchmod(stream.fileno(), mode)
        stream.write("".join(lines))
        temporary = stream.name
    os.replace(temporary, path)


def header(lines):
    """Lead with the current schema and source, whatever came before."""
    return merger.merge(lines, [SCHEMA, SOURCE_LINE])


def summary(project):
    lines, exists = read(project)
    reviewer = value(lines, "components", "ai_reviewer")
    if reviewer is None and value(lines, "components", "claude_auto_review") == "selected":
        reviewer = "claude"
    managed = {}
    block = get(lines, "managed_files")
    if block is not None:
        for name, entry in blocks(block[1:], 2)[1].items():
            managed[bare(name)] = inline(entry).strip("'\"")
    agents = []
    block = get(lines, "project_agents")
    if block is not None:
        try:
            agents = json.JSONDecoder().raw_decode(inline(block))[0]
        except ValueError:
            agents = []
    return {
        "exists": exists,
        "workflow": value(lines, "workflow_id") or "none",
        "ai_reviewer": reviewer or "none",
        "superpowers": value(lines, "superpowers", "installation") or "skip",
        "curated_skills": value(lines, "components", "curated_skills") or "skip",
        "project_agents": agents if isinstance(agents, list) else [],
        "governance_observe": value(lines, "components", "governance_observe") or "skip",
        "governance": {key: value(lines, "governance", key) or default for key, default in GOVERNANCE_DEFAULTS},
        # Judge legacy records by what this version would keep of them.
        "governance_active": governance_active(prune(lines)) if exists else False,
        "managed_files": managed,
        "meaningful": meaningful(prune(lines)) if exists else False,
    }


def command_write(project, args):
    lines, exists = read(project)
    lines = prune(lines)
    desired = []
    if args.workflow:
        desired.append(f"workflow_id: {args.workflow}\n")
    if args.agents:
        desired.append(f"project_agents: {json.dumps(args.agents)}\n")
    components = []
    if args.ai_reviewer:
        components.append(f"  ai_reviewer: {args.ai_reviewer}\n")
    if args.governance_observe:
        components.append("  governance_observe: install\n")
    if components:
        desired += ["components:\n", *components]
    if args.superpowers:
        upstream, tag, ref = args.superpowers
        desired += ["superpowers:\n", "  installation: install\n",
                    f"  upstream: {upstream}\n", f"  tag: {tag}\n", f"  ref: {ref}\n"]
    if args.governance_observe:
        lines = governance_defaults(lines)
        desired += ["governance:\n", f"  runtime_sha: {args.governance_observe}\n"]
    merged = header(merger.merge(lines, desired))
    if meaningful(merged):
        write(project, merged)
        return {"status": "written"}
    if exists:
        write(project, merged)
        return {"status": "obsolete"}
    return {"status": "absent"}


def governance_defaults(lines):
    defaults = [SCHEMA, SOURCE_LINE, "governance:\n"]
    defaults += [f"  {key}: {default}\n" for key, default in GOVERNANCE_DEFAULTS]
    defaults += ["components:\n", "  governance_observe: skip\n", "managed_files:\n"]
    # Existing values win; only missing keys come from the defaults.
    return merger.merge(defaults, lines)


def command_ensure_governance(project):
    lines, _ = read(project)
    write(project, header(governance_defaults(prune(lines))))
    policy = safe(project, SENSITIVE_PATHS)
    if not policy.exists():
        policy.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(SOURCE / "templates/sensitive-paths.txt", policy)
    return {"status": "written"}


def command_set_managed(project, relative, digest):
    """Record the hash of a governance file bootstrap wrote, such as a CI caller."""
    lines, exists = read(project)
    if not exists:
        raise ValueError("Governance record must exist before recording managed files")
    if get(lines, "managed_files") is None:
        lines = lines + ["managed_files:\n"]
    write(project, merger.merge(lines, ["managed_files:\n", f"  {relative}: {digest}\n"]))
    return {"status": "written"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", required=True)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("read")
    commands.add_parser("ensure-governance")
    managed_command = commands.add_parser("set-managed")
    managed_command.add_argument("path")
    managed_command.add_argument("sha256")
    write_command = commands.add_parser("write")
    write_command.add_argument("--workflow", choices=WORKFLOWS)
    write_command.add_argument("--ai-reviewer", choices=REVIEWERS)
    write_command.add_argument("--agents", nargs="+")
    write_command.add_argument("--superpowers", nargs=3, metavar=("UPSTREAM", "TAG", "REF"))
    write_command.add_argument("--governance-observe", metavar="RUNTIME_SHA")
    args = parser.parse_args()
    try:
        project = Path(args.project).resolve()
        if not project.is_dir():
            raise ValueError("Project must be an existing directory")
        if args.command == "read":
            result = summary(project)
        elif args.command == "ensure-governance":
            result = command_ensure_governance(project)
        elif args.command == "set-managed":
            if not re.fullmatch(r"[A-Za-z0-9._/-]+", args.path) or ".." in args.path.split("/"):
                raise ValueError("Managed path must be a safe relative path")
            if not re.fullmatch(r"[0-9a-f]{64}", args.sha256):
                raise ValueError("Managed hash must be a SHA-256 hex digest")
            result = command_set_managed(project, args.path, args.sha256)
        else:
            result = command_write(project, args)
        print(json.dumps(result))
    except (OSError, ValueError) as error:
        print(f"bootstrap-record: {error}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
