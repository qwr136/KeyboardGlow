"""Compatible-mode production gate regressions; mocked host, not real macOS validation."""
import copy
import hashlib
import json
import os
from pathlib import Path
from unittest import mock

from test_toolchain import ProjectFixture, locked_host


class CompatibleLockTests(ProjectFixture):
    def test_default_is_bounded_not_unlocked(self):
        self.assertTrue(self.gate.compatible_tools(self.lock))
        self.assertEqual(self.gate.python_selector(self.lock), '3.13')
        self.assertEqual(self.lock['compatibility']['xcode'],
                         {'min': '16.4', 'max_exclusive': '16.5'})
        self.static_ok()

    def test_invalid_policy_and_missing_bounds_fail(self):
        for mutate in (lambda d: d['policy'].update(tool_versions='unlocked'),
                       lambda d: d.pop('compatibility'),
                       lambda d: d['compatibility']['xcode'].pop('max_exclusive'),
                       lambda d: d['compatibility']['python'].update(selector='3.14'),
                       lambda d: d['compatibility']['xcode'].update(min='26.0')):
            with self.subTest(mutate=mutate):
                bad = copy.deepcopy(self.lock)
                mutate(bad)
                self.write_json(self.lock_path, bad)
                with self.assertRaises((ValueError, KeyError, TypeError)):
                    self.gate.load_lock(self.project)

    def test_missing_new_helper_fails_static_gate(self):
        (self.project/'scripts/compatible_packaging.py').unlink()
        self.static_bad('compatible|packaging')

    def test_static_rejects_global_xcode_override(self):
        if not self.meta['github_actions']:
            self.skipTest('no workflow')
        path = self.project/'.github/workflows/build.yml'
        with path.open('a') as stream:
            stream.write('\n  DEVELOPER_DIR: /Applications/Other.app/Contents/Developer\n')
        self.static_bad('DEVELOPER_DIR')

    def test_cache_must_include_observed_tools(self):
        if not self.meta['github_actions']:
            self.skipTest('no workflow')
        self.replace(self.project/'.github/workflows/build.yml',
                     '${{ steps.toolchain_host.outputs.cache_key }}', 'constant-host')
        self.static_bad('cache|host tools')

    def test_python_workflow_does_not_pin_baseline_patch(self):
        if not self.meta['github_actions']:
            self.skipTest('no workflow')
        self.replace(self.project/'.github/workflows/build.yml',
                     "python-version: '3.13'", "python-version: '3.13.14'")
        self.static_bad('python-version')


class CompatiblePlatformTests(ProjectFixture):
    def test_patch_build_and_clang_revision_changes_are_observed_not_rejected(self):
        commands = {
            ('xcodebuild', '-version'): 'Xcode 16.4.1\nBuild version 16F999',
            ('xcrun', '--sdk', 'iphoneos', 'clang', '--version'):
                'Apple clang version 17.0.1 (clang-1700.0.99.1)',
        }
        with locked_host(self.gate, self.lock, python='3.13.99', commands=commands):
            evidence = self.gate.verify_platform(self.lock)
        self.assertEqual(evidence['python'], '3.13.99')
        self.assertIn('16F999', evidence['xcode'])
        self.assertIn('1700.0.99.1', evidence['clang'])
        self.assertEqual(evidence['tool_version_policy'], 'compatible')

    def test_unknown_series_old_patch_and_fake_compiler_fail(self):
        cases = [
            ({'commands': {('xcodebuild', '-version'): 'Xcode '+version+'\nBuild version test'}}, 'Xcode')
            for version in ('16.3', '16.5', '26.0.1')
        ] + [({'python': version}, 'Python') for version in ('3.13.13', '3.14.0')]
        cases += [({'commands': {('xcrun', '--sdk', 'iphoneos', 'clang', '--version'):
                                'untrusted compiler'}}, 'clang')]
        for overrides, message in cases:
            with self.subTest(overrides=overrides):
                with locked_host(self.gate, self.lock, **overrides):
                    with self.assertRaisesRegex(ValueError, message):
                        self.gate.verify_platform(self.lock)

    def test_runtime_developer_path_need_not_equal_old_baseline(self):
        observed = '/Applications/Xcode_16.4.1.app/Contents/Developer'
        with locked_host(self.gate, self.lock, environment={'DEVELOPER_DIR': observed}):
            self.assertEqual(self.gate.verify_platform(self.lock)['developer_dir'], observed)

    def test_packaging_dispatch_does_not_use_locked_installer(self):
        with mock.patch.object(self.gate.compatible_packaging, 'install_packaging') as install:
            self.gate.install_packaging(self.lock, self.root/'cache')
            install.assert_called_once_with(self.lock, self.root/'cache')
        with mock.patch.object(self.gate.compatible_packaging, 'verify_packaging',
                               return_value={'mode': 'observed'}) as verify:
            self.assertEqual(self.gate.verify_packaging(self.lock), {'mode': 'observed'})
            verify.assert_called_once_with(self.lock)

