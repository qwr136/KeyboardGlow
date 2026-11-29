"""Offline tests: fake Homebrew, fake kegs and mocked process execution only."""
import copy
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest import mock

PROJECT = Path(__file__).resolve().parent.parent
SCRIPT = PROJECT / 'scripts/compatible_packaging.py'
if not SCRIPT.is_file():  # Also permit direct testing of the unrendered skill assets.
    SCRIPT = PROJECT.parent / 'base/scripts/compatible_packaging.py'
spec = importlib.util.spec_from_file_location('compatible_under_test', SCRIPT)
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)


def policy():
    return {'policy': {'tool_versions': 'compatible'}, 'compatibility': {
        'xcode': {'min': '16.4', 'max_exclusive': '16.5'},
        'python': {'min': '3.13.14', 'max_exclusive': '3.14', 'selector': '3.13'},
        'packaging': {name: {'min': low, 'max_exclusive': high} for name, low, high in (
            ('ldid', '2.1.5', '2.2'), ('dpkg', '1.23.12', '1.24'),
            ('xz', '5.8.4', '5.9'), ('make', '4.4.1', '4.5'))}}}


class RangeTests(unittest.TestCase):
    def test_padding_revision_and_exclusive_bound(self):
        bounds = {'min': '2.1.5', 'max_exclusive': '2.2'}
        for value in ('2.1.5', '2.1.5_1', '2.1.5.0', '2.1.99_999'):
            self.assertTrue(gate.version_in_range(value, bounds), value)
        for value in ('2.1.4_999', '2.2', '2.2.0', '2.2_1', '3', None, True,
                      'v2.1.5', '2.1.5beta', '2..1', '2.1_foo', '2.1_1_2', ''):
            self.assertFalse(gate.version_in_range(value, bounds), value)
        self.assertEqual(gate._compare('16.4', '16.4.0'), 0)
        self.assertEqual(gate._compare('2.1.5_2', '2.1.5_1'), 1)

    def test_invalid_specs_fail_closed(self):
        for bounds in (None, {}, {'min': '2', 'max_exclusive': '2'},
                       {'min': '3', 'max_exclusive': '2'},
                       {'min': '2', 'max_exclusive': 'latest'}):
            self.assertFalse(gate.version_in_range('2', bounds))

    def test_validate_requires_explicit_policy_and_all_ranges(self):
        good = policy()
        gate.validate_compatibility(good)
        for change in ('missing_policy', 'locked', 'missing_root', 'bad_range', 'bad_selector'):
            bad = copy.deepcopy(good)
            if change == 'missing_policy':
                bad['policy'].pop('tool_versions')
            elif change == 'locked':
                bad['policy']['tool_versions'] = 'locked'
            elif change == 'missing_root':
                bad['compatibility']['packaging'].pop('ldid')
            elif change == 'bad_range':
                bad['compatibility']['xcode']['max_exclusive'] = '16.4'
            else:
                bad['compatibility']['python']['selector'] = '3.14'
            with self.subTest(change=change), self.assertRaises(ValueError):
                gate.validate_compatibility(bad)

    def test_bin_paths_and_validation_do_not_mutate_policy(self):
        lock = policy()
        before = copy.deepcopy(lock)
        paths = gate.packaging_bin_paths(lock)
        self.assertEqual(paths[0], gate.PREFIX / 'opt/make/libexec/gnubin')
        self.assertTrue(all(isinstance(p, Path) for p in paths))
        self.assertEqual(lock, before)


