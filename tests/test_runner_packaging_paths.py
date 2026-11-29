import os
from pathlib import Path
import subprocess
import unittest
from unittest import mock

from test_toolchain import ProjectFixture
from test_compatible_packaging import gate


class PathPriorityTests(ProjectFixture):
    def test_runner_prepends_in_same_order_as_current_process(self):
        output = self.root / 'github-path'
        root, theos, sdk = self.root, self.root/'theos', self.root/'sdks'
        bins = [root/'dpkg/bin', root/'dpkg/libexec/bin']
        with mock.patch.dict(os.environ, {'PATH': '/usr/bin', 'GITHUB_PATH': str(output)}), \
                mock.patch.multiple(self.gate, verify_platform=mock.DEFAULT, checkout=mock.DEFAULT,
                    run=mock.DEFAULT, verify_sources=mock.DEFAULT, install_packaging=mock.DEFAULT,
                    locations=mock.Mock(return_value=(root, theos, sdk)),
                    packaging_bin_paths=mock.Mock(return_value=bins)):
            self.gate.prepare(self.project, self.lock)
            ordered = [str(p) for p in bins + [theos/'bin']]
            self.assertEqual(os.environ['PATH'].split(os.pathsep), ordered + ['/usr/bin'])
            self.assertEqual(list(reversed(output.read_text().splitlines())), ordered)


class DpkgMachSmokeTests(unittest.TestCase):
    def audit(self, banner, image='/bin/bash'):
        packages = {'dpkg': {'keg': '/verified/dpkg', 'dependencies': []}}
        commands = {'dpkg-deb': {'path': '/verified/dpkg/bin/dpkg-deb',
                                 'version': '1.23.12', 'package': 'dpkg'}}
        output = f'dyld[15]: /usr/lib/libSystem.B.dylib\ndyld[15]: {image}\n{banner}\n'
        result = subprocess.CompletedProcess([], 0, stdout=output)
        with mock.patch.object(gate._HELPERS, 'macho_files', return_value=[]), \
                mock.patch.object(gate, '_run', return_value=result):
            return gate._audit(packages, commands, {})['runtime_smoke']['dpkg-deb']

    def test_real_darwin_banner_and_system_child(self):
        a = self.audit('dpkg-deb version 1.23.12 (darwin-arm64)')
        self.assertEqual(a['version'], '1.23.12')
        self.assertIn({'resolved': '/bin/bash', 'system': True}, a['loaded_libraries'])

    def test_bad_version_and_untrusted_wrapper_rejected(self):
        with self.assertRaisesRegex(ValueError, 'version differs'):
            self.audit('dpkg-deb version 1.23.11 (darwin-arm64)')
        self.assertFalse(gate._system_runtime_image('/tmp/bash'))
        self.assertFalse(gate._system_runtime_image('/bin/../tmp/bash'))
