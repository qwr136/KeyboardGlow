import os
import plistlib
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from source_checks import strip_comments

ROOT = Path(__file__).resolve().parent.parent


def source(name):
    return strip_comments((ROOT / name).read_text(encoding='utf-8'))


class KeyboardGlowRegressions(unittest.TestCase):
    def test_native_policy(self):
        cc = shutil.which(os.environ.get('CC', 'cc'))
        if cc is None:
            self.skipTest('Host C compiler is unavailable')
        with tempfile.TemporaryDirectory() as d:
            exe = Path(d) / 'keyboardglow_policy'
            subprocess.run([cc, '-std=c11', '-Wall', '-Wextra', '-Werror', '-I', str(ROOT/'Sources'),
                            str(ROOT/'tests/keyboardglow_policy.c'), '-o', str(exe)], check=True, timeout=60)
            output = subprocess.check_output([str(exe)], text=True, timeout=30)
            self.assertIn('KeyboardGlow native policy passed', output)

    def test_user_controls_match_readers(self):
        spec = plistlib.loads((ROOT/'KeyboardGlowPrefs/Resources/KeyboardGlowRoot.plist').read_bytes())
        rows = [r for r in spec['items'] if 'key' in r]
        self.assertEqual(len(rows), 5)
        allowed = {'enabled': False, 'spaceTitle': '', 'searchColor': '', 'doneColor': '', 'glowEnabled': True}
        reader = source('Hooks/KeyboardGlowMain.xm') + source('Sources/KeyboardGlowConfig.m')
        for row in rows:
            name = row['key']
            self.assertIs(type(row['default']), type(allowed[name]))
            self.assertEqual(row['default'], allowed[name])
            self.assertTrue(row['sfIcon'])
            self.assertRegex(row['accentColor'], r'^#[0-9A-F]{6}$')
            self.assertIn(f'@"{name}"', reader)
        panel = source('KeyboardGlowPrefs/KeyboardGlowRootListController.m')
        self.assertEqual(panel.count('keyboardglow_writePreference('), 1)
        self.assertIn('UIColorPickerViewController', panel)
        self.assertIn('finish(@"")', panel)

    def test_logos_cpp_and_objc_helpers_share_c_linkage(self):
        style = source('Sources/KeyboardGlowStyle.h')
        for function in ('validTitle', 'colorFromHex', 'canPlaceCap'):
            self.assertRegex(style, rf'^FOUNDATION_EXPORT [^;\n]+\bkeyboardglow_{function}\('.replace('^', '(?m)^', 1))

    def test_visual_input_boundary_and_forwarding(self):
        hook = source('Hooks/KeyboardGlowMain.xm')
        self.assertNotRegex(hook, r'\b(insertText|representedString|deleteBackward|inputDelegate|sendEvent|NSLog|NSURLSession)\b')
        for block in re.findall(r'%hook \w+\n(.+?)%end', hook, flags=re.S):
            wrappers = re.split(r'\n(?=- \()', '\n' + block)[1:]
            self.assertTrue(wrappers)
            for method in wrappers:
                self.assertEqual(method.count('%orig'), 1)
        self.assertIn('keyboardglow_knownOrdinaryTraits', hook)
        self.assertIn('@selector(isSecureTextEntry)', hook)
        self.assertIn('keyboardglow_actionMatch(', hook)
        self.assertIn('keyboardglow_applyKeyAppearance(', hook)
        self.assertIn('keyboardglow_showGlow(layout, frame)', hook)
        self.assertIn('keyboardglow_endGlow((UIView *)self, YES)', hook)
        self.assertIn('keyboardglow_endGlow((UIView *)self, NO)', hook)
        self.assertGreaterEqual(hook.count('keyboardglow_ownSignature('), 8)

    def test_owned_layers_are_removable(self):
        ui = source('Sources/KeyboardGlowEffects.m')
        self.assertIn('label.userInteractionEnabled = NO', ui)
        self.assertIn('label.accessibilityElementsHidden = YES', ui)
        self.assertIn('glyph.hidden = YES', ui)
        self.assertIn('keyboardglow_originalGlyph.hidden = NO', ui)
        self.assertIn('insertSublayer:tint above:bg', ui)
        self.assertNotRegex(ui, r'\b(?:glyph|bg)\.contents\s*=')
        self.assertIn('removeFromSuperlayer', ui)
        self.assertIn('pulse.duration = 1.20', ui)
