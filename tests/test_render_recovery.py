import unittest
from pathlib import Path
from source_checks import strip_comments
ROOT=Path(__file__).resolve().parents[1]

def src(path): return strip_comments((ROOT/path).read_text())

class RenderRecoveryTests(unittest.TestCase):
    def test_fallback_success_never_suppresses_real_cap_retry(self):
        hook=src('Hooks/KeyboardGlowMain.xm')
        touch=hook[hook.index('- (void)touchDownWithKey:'):hook.index('- (void)touchUp:')]
        self.assertIn('BOOL capShown=cap && keyboardglow_applyPressedTint(layout,box,&capReason)',touch)
        self.assertIn('if (!capShown) keyboardglow_schedulePressedTintRetry(layout,box,0)',touch)
        self.assertLess(touch.index('if (!capShown)'),touch.index('if (shown)'))
        self.assertIn('keyboardglow_spaceAppearanceState(cap)!=31u',touch)
        retry=hook[hook.index('static void keyboardglow_schedulePressedTintRetry(UIView *layout, KeyboardGlowWeakViewBox *box, NSUInteger attempt) {'):hook.index('static void keyboardglow_afterNativeRelease(UIView *layout) {')]
        self.assertIn('box.keyboardglow_retryScheduled || box.keyboardglow_retryCount>=3',retry)
        self.assertIn('box.keyboardglow_retryCount++',retry)
        self.assertIn('keyboardglow_resolveCurrentCap(strongLayout,box)',retry)
        self.assertIn('keyboardglow_styleCap(view)',retry)
        self.assertIn('pressed-retry-ended',retry)

    def test_release_handoff_cannot_restart_or_revive_closed_touch(self):
        hook=src('Hooks/KeyboardGlowMain.xm')
        config=hook[hook.index('static void keyboardglow_refreshConfiguration(void) {'):hook.index('%group KeyboardGlowLayout')]
        off=config[config.index('if (!keyboardglow_enabled || !keyboardglow_glowEnabled)'):]
        self.assertIn('objc_setAssociatedObject(layout,&keyboardglow_pressedSpaceBoxKey,nil',off)
        valid=hook[hook.index('static BOOL keyboardglow_currentTouchValid'):hook.index('static UIView *keyboardglow_resolveCurrentCap')]
        for item in ('NSThread.isMainThread','==box','box.keyboardglow_plane==keyboardglow_object(layout,@selector(keyplane))','box.keyboardglow_window==layout.window','keyboardglow_presentationGeneration'):
            self.assertIn(item,valid)
        released=hook[hook.index('static BOOL keyboardglow_refreshReleasedCap'):hook.index('static void keyboardglow_refreshPressedCap(UIView *view) {')]
        self.assertIn('box.keyboardglow_releaseDeadline<=CACurrentMediaTime()',released)
        self.assertIn('box.keyboardglow_releaseDeadline,&reason',released)
        touchup=hook[hook.index('- (void)touchUp:'):hook.index('- (void)touchCancelled:')]
        self.assertLess(touchup.index('%orig;'),touchup.index('keyboardglow_afterNativeRelease'))

    def test_effects_preserve_strict_layers_and_report_real_outcome(self):
        effects=src('Sources/KeyboardGlowEffects.m')
        self.assertIn('BOOL keyboardglow_applyKeyAppearanceWithReason',effects)
        for reason in ('appearance-combined-layer','appearance-background-parent','appearance-glyph-parent','appearance-glyph-empty','appearance-layer-order'):
            self.assertIn(reason,effects)
        handoff=effects[effects.index('BOOL keyboardglow_handoffPressedFade'):effects.index('void keyboardglow_fadePressedFallback')]
        for guard in ('remaining<=0','remaining>1.8','bi<ti && ti<gi','keyboardglow_nativeLayoutForKeyView(newKey)!=layout','keyboardglow_fadePressedTintStateUntil(fresh,deadline)'):
            self.assertIn(guard,handoff)
        self.assertNotIn('[layout.layer addSublayer:',handoff)
        self.assertNotIn('addSubview:',handoff)
        self.assertIn('MIN(1.8,remaining)',effects)