class BrewFixture(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='compatible-test-')
        self.addCleanup(self.temp.cleanup)
        self.prefix = Path(self.temp.name) / 'homebrew'
        self.cellar = self.prefix / 'Cellar'
        self.infos = {}
        self.calls = []
        self.paths = {}
        self.failure = None
        self.dependencies = {}
        self.smoke_extra = None
        self.bad_signature = False
        self.revision = 0
        self.lock = policy()
        for name, spec in self.lock['compatibility']['packaging'].items():
            self.add_package(name, spec['min'])
        brew = self.prefix / 'bin/brew'
        brew.parent.mkdir(parents=True, exist_ok=True)
        brew.write_text('#!/bin/sh\n# Fake file, never executed.\n')
        brew.chmod(0o755)
        self.paths['brew'] = str(brew)
        for target, value in ((gate, 'PREFIX'), (gate, 'CELLAR')):
            patch = mock.patch.object(target, value, self.prefix if value == 'PREFIX' else self.cellar)
            patch.start()
            self.addCleanup(patch.stop)
        for target, name, kwargs in (
                (gate.platform, 'system', {'return_value': 'Darwin'}),
                (gate.platform, 'machine', {'return_value': 'arm64'}),
                (gate.shutil, 'which', {'side_effect': lambda key: self.paths.get(key)}),
                (gate, '_run', {'side_effect': self.run_fake})):
            patch = mock.patch.object(target, name, **kwargs)
            patch.start()
            self.addCleanup(patch.stop)

    def add_package(self, name, version, dependencies=()):
        keg = self.cellar / name / version
        keg.mkdir(parents=True, exist_ok=True)
        formula = keg / '.brew' / (name + '.rb')
        formula.parent.mkdir(exist_ok=True)
        formula.write_text('# trusted core formula fixture: ' + name)
        receipt = {'source': {'tap': 'homebrew/core', 'spec': 'stable', 'tap_git_head': 'a' * 40},
                   'poured_from_bottle': True,
                   'runtime_dependencies': [{'full_name': d} for d in dependencies]}
        (keg / 'INSTALL_RECEIPT.json').write_text(json.dumps(receipt))
        opt = self.prefix / 'opt' / name
        opt.parent.mkdir(parents=True, exist_ok=True)
        if opt.is_symlink():
            opt.unlink()
        opt.symlink_to(keg)
        self.infos[name] = {'name': name, 'full_name': name, 'tap': 'homebrew/core',
                            'versions': {'stable': version}, 'revision': 0,
                            'installed': [{'version': version}]}
        suffix = {'make': 'bin/gmake', 'ldid': 'bin/ldid', 'xz': 'bin/xz',
                  'dpkg': 'bin/dpkg-deb'}.get(name, 'lib/lib' + name + '.dylib')
        binary = keg / suffix
        binary.parent.mkdir(parents=True, exist_ok=True)
        binary.write_bytes(bytes.fromhex('cffaedfe0c000001') + bytes(32))
        binary.chmod(0o755)
        command = {'dpkg': 'dpkg-deb'}.get(name, name)
        self.paths[command] = str(opt / suffix)
        return keg

    def run_fake(self, args, env, check=True):
        args = [str(a) for a in args]
        self.calls.append((args, dict(env)))
        self.assertNotIn('DYLD_INSERT_LIBRARIES', env)
        self.assertNotIn('DYLD_LIBRARY_PATH', env)
        self.assertNotIn('HOMEBREW_NO_INSTALL_FROM_API', env)
        self.assertNotIn('HOMEBREW_API_DOMAIN', env)
        if args[0] == self.paths['brew']:
            if args[1:] == ['--prefix']:
                output = str(self.prefix)
            elif args[1:] == ['--cellar']:
                output = str(self.cellar)
            elif args[1:] == ['--version']:
                output = 'Homebrew mock'
            elif args[1] == 'info':
                name = args[-1].removeprefix('homebrew/core/')
                output = json.dumps({'formulae': [self.infos[name]]})
            elif args[1] == 'install':
                name = args[-1].removeprefix('homebrew/core/')
                self.add_package(name, self.infos[name]['versions']['stable'])
                output = 'installed fixture'
            else:
                self.fail('unexpected brew operation: ' + repr(args))
        elif args[0] == '/usr/bin/otool':
            if args[1] == '-L':
                deps = self.dependencies.get(args[-1], ['/usr/lib/libSystem.B.dylib'])
                output = args[-1] + ':\n' + ''.join('\t' + d + ' (compatibility version 1.0)\n' for d in deps)
            else:
                output = ''
        elif args[0] == '/usr/bin/codesign':
            return subprocess.CompletedProcess(args, 1 if self.bad_signature else 0, '')
        else:
            self.assertTrue(any(args[0].startswith(str(self.cellar / n)) for n in gate.ROOTS))
            package = next(n for n in gate.ROOTS if args[0].startswith(str(self.cellar / n) + '/'))
            version = Path(args[0]).relative_to(self.cellar / package).parts[0].split('_')[0]
            banner = {'make': 'GNU Make ', 'xz': 'xz (XZ Utils) ',
                      'dpkg': "Debian 'dpkg-deb' package archive backend version ", 'ldid': 'ldid '}[package]
            output = banner + version + '\ndyld[42]: <uuid> /usr/lib/libSystem.B.dylib\n'
            if self.smoke_extra:
                output += 'dyld[42]: <uuid> ' + self.smoke_extra + '\n'
            return subprocess.CompletedProcess(args, 1 if args[0].endswith('/ldid') else 0, output)
        return subprocess.CompletedProcess(args, 0, output)

    def remove_root(self, name, stable=None):
        (self.prefix / 'opt' / name).unlink()
        self.infos[name]['installed'] = []
        if stable:
            self.infos[name]['versions']['stable'] = stable

    def installation_calls(self):
        return [args for args, _ in self.calls if len(args) > 1 and args[1] == 'install']


