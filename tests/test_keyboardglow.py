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
        self.assertEqual(len(rows), 4)
        allowed = {'enabled': False, 'spaceTitle': '', 'returnColor': '', 'glowEnabled': True}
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
        self.assertIn('keyboardglow_showGlow(layout, frame, pressedColor)', hook)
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
        self.assertIn('release.duration = 0.24', ui)
        self.assertNotIn('pulse.duration = 1.20', ui)
        self.assertIn('tint.shadowRadius = 3.5', ui)
        self.assertIn('colorWithAlphaComponent:0.20', source('Hooks/KeyboardGlowMain.xm'))

    def test_alpha_picker_and_legacy_color_migration(self):
        panel = source('KeyboardGlowPrefs/KeyboardGlowRootListController.m')
        policy = source('Sources/KeyboardGlowPolicy.h')
        style = source('Sources/KeyboardGlowStyle.m')
        prefs = source('Sources/KeyboardGlowPreferences.h')
        self.assertIn('picker.supportsAlpha = YES', panel)
        self.assertIn('(length != 7 && length != 9)', panel)
        self.assertIn('keyboardglow_parseRGBA(', panel)
        self.assertIn('keyboardglow_parseRGBA(', policy)
        self.assertIn('rgba & 0xff', style)
        self.assertIn('removeObjectForKey:@"searchColor"', prefs)
        self.assertIn('removeObjectForKey:@"doneColor"', prefs)
        self.assertIn('keyboardglow_hasValueForKey:@"returnColor"', source('Hooks/KeyboardGlowMain.xm'))

    def test_return_key_action_aliases_and_shared_color(self):
        plist = plistlib.loads((ROOT/'KeyboardGlowPrefs/Resources/KeyboardGlowRoot.plist').read_bytes())
        keyed = [row['key'] for row in plist['items'] if 'key' in row]
        self.assertIn('returnColor', keyed)
        self.assertNotIn('searchColor', keyed)
        self.assertNotIn('doneColor', keyed)
        hook = source('Hooks/KeyboardGlowMain.xm')
        self.assertIn('UIReturnKeySearch, UIReturnKeySend, UIReturnKeyDone', hook)
        self.assertIn('if (role) color = keyboardglow_returnColor', hook)
        native = source('tests/keyboardglow_policy.c')
        self.assertIn('keyboardglow_actionMatch(21, 6, 6, true, 6, 7, 9) == 1', native)
        self.assertIn('keyboardglow_actionMatch(21, 7, 7, true, 6, 7, 9) == 1', native)
        self.assertIn('keyboardglow_actionMatch(21, 9, 9, true, 6, 7, 9) == 1', native)

    def test_press_redraw_reapplies_custom_space_after_orig(self):
        hook = source('Hooks/KeyboardGlowMain.xm')
        start = hook.index('- (void)updateForKeyplane:(id)plane key:(id)key')
        end = hook.index('%end', start)
        body = hook[start:end]
        self.assertEqual(body.count('%orig'), 1)
        self.assertLess(body.index('%orig'), body.index('keyboardglow_styleCap((UIView *)self)'))
        prepare = hook.index('- (void)prepareForDisplay')
        endPrepare = hook.index('%end', prepare)
        self.assertLess(hook.index('%orig', prepare, endPrepare),
                        hook.index('keyboardglow_styleCap((UIView *)self)', prepare, endPrepare))

    def test_cross_app_shared_snapshot_is_seeded_and_refreshed(self):
        paths = source('Sources/KeyboardGlowPaths.h')
        prefs = source('Sources/KeyboardGlowPreferences.h')
        hook = source('Hooks/KeyboardGlowMain.xm')
        postinst = (ROOT/'layout/DEBIAN/postinst').read_text(encoding='utf-8')
        snapshot = plistlib.loads((ROOT/'layout/Library/KeyboardGlow/seed.plist').read_bytes())
        self.assertIn('keyboardglow_resourcePath(@"/Library/KeyboardGlow/shared.plist")', paths)
        self.assertLess(prefs.index('keyboardglow_sharedSnapshotPath()'), prefs.index('keyboardglow_preferencesPath()'))
        self.assertIn('keyboardglow_writeSharedSnapshot(values, &localError)', prefs)
        self.assertIn('NSFilePosixPermissions:@0777', prefs)
        self.assertIn('chmod(path.fileSystemRepresentation, 0644)', prefs)
        self.assertEqual(snapshot['_keyboardglowSnapshotFormat'], 1)
        self.assertEqual(snapshot['preferences'], {})
        self.assertIn('${JB_ROOT_PATH:-}', postinst)
        self.assertIn('chmod 0777 "$DIR"', postinst)
        self.assertIn('cp "$PREFS" "$SNAPSHOT"', postinst)
        self.assertIn('keyboardglow_reload]', hook)
        self.assertIn('keyboardglow_scheduleInstallRetries();', hook)

    def test_random_key_color_is_cached_and_shared_with_press_glow(self):
        hook = source('Hooks/KeyboardGlowMain.xm')
        effects = source('Sources/KeyboardGlowEffects.m')
        self.assertIn('arc4random_uniform(36000)', hook)
        self.assertIn('objc_getAssociatedObject(keyView, &keyboardglow_randomColorKey)', hook)
        self.assertIn('objc_setAssociatedObject(keyView, &keyboardglow_randomColorKey, color', hook)
        self.assertIn('keyboardglow_randomColorKey, color', hook)
        self.assertIn('keyboardglow_colorForKey(key, view)', hook)
        self.assertIn('keyboardglow_colorForKey(key, pressedKeyView)', hook)
        self.assertIn('keyboardglow_showGlow(layout, frame, pressedColor)', hook)
        self.assertIn('keyboardglow_randomColorCache()', hook)
        self.assertIn('identity = [@"name:" stringByAppendingString:keyName]', hook)
        self.assertIn('keyboardglow_randomColorKey, color', hook)
        self.assertIn('glow.fillColor = [tint colorWithAlphaComponent:0.32].CGColor', effects)
        self.assertIn('glow.shadowColor = tint.CGColor', effects)
        self.assertIn('release.duration = 0.24', effects)
        self.assertIn('current.unsignedIntegerValue == generation', effects)

    def test_postinst_preserves_shared_configuration_and_sets_permissions(self):
        import os
        import stat
        import subprocess
        with tempfile.TemporaryDirectory() as d:
            root = Path(d) / '.jbroot-test'
            shared = root/'Library/KeyboardGlow/shared.plist'
            seed = root/'Library/KeyboardGlow/seed.plist'
            shared.parent.mkdir(parents=True)
            seed.write_bytes((ROOT/'layout/Library/KeyboardGlow/seed.plist').read_bytes())
            marker = b'old-user-snapshot-must-survive-upgrade'
            shared.write_bytes(marker)
            shared.parent.chmod(0o755)
            subprocess.run(['/bin/sh', str(ROOT/'layout/DEBIAN/postinst')],
                           env={**os.environ, 'JB_ROOT_PATH':str(root)},
                           check=True, timeout=20)
            self.assertEqual(shared.read_bytes(), marker)
            self.assertEqual(stat.S_IMODE(shared.parent.stat().st_mode), 0o777)
            self.assertEqual(stat.S_IMODE(shared.stat().st_mode), 0o644)
            self.assertFalse(seed.exists())

            fresh = Path(d) / '.jbroot-fresh'
            fresh_dir = fresh/'Library/KeyboardGlow'
            fresh_dir.mkdir(parents=True)
            shutil.copy(ROOT/'layout/Library/KeyboardGlow/seed.plist', fresh_dir/'seed.plist')
            subprocess.run(['/bin/sh', str(ROOT/'layout/DEBIAN/postinst')],
                           env={**os.environ, 'JB_ROOT_PATH':str(fresh)},
                           check=True, timeout=20)
            initial = plistlib.loads((fresh_dir/'shared.plist').read_bytes())
            self.assertEqual(initial['_keyboardglowSnapshotFormat'], 1)
            self.assertEqual(initial['preferences'], {})
            self.assertFalse((fresh_dir/'seed.plist').exists())
