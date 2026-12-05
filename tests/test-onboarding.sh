#!/usr/bin/env bash
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 -B - "${repo_root}" <<'PY'
import fcntl
import json
import os
from pathlib import Path
import pty
import re
import select
import shlex
import shutil
import subprocess
import sys
import tempfile
import termios
import time
import unittest

root = Path(sys.argv.pop())
script = root / 'scripts/bootstrap.sh'
MARKERS = ('AI_AGENT', 'CODEX_SANDBOX', 'CODEX_CI', 'CODEX_THREAD_ID', 'CURSOR_TRACE_ID',
           'CURSOR_AGENT', 'CURSOR_EXTENSION_HOST_ROLE', 'GEMINI_CLI', 'ANTIGRAVITY_AGENT',
           'AUGMENT_AGENT', 'OPENCODE_CLIENT', 'CLAUDECODE', 'CLAUDE_CODE', 'REPL_ID',
           'COPILOT_MODEL', 'COPILOT_ALLOW_ALL', 'COPILOT_GITHUB_TOKEN')


class LocalWizardTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(dir=os.environ['TMPDIR'])
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name).resolve()
        self.target = self.base / 'project with spaces'
        self.bin = self.base / 'bin'
        self.bin.mkdir()
        self.env = {k: v for k, v in os.environ.items() if k not in MARKERS and not k.startswith('GIT_')}
        self.env.update(PATH=f'{self.bin}{os.pathsep}{os.environ["PATH"]}', TMPDIR=str(self.base),
                        HOME=str(self.base), XDG_CONFIG_HOME=str(self.base / 'config'), TERM='dumb',
                        MOCK_CALLS=str(self.base / 'calls.jsonl'), MOCK_TARGET=str(self.target))
        self.mock('gh', 'printf "unexpected remote call\\n" >> "$MOCK_TARGET/remote-calls"; exit 92\n')
        self.real_git = shutil.which('git', path=os.environ['PATH'])
        (self.bin / 'npx').write_text('''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
assert all(os.isatty(fd) for fd in (0,1,2))
args = sys.argv[1:]
with open(os.environ['MOCK_CALLS'], 'a') as out:
    out.write(json.dumps({'argv': args, 'cwd': os.getcwd(), 'tty': True}) + '\\n')
if os.environ.get('MOCK_CANCEL'): raise SystemExit(0)
if os.environ.get('MOCK_FAIL'): raise SystemExit(7)
clients = args[args.index('--agent') + 1:] if '--agent' in args else []
skill = args[args.index('--skill') + 1] if '--skill' in args else 'example'
if any('obra/superpowers/tree/v6.3.0' in arg for arg in args): skill = 'using-superpowers'
for client in clients:
    directory = Path('.claude/skills' if client == 'claude-code' else '.agents/skills') / skill
    directory.mkdir(parents=True, exist_ok=True)
    (directory / 'SKILL.md').write_text(chr(10).join(('---', 'name: ' + skill, '---', 'Fixture instructions', '')))
''')
        (self.bin / 'npx').chmod(0o755)

    def mock(self, name, body):
        path = self.bin / name
        path.write_text('#!/usr/bin/env bash\nset -eu\n' + body)
        path.chmod(0o755)

    def mock_superpowers_pin(self):
        self.mock('git', f'''\nif [[ "$1" == ls-remote ]]; then
  printf '%s\\t%s\\n' b36e0829c6d0140e93cfef2ca599b1b07d4a7797 'refs/tags/v6.3.0^{{}}'
  exit 0
fi
exec {shlex.quote(self.real_git)} "$@"
''')

    def tty(self, answers, expected=0, extra=(), cwd=None, argv=None):
        master, slave = pty.openpty()
        invocation = ['bash', str(script), '--target', str(self.target), *extra] if argv is None else argv
        # Make the PTY the controlling terminal, as in a real terminal session,
        # so /dev/tty works for the curl | bash launcher.
        process = subprocess.Popen(invocation, cwd=cwd,
                                   stdin=slave, stdout=slave, stderr=slave, env=self.env,
                                   start_new_session=True,
                                   preexec_fn=lambda: fcntl.ioctl(0, termios.TIOCSCTTY, 0))
        os.close(slave)
        transcript, cursor = b'', 0
        deadline = time.monotonic() + 45
        try:
            for prompt, answer in answers:
                wanted = prompt.encode()
                while wanted not in transcript[cursor:]:
                    if time.monotonic() > deadline or process.poll() is not None:
                        self.fail(f'Missing prompt: {prompt}\n{transcript.decode(errors="replace")}')
                    if select.select([master], [], [], .1)[0]:
                        try: transcript += os.read(master, 65536)
                        except OSError: self.fail(transcript.decode(errors='replace'))
                cursor = transcript.index(wanted, cursor) + len(wanted)
                os.write(master, (answer + '\n').encode())
            while process.poll() is None and time.monotonic() < deadline:
                if select.select([master], [], [], .1)[0]:
                    try: transcript += os.read(master, 65536)
                    except OSError: break
            process.wait(timeout=5)
            while select.select([master], [], [], 0)[0]:
                try:
                    data = os.read(master, 65536)
                    if not data: break
                    transcript += data
                except OSError: break
        finally:
            if process.poll() is None:
                process.kill(); process.wait()
            os.close(master)
        text = transcript.decode(errors='replace')
        self.assertEqual(process.returncode, expected, text)
        return text

    def answers(self, clients='claude-code', workflow='none', skills='n', policy='y', git='y', ignore='y', collaboration='n', known=False):
        result = [('开始接入', 'y'), ('选择项目 Agent 客户端', clients)]
        if known:
            result.append(('已有工作流：', 'keep'))
        else:
            result.append(('选择工作方式', workflow))
        if workflow != 'none': result.append(('进入所选工作流安装器', 'y'))
        result += [('进入技能选择', skills), ('建立或更新上述项目基础配置', policy)]
        if policy == 'y':
            if ignore is not None: result.append(('应用以上忽略规则与政策引用差异', ignore))
            if not (self.target / '.git').exists(): result.append(('初始化本地 Git', git))
        result.append(('继续可选 GitHub', collaboration))
        return result

    def calls(self):
        path = self.base / 'calls.jsonl'
        return [json.loads(x) for x in path.read_text().splitlines()] if path.exists() else []

    def readme_toolkit_fixture(self, readme_name='README.md'):
        # Simulate the published release offline: a mock curl serves this
        # checkout's install.sh, which runs a copied candidate distribution.
        # This regression never fetches packages or runs native installers.
        source = Path(os.environ.get('BOOTSTRAP_JOURNEY_SOURCE', str(root))).resolve()
        translations = {
            'README.md': ('## Quick start: initialize a project', '## Only want to install Skills?',
                          ('target defaults to the current working directory',
                           'You do not clone or keep the toolkit', 'already exists')),
            'README.zh-CN.md': ('## 快速开始：初始化项目', '## 只想安装 Skills？',
                                ('默认目标就是当前工作目录', '不需要 clone 或保留工具仓库', '已存在')),
        }
        start_heading, skills_heading, explanations = translations[readme_name]
        readme = (source / readme_name).read_text()
        english = (source / 'README.md').read_text()
        chinese = (source / 'README.zh-CN.md').read_text()
        self.assertIn('[简体中文](README.zh-CN.md)', english)
        self.assertIn('[English](README.md)', chinese)
        self.assertEqual(re.findall(r'```bash\n(.*?)\n```', english, re.S),
                         re.findall(r'```bash\n(.*?)\n```', chinese, re.S))
        self.assertLess(readme.index(start_heading), readme.index(skills_heading))
        quickstart = readme.split(start_heading + '\n', 1)[1].split('\n## ', 1)[0]
        commands = re.findall(r'```bash\n(.*?)\n```', quickstart, re.S)
        install_url = 'https://github.com/blue126/agent-project-bootstrap/releases/latest/download/install.sh'
        self.assertEqual(commands, [
            'mkdir "$HOME/my-agent-project"', 'cd "$HOME/my-agent-project"',
            'cd "/path/to/your/project"', f'curl -fsSL {install_url} | bash'])
        for explanation in explanations:
            self.assertIn(explanation, quickstart)
        self.toolkit = self.base / 'release'
        self.toolkit.mkdir()
        for directory in ('scripts', 'templates', 'policies', 'skills', 'integrations', 'releases'):
            shutil.copytree(source / directory, self.toolkit / directory,
                            ignore=shutil.ignore_patterns('__pycache__', '.venv', 'node_modules'))
        for name in ('README.md', 'README.zh-CN.md', 'bootstrap-manifest.yml', 'install.sh'):
            shutil.copy2(source / name, self.toolkit / name)
        self.mock('curl', f'''
[[ "${{@: -1}}" == {shlex.quote(install_url)} ]] || {{ echo "unexpected curl: $*" >&2; exit 93; }}
cat {shlex.quote(str(self.toolkit / 'install.sh'))}
''')
        # Simulate a published release: the unreleased template keeps these
        # preset values when it runs from a local source.
        self.release_commit = 'a' * 40
        self.env.update(BOOTSTRAP_INTEGRATION_TESTING='1', AGENT_BOOTSTRAP_SOURCE=str(self.toolkit),
                        AGENT_BOOTSTRAP_VERSION='v9.9.9', AGENT_BOOTSTRAP_COMMIT=self.release_commit)
        launch = ['bash', '-c', commands[-1]]
        self.assertNotIn('--target', commands[-1])
        return commands, launch

    def assert_no_launcher_leftovers(self):
        self.assertEqual(sorted(p.name for p in self.base.glob('agent-project-bootstrap.*')), [])
        leaked = str(self.base / 'agent-project-bootstrap.')
        for path in self.target.rglob('*'):
            if path.is_symlink():
                self.assertNotIn(leaked, os.readlink(path))
            elif path.is_file() and '.git' not in path.parts:
                self.assertNotIn(leaked.encode(), path.read_bytes(), str(path))

    def readme_newcomer_journey(self, readme_name):
        commands, launch = self.readme_toolkit_fixture(readme_name)
        # Run the README's actual mkdir/cd/start semantics against an isolated HOME.
        mkdir_argv = [arg.replace('$HOME', self.env['HOME']) for arg in shlex.split(commands[0])]
        subprocess.run(mkdir_argv, env=self.env, check=True)
        self.target = Path(shlex.split(commands[1])[1].replace('$HOME', self.env['HOME']))
        self.env['MOCK_TARGET'] = str(self.target)
        toolkit_before = {str(p.relative_to(self.toolkit)): p.read_bytes()
                          for p in self.toolkit.rglob('*') if p.is_file()}
        text = self.tty(self.answers(workflow='github-workflow', skills='y'), cwd=self.target, argv=launch)
        self.assertIn(str(self.target), text)
        self.assertLess(text.index(str(self.target)), text.index('开始接入'))
        self.assertIn('本地配置就绪，待客户端加载确认', text)
        self.assertIn('本次在本地完成', text)
        self.assertEqual([c['cwd'] for c in self.calls()], [str(self.target), str(self.target)])
        release_source = f'https://github.com/blue126/agent-project-bootstrap/tree/{self.release_commit}'
        self.assertEqual([c['argv'][:3] for c in self.calls()],
                         [['skills@1.5.23', 'add', release_source]] * 2)
        self.assertTrue((self.target / '.claude/skills/github-workflow/SKILL.md').is_file())
        self.assertTrue((self.target / '.claude/skills/example/SKILL.md').is_file())
        self.assertTrue((self.target / '.git').is_dir())
        self.assertFalse((self.target / 'remote-calls').exists())
        self.assertEqual(subprocess.check_output(['git', '-C', str(self.target), 'remote']), b'')
        self.assertEqual(subprocess.check_output(['git', '-C', str(self.target), 'ls-files']), b'')
        self.assertFalse((self.toolkit / '.agent').exists())
        self.assert_no_launcher_leftovers()
        self.assertEqual(toolkit_before, {str(p.relative_to(self.toolkit)): p.read_bytes()
                                         for p in self.toolkit.rglob('*') if p.is_file()})

    def readme_existing_project_journey(self, readme_name):
        _, launch = self.readme_toolkit_fixture(readme_name)
        self.target.mkdir()
        subprocess.run(['git', 'init', '-q', str(self.target)], check=True)
        subprocess.run(['git', '-C', str(self.target), 'remote', 'add', 'origin',
                        'https://github.com/acme/existing.git'], check=True)
        original = self.target / 'user-work.txt'
        original.write_text('Keep my staged work.\n')
        subprocess.run(['git', '-C', str(self.target), 'add', '--', 'user-work.txt'], check=True)
        index_before = (self.target / '.git/index').read_bytes()
        self.tty(self.answers(), cwd=self.target, argv=launch)
        self.assertEqual(original.read_text(), 'Keep my staged work.\n')
        self.assertEqual((self.target / '.git/index').read_bytes(), index_before)
        self.assertEqual(subprocess.check_output(['git', '-C', str(self.target), 'remote', 'get-url', 'origin']).strip(),
                         b'https://github.com/acme/existing.git')
        self.assertFalse((self.target / 'remote-calls').exists())
        self.assertFalse((self.toolkit / '.agent').exists())
        self.assert_no_launcher_leftovers()

    def test_readme_newcomer_download_to_current_directory_journey(self):
        self.readme_newcomer_journey('README.md')

    def test_chinese_readme_newcomer_journey(self):
        self.readme_newcomer_journey('README.zh-CN.md')

    def test_readme_existing_project_uses_cwd_and_preserves_index(self):
        self.readme_existing_project_journey('README.md')

    def test_chinese_readme_existing_project_journey(self):
        self.readme_existing_project_journey('README.zh-CN.md')

    def test_explicit_target_override_still_works_from_another_directory(self):
        text = self.tty(self.answers(), cwd=self.base,
                        argv=[str(script), '--target', str(self.target)])
        self.assertIn(str(self.target), text)
        self.assertTrue((self.target / '.agent/policy.md').is_file())
        self.assertFalse((self.base / '.agent').exists())

    def test_local_completion_has_git_no_remote_no_commit_or_ci_skeleton(self):
        text = self.tty(self.answers())
        self.assertIn('本地配置就绪，待客户端加载确认', text)
        self.assertIn('版本状态：尚未提交', text)
        self.assertIn('首次提交检查：未执行', text)
        self.assertTrue((self.target / '.git').is_dir())
        self.assertFalse((self.target / 'remote-calls').exists())
        self.assertFalse((self.target / '.github/workflows/ci.yml').exists())
        self.assertNotEqual(subprocess.run(['git', '-C', str(self.target), 'rev-parse', '--verify', 'HEAD'], capture_output=True).returncode, 0)
        self.assertEqual(subprocess.check_output(['git', '-C', str(self.target), 'ls-files']), b'')
        # Workflow none leaves nothing to record: the bare file set only.
        self.assertFalse((self.target / '.agent/bootstrap.yml').exists())
        self.assertEqual(sorted(p.relative_to(self.target).as_posix() for p in self.target.rglob('*')
                                if p.is_file() and '.git' not in p.parts),
                         ['.agent/policy.md', '.gitignore', 'AGENTS.md', 'CLAUDE.md'])
        self.assertIn('未发现被现有规则忽略的已知项目资产候选', text)
        self.assertIn('未发现已被 Git 跟踪的已知本地状态', text)
        self.assertNotIn('当前被忽略的资产候选（含示例探针', text)
        self.assertNotIn('已跟踪的本地状态候选（不会自动取消跟踪）', text)

    def test_intro_cancel_does_not_create_target(self):
        self.tty([('开始接入', 'n')])
        self.assertFalse(self.target.exists())
        text = self.tty([('开始接入', 'i'), ('Enter 返回开始菜单', ''),
                         ('开始接入', 'q')], expected=3)
        self.assertIn('开始前，先了解这趟流程', text)
        self.assertIn('目标很简单：让当前项目具备一套可以开始工作的 Agent 开发环境', text)
        self.assertIn('你始终拥有控制权', text)
        self.assertIn('原生列表的空圆圈只表示“这次没有选”', text)
        self.assertNotIn('检查：', text)
        self.assertNotIn('可能改变：', text)
        self.assertNotIn('不会：', text)
        self.assertFalse(self.target.exists())

    def test_client_cancel_does_not_create_target(self):
        self.tty([('开始接入', 'y'), ('选择项目 Agent 客户端', 'q')], expected=3)
        self.assertFalse(self.target.exists())

    def test_all_upstream_agent_markers_rejected(self):
        for key in MARKERS:
            value = 'agent-exec' if key == 'CURSOR_EXTENSION_HOST_ROLE' else 'test'
            result = subprocess.run(['bash', str(script), '--target', str(self.target)],
                                    env=dict(self.env, **{key: value}), text=True, capture_output=True)
            self.assertEqual(result.returncode, 2, (key, result.stderr))
            self.assertIn('Agent process', result.stderr)
        self.assertFalse(self.target.exists())

    def test_no_resume_interface(self):
        for flag in ('--resume', '--status', '--revisit'):
            result = subprocess.run(['bash', str(script), '--target', str(self.target), flag],
                                    env=self.env, text=True, capture_output=True)
            self.assertEqual(result.returncode, 2)
            self.assertIn('no longer stores progress', result.stderr)

    def test_multi_client_native_targets_and_tty(self):
        text = self.tty(self.answers(clients='claude-code codex universal', skills='y'))
        call = self.calls()[0]
        self.assertEqual(call['cwd'], str(self.target))
        self.assertEqual(call['argv'], ['skills@1.5.23', 'add', str(root), '--agent', 'claude-code', 'codex', 'universal'])
        self.assertTrue(call['tty'])
        self.assertIn('本地配置就绪', text)
        self.assertTrue((self.target / '.claude/skills/example/SKILL.md').is_file())
        self.assertTrue((self.target / '.agents/skills/example/SKILL.md').is_file())

    def test_explicit_bootstrap_forwards_confirmed_clients_to_native_skills(self):
        self.tty([], extra=('--workflow', 'none', '--agent', 'claude-code',
                            '--install-skills', '--skip-understand-anything', '--skip-superpowers'))
        self.assertEqual(self.calls()[0]['argv'][-2:], ['--agent', 'claude-code'])
        self.assertTrue((self.target / '.claude/skills/example/SKILL.md').is_file())

    def test_workflow_install_does_not_suppress_ordinary_choice(self):
        text = self.tty(self.answers(workflow='github-workflow', skills='y'))
        self.assertEqual(len(self.calls()), 2)
        self.assertIn('--skill', self.calls()[0]['argv'])
        self.assertNotIn('--skill', self.calls()[1]['argv'])
        self.assertIn('采用的工作方式：github-workflow', text)
        self.assertFalse((self.target / 'remote-calls').exists())

    def test_superpowers_success_is_recorded_without_internal_skip_warning(self):
        self.mock_superpowers_pin()
        text = self.tty(self.answers(clients='claude-code universal', workflow='superpowers'))
        config = (self.target / '.agent/bootstrap.yml').read_text()
        self.assertIn('工作方式：superpowers', text)
        self.assertIn('Superpowers 工作流 Skills 已安装', text)
        self.assertNotIn('project installation was skipped by explicit choice', text)
        self.assertNotIn('does not verify its source or pinned version', text)
        self.assertIn('installation: install', config)
        self.assertIn('tag: v6.3.0', config)
        self.assertIn('ref: b36e0829c6d0140e93cfef2ca599b1b07d4a7797', config)
        self.assertIn('Superpowers installation is recorded at verified v6.3.0', text)

    def test_existing_skills_still_offer_and_saved_client_still_confirms(self):
        self.tty(self.answers(skills='y'))
        self.tty(self.answers(skills='y', policy='n'))
        self.assertEqual(len(self.calls()), 2)

    def test_native_skill_chooser_explains_and_lists_installed_curated_skills(self):
        entry = self.target / '.agents/skills/oink-docs'
        entry.mkdir(parents=True)
        (entry / 'SKILL.md').write_text('Existing OINK Skill\n')
        text = self.tty(self.answers(clients='universal', policy='n'))
        self.assertIn('已检测到本仓库 Skills：oink-docs', text)
        self.assertIn('空圆圈表示“本次未选择”，不表示该 Skill 尚未安装', text)
        self.assertLess(text.index('已检测到本仓库 Skills'), text.index('进入技能选择'))
        self.assertEqual(self.calls(), [])

    def test_universal_does_not_create_claude_entry(self):
        self.tty(self.answers(clients='universal', skills='y'))
        self.assertFalse((self.target / 'CLAUDE.md').exists())
        self.assertFalse((self.target / '.claude').exists())
        self.assertEqual(self.calls()[0]['argv'][-1], 'universal')

    def test_existing_github_origin_not_contacted_without_opt_in(self):
        self.target.mkdir()
        subprocess.run(['git', 'init', '-q', str(self.target)], check=True)
        subprocess.run(['git', '-C', str(self.target), 'remote', 'add', 'origin', 'https://github.com/acme/project.git'], check=True)
        self.tty(self.answers())
        self.assertFalse((self.target / 'remote-calls').exists())

    def test_declining_policy_keeps_clients_session_only_and_reports_pending(self):
        text = self.tty(self.answers(policy='n'))
        self.assertIn('基础配置仍有待处理项', text)
        self.assertFalse(self.target.exists())

    def test_existing_instructions_and_ignore_declined_are_preserved(self):
        self.target.mkdir()
        (self.target / 'AGENTS.md').write_text('My rules\n')
        (self.target / '.gitignore').write_text('# User rules\n/.*\n')
        text = self.tty(self.answers(ignore='n'))
        self.assertEqual((self.target / 'AGENTS.md').read_text(), 'My rules\n')
        self.assertEqual((self.target / '.gitignore').read_text(), '# User rules\n/.*\n')
        self.assertIn('基础配置仍有待处理项', text)

    def test_cancelled_native_workflow_is_not_installed_success(self):
        self.env['MOCK_CANCEL'] = '1'
        text = self.tty(self.answers(workflow='github-workflow'))
        self.assertIn('基础配置仍有待处理项', text)
        self.assertFalse((self.target / '.claude/skills/github-workflow').exists())

    def test_new_client_can_reuse_existing_skill_without_source_overwrite(self):
        self.tty(self.answers(clients='codex', skills='y'))
        original = (self.target / '.agents/skills/example/SKILL.md').read_bytes()
        answers = self.answers(clients='claude-code', policy='y')
        position = next(i for i, (prompt, _) in enumerate(answers) if prompt == '进入技能选择')
        answers.insert(position, ('补齐以上已有项目 Skill 的客户端入口', 'y'))
        text = self.tty(answers)
        self.assertTrue((self.target / '.claude/skills/example').is_symlink())
        self.assertEqual((self.target / '.agents/skills/example/SKILL.md').read_bytes(), original)
        self.assertEqual(len(self.calls()), 1)
        self.assertIn('本地配置就绪', text)

    def test_universal_bmad_uses_shared_skills_layout(self):
        text = self.tty(self.answers(clients='universal', workflow='bmad', policy='n'))
        self.assertIn('Universal 只需要 BMAD 写入共享 .agents/skills', text)
        self.assertIn('OpenCode 命令指针仅在明确选择 OpenCode 时生成', text)
        self.assertEqual(self.calls()[0]['argv'], [
            'bmad-method@6.12.0', 'install', '--directory', str(self.target), '--tools', 'codex'])
        self.assertNotIn('universal', self.calls()[0]['argv'])
        self.assertFalse((self.target / '.opencode/commands').exists())
        self.assertFalse((self.target / '.claude').exists())

    def test_universal_reuses_selected_bmad_shared_layout(self):
        self.tty(self.answers(clients='opencode universal', workflow='bmad', policy='n'))
        self.assertEqual(self.calls()[0]['argv'], [
            'bmad-method@6.12.0', 'install', '--directory', str(self.target), '--tools', 'opencode'])

    def test_multiple_detected_workflows_do_not_activate_from_order(self):
        for name in ('github-workflow', 'using-superpowers'):
            entry = self.target / '.claude/skills' / name
            entry.mkdir(parents=True)
            (entry / 'SKILL.md').write_text('Existing framework\n')
        self.tty(self.answers(known=True))
        self.assertFalse((self.target / '.agent/bootstrap.yml').exists(), 'Detection must not record a workflow')
        self.assertEqual(self.calls(), [])

    def test_fresh_bmad_blocks_legacy_entries_and_external_command_root(self):
        for case in ('legacy', 'claude-entry', 'opencode-entry', 'external-commands'):
            self.target = self.base / case
            self.target.mkdir()
            self.env['MOCK_TARGET'] = str(self.target)
            outside = self.base / ('outside-' + case)
            outside.mkdir()
            if case == 'legacy':
                entry = self.target / 'bmad/keep.md'
            elif case == 'claude-entry':
                entry = self.target / '.claude/skills/bmad-help/SKILL.md'
            elif case == 'opencode-entry':
                entry = self.target / '.opencode/commands/bmad-help.md'
            else:
                (self.target / '.opencode').symlink_to(outside)
                entry = outside / 'keep.md'
            entry.parent.mkdir(parents=True, exist_ok=True)
            entry.write_text('User BMAD content\n')
            client = 'claude-code' if case == 'claude-entry' else 'opencode'
            text = self.tty(self.answers(clients=client, workflow='bmad', policy='n'))
            self.assertIn('未启动安装器', text)
            self.assertEqual(entry.read_text(), 'User BMAD content\n')
            self.assertFalse((self.target / '_bmad').exists())
        self.assertEqual(self.calls(), [])

    def test_complete_bmad_with_legacy_ignore_does_not_offer_adapter_update(self):
        self.target.mkdir()
        subprocess.run(['git', 'init', '-q', str(self.target)], check=True)
        config = self.target / '_bmad/_config'
        config.mkdir(parents=True)
        (self.target / '_bmad/core').mkdir()
        (config / 'manifest.yaml').write_text('installation:\n  version: 6.12.0\nmodules:\n  - core\nides:\n  - codex\n')
        (config / 'bmad-help.csv').write_text('module,skill\ncore,bmad-help\n')
        entry = self.target / '.agents/skills/bmad-help'
        entry.mkdir(parents=True)
        (entry / 'SKILL.md').write_text('Existing BMAD\n')
        (entry.parent / '.gitignore').write_text('*\n!.gitignore\n')
        answers = self.answers(clients='codex', policy='n', known=True)
        answers = [(p, 'bmad' if p == '已有工作流：' else a) for p, a in answers]
        text = self.tty(answers)
        self.assertNotIn('查看 BMAD 客户端补齐计划', text)
        self.assertEqual(self.calls(), [])

    def test_inactive_pack_inventory_survives_update_and_rerun(self):
        entry = self.target / '.claude/skills/using-superpowers'
        entry.mkdir(parents=True)
        (entry / 'SKILL.md').write_text('Existing inactive framework\n')
        self.tty(self.answers(known=True))
        config = self.target / '.agent/bootstrap.yml'
        for _ in range(2):
            result = subprocess.run(['bash', str(script), '--target', str(self.target), '--update'],
                                    env=self.env, text=True, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            # The inactive pack stays installed and unrecorded; it is detected, not activated.
            self.assertFalse(config.exists())
            self.assertTrue((entry / 'SKILL.md').is_file())
        text = self.tty(self.answers(known=True, ignore=None))
        self.assertIn('采用已安装的 superpowers', text)
        self.assertFalse(config.exists())

    def test_optional_remote_menu_retains_retry_and_local_summary_precedes_it(self):
        answers = self.answers(collaboration='y') + [('GitHub 操作', ''), ('GitHub 操作', 'q')]
        text = self.tty(answers, expected=3)
        self.assertIn('空输入不会跳过 GitHub', text)
        self.assertLess(text.index('本地结果与开始工作'), text.index('可选协作 · 建立 GitHub CI 与协作保障'))
        self.assertFalse((self.target / 'remote-calls').exists())

    def test_existing_review_feedback_is_verified_and_continues_to_protection(self):
        self.target.mkdir()
        subprocess.run(['git', 'init', '-q', str(self.target)], check=True)
        subprocess.run(['git', '-C', str(self.target), 'remote', 'add', 'origin', 'https://github.com/acme/project.git'], check=True)
        subprocess.run(['git', '-C', str(self.target), '-c', 'user.name=Test', '-c', 'user.email=test@example.invalid',
                        'commit', '--allow-empty', '-qm', 'fixture'], check=True)
        self.mock('gh', 'printf "acme/project\\n"\n')
        workflow = self.target / '.github/workflows/project-ci.yml'
        workflow.parent.mkdir(parents=True)
        workflow.write_text('name: Project CI\\non: workflow_dispatch\\n')
        fixture_repo = self.base / 'fixture-toolkit'
        (fixture_repo / 'scripts/lib').mkdir(parents=True)
        (fixture_repo / 'templates').mkdir()
        for name in ('bootstrap-record.py', 'merge-bootstrap-config.py'):
            shutil.copy2(root / 'scripts/lib' / name, fixture_repo / 'scripts/lib' / name)
        checker = fixture_repo / 'scripts/check-bootstrap-evidence.sh'
        checker.write_text('''#!/usr/bin/env bash
set -eu
printf '%s\\n' "$*" >> "$EVIDENCE_CALLS"
kind=''
while [[ $# -gt 0 ]]; do
  if [[ "$1" == --kind ]]; then kind="$2"; shift 2; else shift; fi
done
if [[ "$kind" == review ]]; then exit "${REVIEW_FAILURE:-0}"; fi
printf '{}\\n'
''')
        checker.chmod(0o755)
        harness = r'''
set -eu
repo_root="$FIXTURE_REPO"
target_dir="$MOCK_TARGET"
source "$REAL_REPO/scripts/lib/onboarding-ci.sh"
source "$REAL_REPO/scripts/lib/onboarding-collaboration.sh"
ui_heading() { printf '%s\n' "$*"; }
ui_section() { printf '%s\n' "$*"; }
ui_text() { printf '%s\n' "$*"; }
ui_note() { printf '%s\n' "$*"; }
ui_warning() { printf '%s\n' "$*"; }
confirm() { return 1; }
choose() { printf 'claude\n'; }
ask() { reply=12; }
pause_for_agent() { exit 93; }
run_collaboration
'''
        calls = self.base / 'evidence-calls'
        for failure in ('0', '1'):
            result = subprocess.run(['bash', '-c', harness], text=True, capture_output=True,
                                    env=dict(self.env, FIXTURE_REPO=str(fixture_repo), REAL_REPO=str(root),
                                             EVIDENCE_CALLS=str(calls), REVIEW_FAILURE=failure))
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn('合并保护', result.stdout)
            if failure == '0':
                self.assertIn('仅验证集成，不是合并批准', result.stdout)
            else:
                self.assertIn('审查反馈尚未验证', result.stdout)
        self.assertIn('--kind review --repo acme/project --pr 12 --discover', calls.read_text())
        self.assertIn('  ai_reviewer: claude\n', (self.target / '.agent/bootstrap.yml').read_text())

    def test_ci_skeleton_can_be_prepared_without_github_or_local_validation(self):
        text = self.tty(self.answers(git='n', collaboration='y')
                        + [('GitHub 操作', '3'), ('创建待补全的 CI 骨架', 'y')])
        skeleton = self.target / '.github/workflows/ci.yml'
        self.assertTrue(skeleton.is_file())
        content = skeleton.read_text()
        self.assertIn('@agent-project-bootstrap-ci-skeleton v1', content)
        self.assertIn('workflow_dispatch:', content)
        self.assertIn('contents: read', content)
        self.assertIn('CI setup pending — not a merge gate', content)
        self.assertIn('exit 1', content)
        self.assertNotIn('pull_request:', content)
        self.assertNotIn('push:', content)
        self.assertNotIn('actions/checkout', content)
        self.assertNotIn('npm ', content)
        self.assertNotIn('pytest', content)
        self.assertIn('这个骨架没有测试任何代码', text)
        self.assertFalse((self.target / '.agent/runtime/onboarding').exists())
        self.assertFalse((self.target / 'remote-calls').exists())
        self.assertFalse((self.target / '.git').exists())

    def test_ci_skeleton_is_pending_and_never_overwrites_project_workflows(self):
        first = self.tty(self.answers(collaboration='y')
                         + [('GitHub 操作', '3'), ('创建待补全的 CI 骨架', 'y')])
        skeleton = self.target / '.github/workflows/ci.yml'
        before = skeleton.read_bytes()
        second = self.tty(self.answers(policy='n', collaboration='y') + [('GitHub 操作', '3')])
        self.assertEqual(skeleton.read_bytes(), before)
        self.assertIn('待补全 CI 骨架仍在', second)
        self.assertNotIn('创建待补全的 CI 骨架', second)
        skeleton.write_text('name: User CI\non: workflow_dispatch\n')
        third = self.tty(self.answers(policy='n', collaboration='y') + [('GitHub 操作', '3')])
        self.assertEqual(skeleton.read_text(), 'name: User CI\non: workflow_dispatch\n')
        self.assertIn('尚未连接可验证的 GitHub 仓库', third)

    def test_ci_skeleton_preserves_existing_workflow_and_unsafe_parent(self):
        workflow = self.target / '.github/workflows/user.yml'
        workflow.parent.mkdir(parents=True)
        workflow.write_text('name: User workflow\n')
        text = self.tty(self.answers(collaboration='y') + [('GitHub 操作', '3')])
        self.assertEqual(workflow.read_text(), 'name: User workflow\n')
        self.assertFalse((workflow.parent / 'ci.yml').exists())
        self.assertIn('尚未连接可验证的 GitHub 仓库', text)
        self.target = self.base / 'unsafe-project'
        self.env['MOCK_TARGET'] = str(self.target)
        self.target.mkdir()
        outside = self.base / 'outside-workflows'
        outside.mkdir()
        (self.target / '.github').symlink_to(outside)
        unsafe = self.tty(self.answers(collaboration='y') + [('GitHub 操作', '3')])
        self.assertIn('使用符号链接', unsafe)
        self.assertFalse((outside / 'workflows/ci.yml').exists())


unittest.main(defaultTest=os.environ.get('BOOTSTRAP_JOURNEY_TEST') or None, verbosity=2, failfast=True)
PY
