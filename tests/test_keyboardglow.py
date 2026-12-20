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
        self.assertEqual(len(rows), 6)
        allowed = {'enabled': False, 'spaceTitle': '', 'returnColor': '', 'glowEnabled': True, 'randomRestKeysEnabled': False, 'diagnosticsEnabled':False}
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
        self.assertIn('keyboardglow_applyPressedTint(layout,box,&capReason)', hook)
        self.assertIn('keyboardglow_fadePressedKey(pressedKey)', hook)
        self.assertIn('keyboardglow_fadeLatestPressedKey(layout)', hook)
        self.assertIn('void keyboardglow_endGlow(UIView *layout, BOOL clearAll)', source('Sources/KeyboardGlowEffects.m'))
        self.assertIn('BOOL keyboardglow_showPressedKey(UIView *layout, UIView *keyView,', source('Sources/KeyboardGlowEffects.m'))
        self.assertGreaterEqual(hook.count('keyboardglow_ownSignature('), 8)

    def test_owned_layers_are_removable(self):
        ui = source('Sources/KeyboardGlowEffects.m')
        self.assertIn('label.userInteractionEnabled = NO', ui)
        self.assertIn('label.accessibilityElementsHidden = YES', ui)
        self.assertIn('glyph.hidden = YES', ui)
        self.assertIn('for (CALayer *glyph in a.keyboardglow_hiddenGlyphs.allObjects) glyph.hidden = NO', ui)
        self.assertIn('removeFromSuperlayer', ui)
        self.assertIn('KeyboardGlow.pressed-key-background', ui)
        self.assertIn('mask.contents=background.contents', ui)
        self.assertIn('[root insertSublayer:tint above:background]', ui)
        self.assertIn('fade.duration=MIN(1.8,remaining)', ui)
        self.assertIn('fadePressedTintStateUntilFrom',ui)
        self.assertIn('while (set.keyboardglow_active.count>=8)', ui)
        self.assertIn('void keyboardglow_fadePressedKey(UIView *keyView)', ui)
        self.assertNotIn('KeyboardGlow.contour-wave', ui)
        self.assertNotIn('KeyboardGlow.contour-line', ui)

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
        self.assertIn('keyboardglow_hasValueForKey:@"returnColor"', source('Hooks/KeyboardGlowMain.xm'))
        self.assertIn('stored[@"searchColor"]', panel)
        self.assertIn('stored[@"doneColor"]', panel)
        self.assertNotIn('removeObjectForKey:@"searchColor"', prefs)
        self.assertNotIn('removeObjectForKey:@"doneColor"', prefs)

    def test_return_key_action_aliases_and_shared_color(self):
        plist = plistlib.loads((ROOT/'KeyboardGlowPrefs/Resources/KeyboardGlowRoot.plist').read_bytes())
        keyed = [row['key'] for row in plist['items'] if 'key' in row]
        self.assertIn('returnColor', keyed)
        self.assertNotIn('searchColor', keyed)
        self.assertNotIn('doneColor', keyed)
        hook = source('Hooks/KeyboardGlowMain.xm')
        self.assertIn('UIReturnKeySearch, UIReturnKeySend, UIReturnKeyDone', hook)
        self.assertIn('else if (isReturn && keyboardglow_returnColor)', hook)
        self.assertIn('objc_setAssociatedObject(view, &keyboardglow_effectiveColorKey, color', hook)
        self.assertNotIn('keyboardglow_returnColor;', hook[hook.index('- (void)touchDownWithKey:'):hook.index('- (void)touchUp:')])
        self.assertIn('keyboardglow_diagRole("key-touch"', hook)
        self.assertIn('keyboardglow_randomKeyColor()', hook[hook.index('- (void)touchDownWithKey:'):hook.index('- (void)touchUp:')])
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
        self.assertIn('keyboardglow_scheduleKeyRestyle((UIView *)self)', body)
        self.assertIn('keyboardglow_preserveSpaceLabelForRedraw((UIView *)self)', body)
        self.assertIn('if (!keepSpaceTitle) keyboardglow_restoreKey((UIView *)self)', body)
        self.assertLess(body.index('%orig'), body.index('keyboardglow_scheduleKeyRestyle((UIView *)self)'))
        schedule = hook[hook.index('static void keyboardglow_scheduleKeyRestyle'):hook.index('static void keyboardglow_refreshLayout')]
        self.assertIn('dispatch_async(dispatch_get_main_queue()', schedule)
        self.assertIn('keyboardglow_styleCap(strongView)', schedule)
        prepare = hook.index('- (void)prepareForDisplay')
        endPrepare = hook.index('%end', prepare)
        self.assertLess(hook.index('%orig', prepare, endPrepare),
                        hook.index('keyboardglow_styleCap((UIView *)self)', prepare, endPrepare))

    def test_transient_space_detach_keeps_only_recent_same_key_title(self):
        hook = source('Hooks/KeyboardGlowMain.xm')
        style = hook[hook.index('static void keyboardglow_styleCap'):hook.index('static void keyboardglow_scheduleKeyRestyle')]
        unsafe = style[style.index('if (!keyboardglow_stateSafeNow(state))'):style.index('if (namedSpace && keyboardglow_stateSafeNow(state)')]
        self.assertIn('layout==nil || (state && state.keyboardglow_transientSafe)', unsafe)
        self.assertLess(unsafe.index('keyboardglow_preserveDetachedTransientSpace(view,key,layout)'),
                        unsafe.index('keyboardglow_restoreKey(view)'))
        carry = hook[hook.index('static BOOL keyboardglow_preserveDetachedTransientSpace'):hook.index('static BOOL keyboardglow_actionKey')]
        for token in ('view.window', 'last.keyboardglow_window!=view.window',
                      'last.keyboardglow_key!=key', 'last.keyboardglow_spacePresentationGeneration!=lastState.keyboardglow_presentationGeneration',
                      'currentLayout && currentLayout!=lastLayout', 'candidate!=lastLayout',
                      'keyboardglow_safeTime)>3.0', 'keyboardglow_preserveSpaceLabelForRedraw(view)',
                      'clearAll=window==nil'):
            self.assertIn(token, carry)
        self.assertIn('keyboardglow_clearRecentSafeSpaceContexts(layout)', hook)
        self.assertIn('state.keyboardglow_presentationGeneration++', hook)
        transient = hook[hook.index('static BOOL keyboardglow_transientOrdinaryTraits(id traits, UIView *layout, KeyboardGlowLayoutState *state) {'):hook.index('static UIView *keyboardglow_layoutOf(UIView *view) {')]
        self.assertIn('state.keyboardglow_lastSafeSpaceView!=layout', transient)
        self.assertIn('state.keyboardglow_lastSafeSpaceGeneration!=state.keyboardglow_presentationGeneration', transient)
        self.assertIn('traits,kind)==state.keyboardglow_lastSafeKeyboardType', transient)
        show = hook[hook.index('- (void)showKeyboardWithInputMode:'):hook.index('- (void)_setReturnKeyEnabled:')]
        self.assertIn('if (!transientSafe)', show)
        self.assertIn('state.keyboardglow_presentationGeneration++', show)
        self.assertIn('state.keyboardglow_lastSafeSpaceGeneration=state.keyboardglow_presentationGeneration', show)
        detached = hook[hook.index('- (void)didMoveToWindow'):hook.index('%end', hook.index('- (void)didMoveToWindow'))]
        self.assertIn('state.keyboardglow_presentationGeneration++', detached)
        self.assertIn('keyboardglow_clearRecentSafeSpaceContexts(layout)', detached)
        ctor = hook[hook.index('%ctor'):]

        self.assertNotIn('keyboardglow_tryInstallKeyboardHooks();', ctor)
        self.assertIn('keyboardglow_scheduleInstallRetries();', ctor)
        installer = hook[hook.index('static void keyboardglow_tryInstallKeyboardHooks(void) {'):hook.index('static void keyboardglow_scheduleInstallRetries(void) {')]
        self.assertLess(installer.index('if (!layout || !keyView || !tree'), installer.index('keyboardglow_installNativeRendering('))
        self.assertNotIn('objc_copyClassList', hook)
        latch=hook[hook.index('static BOOL keyboardglow_spaceTouchActive'):hook.index('static UIView *keyboardglow_layoutOf(UIView *view) {')]
        self.assertIn('keyboardglow_stateSafeNow(keyboardglow_state(layout))', latch)
        self.assertIn('state.keyboardglow_spaceTouchGeneration==state.keyboardglow_presentationGeneration', latch)
        self.assertIn('keyboardglow_preserveSpaceLabelForRedraw(view)', latch)
        self.assertIn('keyboardglow_spaceTouchActive && state.keyboardglow_spaceTouchWindow==layout.window', latch)
        self.assertIn('keyboardglow_endSpaceTouch((UIView *)self);', hook)
        self.assertIn('keyboardglow_beginSpaceTouch(nativeLayout,key);', hook)
        touchdown=hook[hook.index('- (void)touchDownWithKey:'):hook.index('- (void)touchUp:')]
        self.assertLess(touchdown.index('keyboardglow_beginSpaceTouch(nativeLayout,key);'),touchdown.index('%orig;'))
        show = hook[hook.index('- (void)showKeyboardWithInputMode:'):hook.index('- (void)_setReturnKeyEnabled:')]
        self.assertIn('if (!transientSafe)',show)
        self.assertIn('keyboardglow_endSpaceTouch(layout)',show)
        styler=hook[hook.index('static void keyboardglow_styleCap'):hook.index('static void keyboardglow_scheduleKeyRestyle')]
        self.assertIn('if (touchLatched)', styler)
        self.assertIn('keyboardglow_applyKeyAppearance(view,fresh,keyboardglow_spaceTitle,effectiveColor)', styler)
        native=hook[hook.index('static BOOL keyboardglow_nativeLayoutSafeNow(UIView *layout) {'):hook.index('static void keyboardglow_tryInstallKeyboardHooks(void) {')]
        self.assertIn('state.keyboardglow_spaceTouchActive', native)
        self.assertIn('state.keyboardglow_spaceTouchGeneration==state.keyboardglow_presentationGeneration', native)
        self.assertIn('keyboardglow_spaceTitle.length>0', native)
        touch=hook[hook.index('- (void)touchUp:'):hook.index('%end',hook.index('- (void)touchUp:'))]
        self.assertLess(touch.index('%orig;'),touch.index('keyboardglow_endSpaceTouch'))

    def test_cross_app_shared_snapshot_is_seeded_and_refreshed(self):
        paths = source('Sources/KeyboardGlowPaths.h')
        prefs = source('Sources/KeyboardGlowPreferences.h')
        hook = source('Hooks/KeyboardGlowMain.xm')
        seed = plistlib.loads((ROOT/'layout/Library/KeyboardGlow/seed.plist').read_bytes())
        self.assertIn('keyboardglow_resourcePath(@"/Library/KeyboardGlow/shared.plist")', paths)
        self.assertLess(prefs.index('keyboardglow_sharedSnapshotPath()'), prefs.index('keyboardglow_preferencesPath()'))
        self.assertIn('keyboardglow_writeSharedSnapshot(values, &localError)', prefs)
        self.assertIn('NSFilePosixPermissions:@0777', prefs)
        self.assertIn('chmod(path.fileSystemRepresentation, 0644)', prefs)
        self.assertEqual(seed['_keyboardglowSnapshotFormat'], 1)
        self.assertEqual(seed['preferences'], {})
        self.assertIn('keyboardglow_reload]', hook)
        self.assertIn('keyboardglow_scheduleInstallRetries();', hook)

    def test_static_five_key_random_colors_have_independent_off_default(self):
        hook = source('Hooks/KeyboardGlowMain.xm')
        plist = plistlib.loads((ROOT/'KeyboardGlowPrefs/Resources/KeyboardGlowRoot.plist').read_bytes())
        row, = [r for r in plist['items'] if r.get('key') == 'randomRestKeysEnabled']
        self.assertIs(row['default'], False)
        self.assertIn('keyboardglow_randomKeysEnabled', hook)
        self.assertIn('keyboardglow_randomKeysEnabled ? keyboardglow_colorForKey(key, view) : nil', hook)
        self.assertIn('keyboardglow_restKeyRole(key, state)', hook)
        policy = source('Sources/KeyboardGlowPolicy.h')
        for role in ('SHIFT','NUMBER','SPACE','DELETE','RETURN'):
            self.assertIn('KEYBOARDGLOW_REST_' + role, policy)
        style = hook[hook.index('static void keyboardglow_styleCap'):hook.index('static void keyboardglow_refreshLayout')]
        self.assertIn('if (!role)', style)
        self.assertIn('if (isSpace && keyboardglow_spaceTitle.length)', style)
        self.assertIn('else if (isReturn && keyboardglow_returnColor)', style)
        self.assertIn('if (!title && !color)', style)

    def test_diagnostics_are_opt_in_and_content_free(self):
        plist = plistlib.loads((ROOT/'KeyboardGlowPrefs/Resources/KeyboardGlowRoot.plist').read_bytes())
        rows = [row for row in plist['items'] if row.get('key') == 'diagnosticsEnabled']
        self.assertEqual(len(rows), 1)
        self.assertIs(rows[0]['default'], False)
        hook = source('Hooks/KeyboardGlowMain.xm')
        self.assertIn('diagnosticsEnabled', hook)
        self.assertIn('os_log_create("com.minis.keyboardglow", "diagnostic")', hook)
        self.assertIn('host=%{public}s', hook)
        self.assertIn('keyboard-layout', hook)
        self.assertIn('keyboard-touch', hook)
        self.assertIn('hook-signature', hook)
        self.assertIn('touch-effect', hook)
        self.assertNotIn('touch.description', hook)
        self.assertNotRegex(hook, r'\b(insertText|representedString|deleteBackward|event\.allTouches|locationInView:)\b')

    def test_space_text_diagnostics_are_stage_limited_and_content_free(self):
        hook = source('Hooks/KeyboardGlowMain.xm')
        effects = source('Sources/KeyboardGlowEffects.m')
        diagnostic = hook[hook.index('static void keyboardglow_diagSpaceView'):hook.index('static void keyboardglow_diagRole')]
        self.assertNotIn('keyboardglow_diagSpaceEvents >= 96',hook)
        self.assertIn('keyboardglow_diagSpaceEvents >= 1024',hook)
        self.assertIn('@synchronized([KeyboardGlowLayoutState class])', hook)
        self.assertIn('space-render', diagnostic)
        self.assertIn('touch-down-before-orig',hook)
        self.assertIn('release-frame',hook)
        self.assertIn('touch-down-before-orig',hook)
        self.assertIn('release-frame',hook)
        self.assertIn('keyModelOpacity',effects)
        self.assertIn('keyboardglow_appendDiagnosticFile(event, bundleID, detail)', hook)
        self.assertIn('O_APPEND', hook)
        self.assertNotIn('128 * 1024', hook)
        self.assertNotRegex(diagnostic, r'\.text|displayString|description')
        for stage in ('keyplane-before-orig','keyplane-after-orig','style-after-call','style-after-transient-traits-rebuild','next-main-turn','touch-down','touch-up-before-restore','retain-space-during-transient-detach'):
            self.assertIn(stage, hook)
        self.assertIn('sameSafeContext', hook)
        self.assertIn('retain-space-during-transient-traits', hook)
        self.assertIn('&keyboardglow_lastSafeLayoutKey', hook)
        self.assertIn('keyboardglow_endGlow(layout, YES)', hook)
        state = effects[effects.index('unsigned keyboardglow_spaceAppearanceState'):effects.index('BOOL keyboardglow_preserveSpaceLabelForRedraw')]
        for bit in ('1u','2u','4u','8u','16u'):
            self.assertIn(f'state |= {bit}', state)
        preserve = effects[effects.index('BOOL keyboardglow_preserveSpaceLabelForRedraw'):effects.index('static void keyboardglow_clearTitle')]
        self.assertIn('label.superview != keyView', preserve)
        self.assertIn('glyph.hidden = YES', preserve)
        self.assertNotIn('label.text', preserve)

    def test_static_random_keys_are_exact_five(self):
        policy = source('Sources/KeyboardGlowPolicy.h')
        hook = source('Hooks/KeyboardGlowMain.xm')
        native = source('tests/keyboardglow_policy.c')
        for role in ('SHIFT','NUMBER','SPACE','DELETE','RETURN','NONE'):
            self.assertIn('KEYBOARDGLOW_REST_' + role, policy)
            self.assertIn('keyboardglow_restingRole(', native)
        self.assertIn('keyboardglow_restKeyRole(key, state)', hook)
        self.assertIn('keyboardglow_keyHasName(key, @[@"Delete-Key", @"Backspace-Key", @"Delete", @"Backspace"])', hook)
        self.assertNotIn('BOOL isDelete = type == 3', hook)
        self.assertNotIn('displayType == 3 || isDelete', policy)
        self.assertIn('if (!role)', hook)
        self.assertIn('[keyTint colorWithAlphaComponent:0.20]', hook)

    def test_random_key_color_is_cached_and_shared_with_press_glow(self):
        hook = source('Hooks/KeyboardGlowMain.xm')
        effects = source('Sources/KeyboardGlowEffects.m')
        self.assertIn('arc4random_uniform(36000)', hook)
        self.assertIn('objc_getAssociatedObject(keyView, &keyboardglow_randomColorKey)', hook)
        self.assertIn('keyboardglow_colorForKey(key, view)', hook)
        touch = hook[hook.index('- (void)touchDownWithKey:'):hook.index('- (void)touchUp:')]
        self.assertIn('keyboardglow_randomKeyColor()', touch)
        self.assertIn('keyboardglow_applyPressedTint(layout,box,&capReason)', touch)
        self.assertIn('keyboardglow_randomColorCache()', hook)
        self.assertIn('identity = [@"name:" stringByAppendingString:keyName]', hook)
        self.assertIn('pressed-key-background-changed; release-fade=1.8s', hook)
        helper = hook[hook.index('static KeyboardGlowLayers *keyboardglow_pressedLayers'):hook.index('static BOOL keyboardglow_actionKey')]
        self.assertIn('keyboardglow_layerForFlag(keyView,1)', helper)
        self.assertIn('keyboardglow_layerForFlag(keyView,4)', helper)
        self.assertIn('layers.keyboardglow_separate=5', helper)
        self.assertIn('pressed-key-color-skipped reason=%s; retry=%s', touch)
        self.assertIn('willRetry ? "bounded-main-queue" : "none-no-keyview"', touch)
        self.assertIn('keyboardglow_pressedLayers(keyView,reason)', hook)
        self.assertIn('pressed-key-color-retry-pending', hook)
        self.assertIn('pressed-key-color-retry-exhausted', hook)
        self.assertIn('keyboardglow_schedulePressedTintRetry(layout,box,0)', touch)
        self.assertIn('static const NSTimeInterval delays[]={0.04,0.10,0.18,0.32,0.50}', hook)
        self.assertIn('touchEnded', hook)
        self.assertIn('keyboardglow_handoffPressedFade(layout,box.keyboardglow_view,view,layers,', hook)
        self.assertIn('[view isDescendantOfView:layout]', hook)
        self.assertIn('sameSafeContext', hook)
        self.assertIn('keyboardglow_safeTime)<=3.0', hook)
        self.assertIn('fade.duration=MIN(1.8,remaining)', effects)
        self.assertNotIn('maximumFadeDuration',effects)
        self.assertIn('pressed-key-frame-fallback-applied', hook)
        self.assertIn('keyboardglow_showPressedFrame(layout,box.keyboardglow_frameInLayout,box.keyboardglow_color,&layerReason)', hook)
        self.assertNotIn('CGRectInset(rect,inset,inset)', hook)
        self.assertIn('keyboardglow_nativeGeometry(key,layout,point', hook)
        self.assertIn('keyboardglow_showPressedGeometry(layout,box.keyboardglow_frameInLayout,nativeRadius,nativeCorners', hook)
        self.assertIn('CGRectContainsPoint(rect,point)', hook)
        self.assertIn('willRetry ? "bounded-main-queue" : "none-no-keyview"', touch)
        fallback = effects[effects.index('BOOL keyboardglow_showPressedFrame'):effects.index('static void keyboardglow_fadePressedTintState')]
        self.assertIn('tint.opacity = 0.42', fallback)
        self.assertIn('byRoundingCorners:corners', fallback)
        self.assertIn('cornerRadii:CGSizeMake(radius,radius)', fallback)
        self.assertIn('keyboardglow_resourcePath(@"/Library/KeyboardGlow/diagnostics.log")', source('Sources/KeyboardGlowPaths.h'))
        self.assertNotIn('keyboardglow_showGlow(', effects)
        self.assertNotIn('keyboardglow_showGlow(', effects)

    def test_diagnostic_file_is_shared_bounded_and_exportable(self):
        paths = source('Sources/KeyboardGlowPaths.h')
        hook = source('Hooks/KeyboardGlowMain.xm')
        plist = plistlib.loads((ROOT/'KeyboardGlowPrefs/Resources/KeyboardGlowRoot.plist').read_bytes())
        button, = [row for row in plist['items'] if row.get('cell') == 'PSButtonCell']
        self.assertEqual(button['action'], 'keyboardglow_exportDiagnosticLog:')
        self.assertFalse(any(row.get('id') == 'keyboardglow_diagnosticLogPath' for row in plist['items']))
        self.assertIn('keyboardglow_resourcePath(@"/Library/KeyboardGlow/diagnostics.log")', paths)
        self.assertIn('open(path.fileSystemRepresentation, O_WRONLY | O_CREAT | O_APPEND, 0666)', hook)
        self.assertIn('flock(fd, LOCK_EX)', hook)
        self.assertIn('ftruncate(fd, 0)', hook)
        self.assertIn('512 * 1024', hook)
        self.assertNotIn('128 * 1024', hook)
        panel = source('KeyboardGlowPrefs/KeyboardGlowRootListController.m')
        self.assertIn('keyboardglow_exportDiagnosticLog:(PSSpecifier *)specifier', panel)
        self.assertIn('UIActivityViewController', panel)
        self.assertIn('fileURLWithPath:path', panel)

    def test_shared_directory_permissions_are_staged_not_postinst_dependent(self):
        makefile = (ROOT/'Makefile').read_text(encoding='utf-8')
        self.assertIn('internal-stage::', makefile)
        self.assertIn('chmod 0777 "$(THEOS_STAGING_DIR)/Library/KeyboardGlow"', makefile)
        self.assertNotIn('after-stage::', makefile)
        self.assertTrue((ROOT/'layout/Library/KeyboardGlow/seed.plist').is_file())
        self.assertFalse((ROOT/'layout/DEBIAN/postinst').exists())
        paths = source('Sources/KeyboardGlowPaths.h')
        prefs = source('Sources/KeyboardGlowPreferences.h')
        controller = source('KeyboardGlowPrefs/KeyboardGlowRootListController.m')
        self.assertIn('keyboardglow_resourcePath(@"/Library/KeyboardGlow/shared.plist")', paths)
        self.assertIn('keyboardglow_seedSharedSnapshotIfNeeded(&snapshotError)', controller)
        self.assertIn('chmod(path.fileSystemRepresentation, 0644)', prefs)
        self.assertIn('NSFileProtectionKey:NSFileProtectionNone', prefs)