class VerificationTests(BrewFixture):
    def test_read_only_verification_records_actual_not_pinned_downloads(self):
        lock_before = copy.deepcopy(self.lock)
        with mock.patch.dict(os.environ, {'DYLD_INSERT_LIBRARIES': '/fake/inject',
                'DYLD_LIBRARY_PATH': '/fake/libs', 'HOMEBREW_NO_INSTALL_FROM_API': '1',
                'HOMEBREW_API_DOMAIN': 'https://invalid.example'}):
            evidence = gate.verify_packaging(self.lock)
        self.assertEqual(evidence['status'], 'compatible-verified')
        self.assertEqual(evidence['source']['tap'], 'homebrew/core')
        self.assertEqual(set(evidence['commands']), {'make', 'ldid', 'xz', 'dpkg-deb'})
        self.assertEqual(evidence['runtime_smoke']['ldid']['returncode'], 1)
        self.assertTrue(evidence['mach_o'])
        for package in evidence['packages'].values():
            self.assertEqual(len(package['formula_sha256']), 64)
            self.assertNotIn('bottle_sha256', package)
        self.assertEqual(self.lock, lock_before)
        self.assertFalse(self.installation_calls())
        self.assertTrue(all('DYLD_PRINT_LIBRARIES' not in env or env['DYLD_PRINT_LIBRARIES'] == '1'
                            for _, env in self.calls))

    def test_untrusted_formula_and_installed_receipt_are_rejected(self):
        self.infos['make']['tap'] = 'evil/tap'
        with self.assertRaisesRegex(ValueError, 'homebrew/core'):
            gate.verify_packaging(self.lock)
        self.infos['make']['tap'] = 'homebrew/core'
        tab = self.cellar / 'make/4.4.1/INSTALL_RECEIPT.json'
        data = json.loads(tab.read_text())
        data['source']['tap'] = 'evil/tap'
        tab.write_text(json.dumps(data))
        with self.assertRaisesRegex(ValueError, 'homebrew/core'):
            gate.verify_packaging(self.lock)
        self.assertFalse(self.installation_calls())

    def test_wrong_path_and_opt_escape_are_rejected(self):
        self.paths['make'] = '/usr/bin/make'
        with self.assertRaisesRegex(ValueError, 'PATH'):
            gate.verify_packaging(self.lock)
        self.paths['make'] = str(self.prefix / 'opt/make/bin/gmake')
        opt = self.prefix / 'opt/make'
        opt.unlink()
        opt.symlink_to(self.cellar / 'xz/5.8.4')
        with self.assertRaisesRegex(ValueError, 'Cellar'):
            gate.verify_packaging(self.lock)

    def test_out_of_range_existing_tool_is_not_modified(self):
        self.add_package('make', '4.5')
        with self.assertRaisesRegex(ValueError, 'outside compatible range'):
            gate.verify_packaging(self.lock)
        self.assertFalse(self.installation_calls())

    def test_actual_dependency_closure_is_audited(self):
        dependency = self.add_package('openssl@3', '3.6.1')
        self.add_package('ldid', '2.1.5_1', ['homebrew/core/openssl@3'])
        binary = str(self.cellar / 'ldid/2.1.5_1/bin/ldid')
        dylib = str(dependency / 'lib/libopenssl@3.dylib')
        self.dependencies[binary] = [dylib]
        evidence = gate.verify_packaging(self.lock)
        self.assertEqual(evidence['dependency_closure']['ldid'], ['openssl@3'])
        self.assertEqual(evidence['mach_o'][binary]['dependencies'][0]['package'], 'openssl@3')
        self.assertEqual(evidence['commands']['ldid']['version'], '2.1.5_1')

    def test_date_version_dependency_is_audited_without_weakening_root_ranges(self):
        dependency = self.add_package('ca-certificates', '2026-11-05')
        self.add_package('openssl@3', '3.5.9', ['ca-certificates'])
        self.add_package('ldid', '2.1.5_2', ['openssl@3'])
        evidence = gate.verify_packaging(self.lock)
        self.assertEqual(evidence['packages']['ca-certificates']['version'], '2026-11-05')
        self.assertEqual(evidence['packages']['ca-certificates']['keg'], str(dependency))
        self.add_package('make', '2026-11-05')
        with self.assertRaisesRegex(ValueError, 'outside compatible range'):
            gate.verify_packaging(self.lock)

    def test_unsafe_receipt_version_is_rejected(self):
        for value in ('../bad', '/tmp/bad', 'x\nbad', '', None):
            with self.subTest(value=value), self.assertRaises(ValueError):
                gate._entry_version({'version': value})

    def test_missing_dependency_and_untrusted_dependency_name_fail(self):
        self.add_package('ldid', '2.1.5', ['evil/tap/openssl'])
        with self.assertRaisesRegex(ValueError, 'trusted core'):
            gate.verify_packaging(self.lock)
        self.add_package('ldid', '2.1.5', ['openssl@3'])
        self.infos['openssl@3'] = {'name': 'openssl@3', 'full_name': 'openssl@3',
                                  'tap': 'homebrew/core', 'installed': []}
        with self.assertRaisesRegex(ValueError, 'active opt keg'):
            gate.verify_packaging(self.lock)

    def test_static_dependency_outside_declared_graph_is_rejected(self):
        binary = str(self.cellar / 'ldid/2.1.5/bin/ldid')
        self.dependencies[binary] = [str(self.cellar / 'xz/5.8.4/bin/xz')]
        with self.assertRaisesRegex(ValueError, 'outside declared runtime closure'):
            gate.verify_packaging(self.lock)

    def test_missing_rpath_and_invalid_signature_are_rejected(self):
        binary = str(self.cellar / 'ldid/2.1.5/bin/ldid')
        self.dependencies[binary] = ['@rpath/missing.dylib']
        with self.assertRaisesRegex(ValueError, 'unresolved @rpath'):
            gate.verify_packaging(self.lock)
        self.dependencies.clear()
        self.bad_signature = True
        with self.assertRaisesRegex(ValueError, 'signature'):
            gate.verify_packaging(self.lock)

    def test_runtime_loader_escape_is_rejected(self):
        self.smoke_extra = '/tmp/injected.dylib'
        with self.assertRaisesRegex(ValueError, 'outside observed dependency closure'):
            gate.verify_packaging(self.lock)

    def test_verify_never_installs_missing_tools(self):
        self.remove_root('ldid')
        with self.assertRaises(ValueError):
            gate.verify_packaging(self.lock)
        self.assertFalse(self.installation_calls())

    def test_wrong_host_is_rejected_before_brew(self):
        for system, arch in (('Linux', 'aarch64'), ('Darwin', 'x86_64')):
            with mock.patch.object(gate.platform, 'system', return_value=system), \
                    mock.patch.object(gate.platform, 'machine', return_value=arch):
                with self.assertRaisesRegex(ValueError, 'native macOS ARM64'):
                    gate.verify_packaging(self.lock)
        self.assertFalse(self.calls)