class XcodeSelectionTests(ProjectFixture):
    def test_exports_observed_tools_without_changing_global_xcode(self):
        github_env = self.root/'github-env'
        github_output = self.root/'github-output'
        env = {'GITHUB_ENV': str(github_env), 'GITHUB_OUTPUT': str(github_output),
               'GITHUB_TOKEN': 'secret-not-for-receipt'}
        with locked_host(self.gate, self.lock, environment=env) as commands:
            with mock.patch.object(Path, 'is_dir', return_value=True), \
                 mock.patch.object(Path, 'glob', return_value=[]), \
                 mock.patch.object(self.gate, 'write_json') as receipt:
                selected = self.gate.select_xcode(self.lock, github_env=True)
                self.assertEqual(os.environ['DEVELOPER_DIR'], self.lock['platform']['developer_dir'])
                observed = receipt.call_args[0][1]
            self.assertFalse(any('sudo' in call.args[0] or '-s' in call.args[0]
                                 for call in commands.call_args_list))
        self.assertEqual(github_env.read_text(), 'DEVELOPER_DIR='+selected+'\n')
        fingerprint = hashlib.sha256(json.dumps(observed, sort_keys=True).encode()).hexdigest()
        self.assertEqual(github_output.read_text(), 'cache_key='+fingerprint+'\n')
        self.assertNotIn('secret-not-for-receipt', json.dumps(observed))

    def test_host_fingerprint_changes_when_python_patch_changes(self):
        fingerprints = []
        for index, version in enumerate(('3.13.14', '3.13.17')):
            env = {'GITHUB_ENV': str(self.root/('env'+str(index))),
                   'GITHUB_OUTPUT': str(self.root/('out'+str(index)))}
            with locked_host(self.gate, self.lock, python=version, environment=env):
                with mock.patch.object(Path, 'is_dir', return_value=True), \
                     mock.patch.object(Path, 'glob', return_value=[]), \
                     mock.patch.object(self.gate, 'write_json'):
                    self.gate.select_xcode(self.lock, github_env=True)
            fingerprints.append(Path(env['GITHUB_OUTPUT']).read_text())
        self.assertNotEqual(*fingerprints)

    def test_newer_incompatible_default_falls_back_to_installed_compatible_xcode(self):
        original = '/Applications/Xcode_26.3.app/Contents/Developer'
        compatible = self.lock['platform']['developer_dir']
        responses = {
            ('sw_vers', '-productVersion'): '15.8.2',
            ('sw_vers', '-buildVersion'): 'fixture',
            ('xcrun', '--sdk', 'iphoneos', 'clang', '--version'):
                'Apple clang version 17.0.0 (clang-1700.0.13.5)',
        }
        def query(argv, cwd=None):
            if tuple(argv) == ('xcodebuild', '-version'):
                return ('Xcode 16.4\nBuild version 16F6' if os.environ['DEVELOPER_DIR'] == compatible
                        else 'Xcode 26.3\nBuild version 17C529')
            return responses[tuple(argv)]
        with locked_host(self.gate, self.lock, environment={'DEVELOPER_DIR': original}):
            with mock.patch.object(self.gate, 'run', side_effect=query), \
                 mock.patch.object(Path, 'is_dir', return_value=True), \
                 mock.patch.object(Path, 'glob', return_value=[Path('/Applications/Xcode_16.4.app')]):
                self.assertEqual(self.gate.select_xcode(self.lock), compatible)
            self.assertEqual(os.environ['DEVELOPER_DIR'], original)

    def test_no_compatible_xcode_fails_and_exports_nothing(self):
        env_file, output_file = self.root/'env', self.root/'output'
        env = {'GITHUB_ENV': str(env_file), 'GITHUB_OUTPUT': str(output_file)}
        commands = {('xcodebuild', '-version'): 'Xcode 26.3\nBuild version 17C529'}
        with locked_host(self.gate, self.lock, environment=env, commands=commands):
            with mock.patch.object(Path, 'is_dir', return_value=True), \
                 mock.patch.object(Path, 'glob', return_value=[]):
                with self.assertRaisesRegex(ValueError, 'no installed Xcode'):
                    self.gate.select_xcode(self.lock, github_env=True)
                self.assertEqual(os.environ['DEVELOPER_DIR'], self.lock['platform']['developer_dir'])
        self.assertFalse(env_file.exists())
        self.assertFalse(output_file.exists())


class CompatibleProcessTests(ProjectFixture):
    def test_external_commands_have_a_finite_timeout(self):
        module = self.gate.compatible_packaging
        with mock.patch.object(module.subprocess, 'run', return_value=mock.Mock(returncode=0)) as run:
            module._run(['brew', '--version'], {})
        self.assertEqual(run.call_args.kwargs['timeout'], 600)

    def test_timeout_propagates_instead_of_silently_accepting_tools(self):
        module = self.gate.compatible_packaging
        expired = module.subprocess.TimeoutExpired('brew', 600)
        with mock.patch.object(module.subprocess, 'run', side_effect=expired):
            with self.assertRaises(module.subprocess.TimeoutExpired):
                module._run(['brew', '--version'], {})
