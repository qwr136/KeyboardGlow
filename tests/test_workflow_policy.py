"""Validate the generated deb workflow offline, including its actual inline publisher."""
import hashlib
import io
import json
from pathlib import Path
import re
import stat
import textwrap
import unittest
from unittest import mock
from urllib.error import HTTPError
from urllib.parse import urlencode
from zipfile import ZipFile, ZipInfo

PROJECT = Path(__file__).resolve().parent.parent


def fields(text, indent):
    """Read direct block-map fields in this workflow's YAML subset, not comments."""
    headers = list(re.finditer(rf'^ {{{indent}}}([\w-]+):([^\n]*)\n?', text, re.M))
    result = {}
    for index, match in enumerate(headers):
        key, value = match.groups()
        if key in result:
            raise AssertionError('Duplicate workflow key: ' + key)
        end = headers[index + 1].start() if index + 1 < len(headers) else len(text)
        result[key] = (value.split(' #', 1)[0].strip(), text[match.end():end])
    return result


def scalars(text, indent):
    return {key: value for key, (value, _) in fields(text, indent).items()}


def steps(job):
    text = job['steps'][1]
    headers = list(re.finditer(r'^      - ([^\n]*)\n', text, re.M))
    if any(not header[1].startswith('name: ') for header in headers):
        raise AssertionError('Expected named steps in the generated workflow')
    ends = [header.start() for header in headers[1:]] + [len(text)]
    return [fields(text[header.end():end], 8) for header, end in zip(headers, ends)]


class WorkflowPolicyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        manifest = json.loads((PROJECT / 'tweak.json').read_text(encoding='utf-8'))
        if not manifest['github_actions'] or manifest['scheme'] == 'trollfools':
            raise unittest.SkipTest('Deb workflow not enabled for this project')
        cls.scheme = manifest['scheme']
        workflow = (PROJECT / '.github/workflows/build.yml').read_text(encoding='utf-8')
        cls.top = fields(workflow, 0)
        cls.jobs = {key: fields(body, 4) for key, (_, body) in fields(cls.top['jobs'][1], 2).items()}
        cls.release = cls.jobs['release']
        release_steps = steps(cls.release)
        if len(release_steps) != 1 or set(release_steps[0]) != {'env', 'run'}:
            raise AssertionError('Release must only run the inline publisher without an action or checkout')
        cls.release_step = release_steps[0]
        mode, body = cls.release_step['run']
        script = re.fullmatch(r"python3 -I - <<'PY'\n(.*)\nPY", textwrap.dedent(body).strip(), re.S)
        if mode != '|' or script is None:
            raise AssertionError('Release must use an isolated inline Python script')
        cls.script = compile(script[1], 'build.yml:release', 'exec')

    def setUp(self):
        self.code = {'__name__': 'workflow_policy_under_test'}
        exec(self.script, self.code)
        self.env = {
            'GITHUB_EVENT_NAME': 'workflow_dispatch', 'GITHUB_SHA': 'a' * 40,
            'GITHUB_REF': 'refs/heads/candidate/stable', 'GITHUB_REPOSITORY': 'local/example',
            'GITHUB_RUN_ID': '814', 'GITHUB_RUN_ATTEMPT': '2', 'ARTIFACT_ID': '479',
            'GITHUB_WORKFLOW_REF': 'local/example/.github/workflows/build.yml@refs/heads/candidate/stable',
            'BUILD_SCHEME': self.scheme, 'PACKAGE_VERSION': '1.00', 'RELEASE_NAME': 'Example v1.00',
        }
        self.receipt = {
            'status': 'verified', 'source_sha': 'a' * 40, 'source_ref': 'refs/heads/candidate/stable',
            'repository': 'local/example', 'run_id': '814', 'run_attempt': '2',
            'workflow_ref': self.env['GITHUB_WORKFLOW_REF'], 'scheme': self.scheme,
            'lock_sha256': hashlib.sha256(b'{}').hexdigest(),
            'packages': [{'filename': 'plugin_1.00_arm.deb', 'size': 3,
                          'sha256': hashlib.sha256(b'deb').hexdigest(), 'control': {'Version': '1.00'}}],
        }
        self.artifact = {
            'id': 479, 'name': f'packages-{self.scheme}-' + 'a' * 40 + '-814-2', 'expired': False,
            'workflow_run': {'id': 814, 'head_sha': 'a' * 40, 'head_branch': 'candidate/stable'},
        }

    def test_release_requires_boolean_opt_in_and_a_manual_branch(self):
        triggers = fields(self.top['on'][1], 2)
        self.assertEqual(set(triggers), {'workflow_dispatch', 'push', 'pull_request'})
        self.assertEqual(re.findall(r'^      - (\w+)$', triggers['push'][1], re.M), ['main', 'master'])
        inputs = fields(fields(triggers['workflow_dispatch'][1], 4)['inputs'][1], 6)
        config = scalars(inputs['publish_release'][1], 8)
        self.assertEqual(config['type'], 'boolean')
        self.assertEqual(config['default'], 'false')
        gate = self.release['if'][0]
        self.assertEqual(gate, "github.event_name == 'workflow_dispatch' && inputs.publish_release == true"
                               " && github.ref_type == 'branch'")
        default = config['default'] == 'true'
        for event, ref_type, publish, expected in (
            ('workflow_dispatch', 'branch', default, False), ('workflow_dispatch', 'branch', False, False),
            ('workflow_dispatch', 'branch', True, True), ('workflow_dispatch', 'tag', True, False),
            ('push', 'branch', True, False), ('pull_request', 'branch', True, False),
        ):
            with self.subTest(event=event, ref_type=ref_type, publish=publish):
                context = {'github.event_name': event, 'github.ref_type': ref_type, 'inputs.publish_release': publish}
                predicates = [part.split(' == ') for part in gate.split(' && ')]
                self.assertEqual(all(context[key] == (True if value == 'true' else value.strip("'"))
                                     for key, value in predicates), expected)

    def test_only_release_has_write_permission_and_needs_verified_build(self):
        self.assertEqual(set(self.jobs), {'test', 'build', 'release'})
        self.assertEqual(scalars(self.top['permissions'][1], 2), {'contents': 'read'})
        self.assertEqual(scalars(self.release['permissions'][1], 6), {'actions': 'read', 'contents': 'write'})
        self.assertEqual(self.release['needs'][0], 'build')
        self.assertEqual(self.jobs['build']['needs'][0], 'test')
        for job in ('test', 'build'):
            self.assertNotIn('permissions', self.jobs[job])
            job_steps = steps(self.jobs[job])
            checkouts = [step for step in job_steps if step.get('uses', ('',))[0].startswith('actions/checkout@')]
            self.assertEqual(len(checkouts), 1)
            self.assertRegex(checkouts[0]['uses'][0], r'^actions/checkout@[0-9a-f]{40}$')
            self.assertEqual(scalars(checkouts[0]['with'][1], 10)['persist-credentials'], 'false')
        build = self.jobs['build']
        packages = [s for s in steps(build) if s.get('id', ('',))[0] == 'packages']
        self.assertEqual(len(packages), 1)
        self.assertRegex(packages[0]['uses'][0], r'^actions/upload-artifact@[0-9a-f]{40}$')
        self.assertNotIn('if', packages[0])  # Defaults to success() after verify_deb and receipt.
        self.assertEqual(scalars(packages[0]['with'][1], 10)['name'],
                         'packages-${{ matrix.build_variant }}-${{ github.sha }}-${{ github.run_id }}-${{ github.run_attempt }}')
        self.assertEqual(scalars(build['outputs'][1], 6)['artifact_id'], '${{ steps.packages.outputs.artifact-id }}')
        env = scalars(self.release_step['env'][1], 10)
        self.assertEqual(env['ARTIFACT_ID'], '${{ needs.build.outputs.artifact_id }}')
        self.assertEqual(env['BUILD_SCHEME'], self.scheme)

    def zip_fixture(self, extras=(), deb=b'deb'):
        buffer = io.BytesIO()
        with ZipFile(buffer, 'w') as archive:
            archive.writestr('toolchain-lock.json', b'{}')
            archive.writestr('reports/toolchain-verification.json', b'{}')
            archive.writestr('reports/build-receipt.json', json.dumps(self.receipt))
            archive.writestr('packages/plugin_1.00_arm.deb', deb)
            for member in extras:
                archive.writestr(member, b'unexpected')
        return buffer.getvalue()

    def call_main(self, archive, error=None):
        self.artifact.setdefault('digest', 'sha256:' + hashlib.sha256(archive).hexdigest())
        metadata = mock.Mock(return_value={'artifacts': [self.artifact]})
        download = mock.Mock(return_value=io.BytesIO(archive))
        publish = mock.Mock(side_effect=lambda *args: self.assertTrue(all(p.is_file() for p in args[-1])))
        with mock.patch.dict(self.code, api=metadata, request=download, publish=publish):
            if error is None:
                self.code['main'](self.env)
            else:
                with self.assertRaisesRegex(ValueError, error):
                    self.code['main'](self.env)
                publish.assert_not_called()
        return metadata, download, publish

    def test_publish_uses_exact_current_run_artifact_and_selected_commit(self):
        metadata, download, publish = self.call_main(self.zip_fixture())
        name = f'packages-{self.scheme}-' + 'a' * 40 + '-814-2'
        metadata.assert_called_once_with('/repos/local/example/actions/runs/814/artifacts?' + urlencode({'name': name}))
        download.assert_called_once_with('/repos/local/example/actions/artifacts/479/zip')
        publish.assert_called_once()
        args = publish.call_args.args
        self.assertEqual(args[:4], ('/repos/local/example', 'a' * 40, 'v1.00', 'Example v1.00'))
        self.assertEqual({asset.name for asset in args[4]},
                         {'plugin_1.00_arm.deb', 'build-receipt.json', 'toolchain-lock.json'})

    def test_release_only_rerun_cannot_use_previous_attempt(self):
        self.env['GITHUB_RUN_ATTEMPT'] = '3'
        _, download, _ = self.call_main(self.zip_fixture(), 'this build attempt')
        download.assert_not_called()

    def test_wrong_artifact_id_run_commit_or_branch_is_rejected(self):
        for key, wrong in (('id', 480), ('expired', True), ('workflow_run', {'id': 800}),
                           ('workflow_run', {'head_sha': 'b' * 40}), ('workflow_run', {'head_branch': 'other'})):
            with self.subTest(key=key, wrong=wrong):
                value = dict(self.artifact[key], **wrong) if key == 'workflow_run' else wrong
                with mock.patch.dict(self.artifact, {key: value}):
                    _, download, _ = self.call_main(self.zip_fixture(), 'build attempt|branch mismatch')
                download.assert_not_called()

    def test_receipt_must_match_commit_run_attempt_and_branch(self):
        for key, wrong in (('source_sha', 'b' * 40), ('run_id', '815'), ('run_attempt', '1'),
                           ('source_ref', 'refs/heads/other'), ('repository', 'other/repo'),
                           ('workflow_ref', 'other/workflow.yml'), ('scheme', 'trollfools')):
            with self.subTest(key=key), mock.patch.dict(self.receipt, {key: wrong}), mock.patch.dict(self.artifact):
                self.call_main(self.zip_fixture(), 'receipt does not match')

    def test_digest_checks_cover_zip_and_packaged_deb(self):
        with mock.patch.dict(self.artifact, digest='sha256:' + '0' * 64):
            self.call_main(self.zip_fixture(), 'ZIP digest mismatch')
        self.call_main(self.zip_fixture(deb=b'bad'), 'Deb size, digest or version mismatch')

    def test_unsafe_zip_members_are_not_published(self):
        symlink = ZipInfo('packages/link.deb')
        symlink.create_system = 3
        symlink.external_attr = (stat.S_IFLNK | 0o777) << 16
        for member in ('../escape.deb', 'packages/../evil.deb', '/packages/abs.deb', 'packages/dir\\back.deb', symlink):
            with self.subTest(member=member), mock.patch.dict(self.artifact):
                self.call_main(self.zip_fixture(extras=[member]), 'Unsafe, unexpected or duplicate ZIP member')

    def test_new_tag_is_claimed_at_sha_and_existing_refs_are_never_overwritten(self):
        repo, sha, tag, title = '/repos/local/example', 'a' * 40, 'v1.00', 'Example v1.00'
        published = mock.Mock(return_value={'id': 5})
        with mock.patch.dict(self.code, api=published), self.assertRaisesRegex(ValueError, 'Release .* already exists'):
            self.code['publish'](repo, sha, tag, title, [])
        published.assert_called_once_with(repo + '/releases/tags/v1.00', missing_ok=True)
        conflict = HTTPError('https://api.github.com', 422, 'conflict', None, None)
        existing = mock.Mock(side_effect=[None, conflict])
        with mock.patch.dict(self.code, api=existing), self.assertRaisesRegex(ValueError, 'Cannot create tag'):
            self.code['publish'](repo, sha, tag, title, [])
        self.assertEqual(existing.call_args_list, [
            mock.call(repo + '/releases/tags/v1.00', missing_ok=True),
            mock.call(repo + '/git/refs', method='POST', body={'ref': 'refs/tags/v1.00', 'sha': sha}),
        ])

    def test_release_publishes_only_its_new_draft_and_rechecks_the_tag(self):
        repo, sha, tag, title = '/repos/local/example', 'a' * 40, 'v1.00', 'Example v1.00'
        for target in (sha, 'b' * 40):
            with self.subTest(target=target):
                api = mock.Mock(side_effect=[None, {}, {'id': 55, 'tag_name': tag, 'draft': True},
                                             {'object': {'type': 'commit', 'sha': target}}, {'draft': False}])
                with mock.patch.dict(self.code, api=api):
                    if target == sha:
                        with mock.patch('builtins.print'):
                            self.code['publish'](repo, sha, tag, title, [])
                        api.assert_called_with(repo + '/releases/55', method='PATCH', body={'draft': False})
                    else:
                        with self.assertRaisesRegex(ValueError, 'tag target changed'):
                            self.code['publish'](repo, sha, tag, title, [])
                        self.assertEqual(api.call_count, 4)
                self.assertEqual(api.call_args_list[2], mock.call(repo + '/releases', method='POST', body={
                    'tag_name': tag, 'target_commitish': sha, 'name': title, 'draft': True,
                }))


if __name__ == '__main__':
    unittest.main()