class InstallationTests(BrewFixture):
    def install(self):
        with mock.patch.dict(os.environ, {'GITHUB_ACTIONS': 'true',
                                         'RUNNER_ENVIRONMENT': 'github-hosted'}):
            gate.install_packaging(self.lock, Path(self.temp.name) / 'unused-cache')

    def test_personal_or_self_hosted_runner_is_denied_without_brew(self):
        for actions, environment in (('', ''), ('true', 'self-hosted'), ('false', 'github-hosted')):
            with mock.patch.dict(os.environ, {'GITHUB_ACTIONS': actions, 'RUNNER_ENVIRONMENT': environment}):
                with self.assertRaisesRegex(ValueError, 'disposable GitHub-hosted'):
                    gate.install_packaging(self.lock, Path('/unused'))
        self.assertFalse(self.calls)

    def test_existing_compatible_roots_are_not_upgraded(self):
        self.infos['make']['versions']['stable'] = '99.0'
        before = copy.deepcopy(self.lock)
        self.install()
        self.assertFalse(self.installation_calls())
        self.assertEqual(self.lock, before)

    def test_missing_root_only_is_installed_from_core(self):
        self.remove_root('ldid', '2.1.6')
        self.install()
        calls = self.installation_calls()
        self.assertEqual(len(calls), 1)
        self.assertEqual(calls[0][1:], ['install', '--formula', '--force-bottle', 'homebrew/core/ldid'])
        for args, env in self.calls:
            self.assertEqual(env['HOMEBREW_NO_AUTO_UPDATE'], '1')
            self.assertEqual(env['HOMEBREW_NO_INSTALL_UPGRADE'], '1')
            self.assertNotIn('uninstall', args)
            self.assertNotIn('upgrade', args)
            self.assertNotIn('update', args)

    def test_all_missing_roots_preflight_before_any_install(self):
        self.remove_root('ldid', '2.1.6')
        self.remove_root('dpkg', '1.24')
        with self.assertRaisesRegex(ValueError, 'outside compatible range: dpkg'):
            self.install()
        self.assertFalse(self.installation_calls())

    def test_existing_incompatible_root_never_gets_replaced(self):
        self.add_package('make', '4.5')
        self.remove_root('ldid', '2.1.6')
        with self.assertRaisesRegex(ValueError, 'outside compatible range: make'):
            self.install()
        self.assertFalse(self.installation_calls())

    def test_missing_root_from_untrusted_tap_never_installs(self):
        self.remove_root('ldid', '2.1.6')
        self.infos['ldid']['tap'] = 'other/tap'
        with self.assertRaisesRegex(ValueError, 'homebrew/core'):
            self.install()
        self.assertFalse(self.installation_calls())


