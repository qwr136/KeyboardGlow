import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

class NativeRenderingTests(unittest.TestCase):
    def test_native_context_revalidates_identity_and_safety(self):
        text = (ROOT/'Sources/KeyboardGlowNative.m').read_text()
        for token in ('NSThread.isMainThread', 'keyboardglow_nativeSafeNow(layout)',
                      'keyboardglow_nativeGeneration', 'ctx.keyboardglow_window==layout.window',
                      'keyboardglow_nativeObject(layout,@"keyplane")==ctx.keyboardglow_plane',
                      '@"Space-Key"', 'keyboardglow_ownSignature',
                      'class_replaceMethod', 'cacheKeysForRenderFlags:', 'traitsForKey:onKeyplane:',
                      'keyboardglow_nativeFactoryControlled', 'keyboardglow_nativeInstallFactoryHooks',
                      'keyboardglow_nativeTraitsCopy', 'keyboardglow_nativeFinishTicket', 'copyWithZone:NULL',
                      'com.minis.keyboardglow.space:', 'OBJC_ASSOCIATION_RETAIN_NONATOMIC'):
            self.assertIn(token, text)
        self.assertNotIn('setDisplayString:', text)
        self.assertNotIn('setValue:', text)
        self.assertNotIn('MSHookMemory', text)
        self.assertNotIn('objc_copyClassList', text)
        prepare=text[text.index('static KeyboardGlowNativeTicket *keyboardglow_nativePrepare'):text.index('BOOL keyboardglow_installNativeRendering')]
        self.assertLess(prepare.index('keyboardglow_nativeInstallFactoryHooks(factory)'),
                        prepare.index('keyboardglow_nativeFactoryControlled(factory'))
        for reason in ('native-space-layout-or-safety-rejected','native-space-factory-hook-rejected',
                       'native-space-factory-abi-or-hook-rejected','native-space-display-contents-not-plain',
                       'native-space-traits-copy-rejected','native-space-ticket-ready',
                       'native-space-ticket-rendered','native-space-ticket-not-consumed'):
            self.assertIn(reason,text)
        self.assertIn('KeyboardGlowNativeDiagnostic diagnostic',text)
    def test_active_key_ownership_is_checked_at_each_consumer(self):
        native=(ROOT/'Sources/KeyboardGlowNative.m').read_text()
        hook=(ROOT/'Hooks/KeyboardGlowMain.xm').read_text()
        effects=(ROOT/'Sources/KeyboardGlowEffects.m').read_text()
        owner=native[native.index('static UIView *keyboardglow_nativeActiveView'):native.index('void keyboardglow_nativeBindKey')]
        for token in ('@"activeKeyViews"','@"UIKBKeyplaneView"' if '@"UIKBKeyplaneView"' in owner else '"UIKBKeyplaneView"',
                      'source.window==layout.window','keyboardglow_nativeObject(view,@"key")!=key',
                      'keyboardglow_nativeObject(view,@"keyplane")!=plane','[active count]>64',
                      'queue.count+source.subviews.count>128','match && match!=layout',
                      'convertPoint:point fromView:layout'):
            self.assertIn(token,owner)
        self.assertIn('return keyboardglow_nativeLayoutForKeyView(view);',hook)
        self.assertIn('UIView *cap=keyboardglow_nativeKeyViewForTouch(layout,key,point);',hook)
        self.assertIn('keyboardglow_nativeLayoutForKeyView(keyView)!=layout',effects)
        self.assertIn('owner.keyboardglow_view==layout',hook)
        self.assertIn('box.keyboardglow_touchEnded',hook)
        self.assertIn('keyboardglow_refreshPressedCap((UIView *)self);',hook)

    def test_plain_contents_never_mutates_original(self):
        text = (ROOT/'Sources/KeyboardGlowEffects.m').read_text()
        plain = text[text.index('id keyboardglow_copyPlainDisplayContents'):]
        self.assertIn('object_getClass(original)!=contentsClass', plain)
        self.assertIn('fresh==original', plain)
        self.assertIn('[text length]', plain)
        for token in ('displayPathType', 'displayStringImage', 'secondaryDisplayStrings',
                      'variantDisplayContents', 'forceImageKeycap', 'bundlePathOverride',
                      'fallbackContents', 'keyboardglow_plainAuxiliaryEmpty'):
            self.assertIn(token, plain)
        self.assertIn('objc_msgSend)(fresh,@selector(setDisplayString:)', plain)
        self.assertNotIn('objc_msgSend)(original,@selector(setDisplayString:)', plain)

    def test_uikit_foreign_traits_block_has_no_selector_argument(self):
        fixture=(ROOT/'tests/ui/KeyboardGlowNativeTests.inc').read_text()
        probe=fixture[fixture.index('IMP foreign='):fixture.index('native-disable-mid-draw-finishes-isolated-transaction')]
        self.assertIn('imp_implementationWithBlock(^id(id receiver,id key,id plane)',probe)
        self.assertNotIn('id command',probe)
        self.assertIn('receiver==expectedFactory && key==expectedKey && plane==expectedPlane',probe)
        self.assertIn('foreignCalls==2',probe)
        self.assertIn('imp_removeBlock(foreign)',probe)

    def test_uikit_runner_overlaps_cold_boot_and_records_finite_progress(self):
        runner=(ROOT/'tests/ui/run_simulator.py').read_text()
        self.assertIn('deadline = started + 600',runner)
        self.assertIn("'deadline_seconds': 600",runner)
        self.assertIn("root/'Hooks/KeyboardGlowMain.xm'",runner)
        self.assertIn("root/'Sources/KeyboardGlowEffects.h'",runner)
        self.assertLess(runner.index("run('xcrun', 'simctl', 'boot', udid)"),
                        runner.index("run('xcrun', '--sdk', 'iphonesimulator', 'clang'"))
        self.assertIn("progress_source = container / 'Documents' / (name + '-progress.json')",runner)
        self.assertIn("shutil.copy2(progress_source,output/(name+'-progress.json'))",runner)
        self.assertIn('keyboardglow_uikitWriteProgress();',(ROOT/'tests/ui/KeyboardGlowUIKitTests.m').read_text())
        self.assertNotIn('total deadline exceeded (300 seconds)',runner)
        text=(ROOT/'.github/workflows/build.yml').read_text()
        self.assertLess(text.index('run: sh tests/run_effects_uikit_tests.sh reports/uikit'),
                        text.index('- name: Build Package'))
        self.assertNotIn('continue-on-error',text)

if __name__ == '__main__':
    unittest.main()