class AdditionalSafetyTests(BrewFixture):
    def test_each_root_range_is_enforced_including_revisions(self):
        for name, bounds in self.lock['compatibility']['packaging'].items():
            gate._root_range(self.lock, name, bounds['min'] + '_9')
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, 'outside compatible range'):
                gate._root_range(self.lock, name, bounds['max_exclusive'])

    def test_brew_symlink_cannot_escape_prefix(self):
        brew = self.prefix / 'bin/brew'
        outside = Path(self.temp.name) / 'other-brew'
        outside.write_text('not executed')
        brew.unlink()
        brew.symlink_to(outside)
        with self.assertRaisesRegex(ValueError, 'trusted native Homebrew'):
            gate.verify_packaging(self.lock)
        self.assertFalse(self.calls)

    def test_dependency_cycles_fail_closed(self):
        self.add_package('ldid', '2.1.5', ['xz'])
        self.add_package('xz', '5.8.4', ['ldid'])
        with self.assertRaisesRegex(ValueError, 'cyclic'):
            gate.verify_packaging(self.lock)

    def test_binary_version_must_match_package_receipt(self):
        original = self.run_fake
        def changed(args, env, check=True):
            proc = original(args, env, check)
            if str(args[0]).endswith('/gmake'):
                proc.stdout = proc.stdout.replace('GNU Make 4.4.1', 'GNU Make 99.0')
            return proc
        with mock.patch.object(gate, '_run', side_effect=changed):
            with self.assertRaisesRegex(ValueError, 'binary version differs'):
                gate.verify_packaging(self.lock)

    def test_macho_mutation_during_smoke_is_rejected(self):
        original = self.run_fake
        binary = self.cellar / 'make/4.4.1/bin/gmake'
        def changed(args, env, check=True):
            proc = original(args, env, check)
            if str(args[0]).endswith('/gmake'):
                binary.write_bytes(binary.read_bytes() + b'changed')
            return proc
        with mock.patch.object(gate, '_run', side_effect=changed):
            with self.assertRaisesRegex(ValueError, 'changed during audit'):
                gate.verify_packaging(self.lock)

    def test_install_detects_implicit_existing_root_modification(self):
        self.remove_root('ldid', '2.1.6')
        original = self.run_fake
        def changed(args, env, check=True):
            proc = original(args, env, check)
            if len(args) > 1 and args[1] == 'install':
                (self.cellar / 'make/4.4.1/.brew/make.rb').write_text('unexpected change')
            return proc
        with mock.patch.object(gate, '_run', side_effect=changed), mock.patch.dict(os.environ, {
                'GITHUB_ACTIONS': 'true', 'RUNNER_ENVIRONMENT': 'github-hosted'}):
            with self.assertRaisesRegex(ValueError, 'unexpectedly modified an existing'):
                gate.install_packaging(self.lock, Path('/unused'))


if __name__ == '__main__':
    unittest.main()
