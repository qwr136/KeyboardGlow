import unittest
from pathlib import Path
from source_checks import strip_comments
ROOT=Path(__file__).resolve().parents[1]

def src(path): return strip_comments((ROOT/path).read_text())

class RenderRecoveryTests(unittest.TestCase):
    def test_diagnostics_correlate_touch_and_sample_real_fade_frames_without_content(self):
        hook=src('Hooks/KeyboardGlowMain.xm')
        effects=src('Sources/KeyboardGlowEffects.m')
        self.assertIn('keyboardglow_pendingTouchID',hook)
        self.assertIn('touch-down-before-orig',hook)
        self.assertIn('box.keyboardglow_touchID=pendingTouchID',hook)
        self.assertIn('keyboardglow_traceEvents>=1024',hook)
        self.assertIn('keyboardglow_diagSpaceEvents >= 1024',hook)
        self.assertIn('512 * 1024',hook)
        self.assertNotIn('256 * 1024',hook)
        self.assertIn('layoutState.keyboardglow_pendingTouchID',hook)
        for t in ('0.03,0.12,0.3,0.6,1.0,1.5,1.82','release-frame',
                  'oldTint=','newTint=','fallbackPresentationOpacity',
                  'keyboardglow_normalKeyViewAfterRelease'):
            self.assertIn(t,hook)
        self.assertIn('animationForKey:@"KeyboardGlow.pressed-key-fade"',effects)
        for forbidden in ('insertText','representedString','touch.description','locationInView:'):
            self.assertNotIn(forbidden,hook)

    def test_diagnostic_touch_isolated_during_native_callback_and_release(self):
        hook=src('Hooks/KeyboardGlowMain.xm')
        self.assertIn('nativeLayout.window && keyboardglow_stateSafeNow(nativeState)',hook)
        self.assertIn('layoutState.keyboardglow_pendingTouchID ?: box.keyboardglow_touchID',hook)
        self.assertIn('state.keyboardglow_pendingTouchID ?: box.keyboardglow_touchID',hook)
        self.assertIn('box.keyboardglow_releaseSource=pressedKey',hook)
        self.assertIn('UIView *old=box.keyboardglow_releaseSource;',hook)
        self.assertIn('keyboardglow_pressedEffectMetrics(target,layout,&metrics)',hook)
        self.assertIn('epoch!=keyboardglow_diagnosticEpoch',hook)
        sample=hook[hook.index('static void keyboardglow_sampleReleasedEffect'):hook.index('static void keyboardglow_scheduleReleasedSamples')]
        self.assertLess(sample.index('keyboardglow_currentTouchValid(layout,box)'),sample.index('keyboardglow_normalKeyViewAfterRelease(layout,box)'))

    def test_diagnostic_disabled_path_does_not_enable_sampling(self):
        hook=src('Hooks/KeyboardGlowMain.xm')
        self.assertIn('if (!keyboardglow_diagnosticsEnabled || !NSThread.isMainThread || !layout || !box) return',hook)
        self.assertIn('if (index>=sizeof(times)/sizeof(times[0]) || !keyboardglow_diagnosticsEnabled) return',hook)

    def test_fallback_success_never_suppresses_real_cap_retry(self):
        hook=src('Hooks/KeyboardGlowMain.xm')
        touch=hook[hook.index('- (void)touchDownWithKey:'):hook.index('- (void)touchUp:')]
        self.assertIn('BOOL capShown=cap && keyboardglow_applyPressedTint(layout,box,&capReason)',touch)
        self.assertIn('if (!capShown) keyboardglow_schedulePressedTintRetry(layout,box,0)',touch)
        self.assertLess(touch.index('if (!capShown)'),touch.index('if (shown)'))
        self.assertIn('keyboardglow_spaceAppearanceState(cap)!=31u',touch)
        retry=hook[hook.index('static void keyboardglow_schedulePressedTintRetry(UIView *layout, KeyboardGlowWeakViewBox *box, NSUInteger attempt) {'):hook.index('static void keyboardglow_afterNativeRelease(UIView *layout) {')]
        self.assertIn('box.keyboardglow_retryScheduled || box.keyboardglow_retryCount>=5',retry)
        self.assertIn('static const NSTimeInterval delays[]={0.04,0.10,0.18,0.32,0.50}',retry)
        self.assertIn('box.keyboardglow_retryCount++',retry)
        self.assertIn('keyboardglow_resolveCurrentCap(strongLayout,box)',retry)
        self.assertIn('keyboardglow_styleCap(view)',retry)
        self.assertIn('pressed-retry-ended',retry)

    def test_transient_space_is_reasserted_only_for_current_safe_owner(self):
        hook=src('Hooks/KeyboardGlowMain.xm')
        repair=hook[hook.index('static UIView *keyboardglow_resolveSpaceRepairView'):hook.index('static void keyboardglow_refreshLayout')]
        self.assertIn('static const NSTimeInterval delays[]={0.02,0.06,0.12,0.24,0.42}',repair)
        self.assertIn('keyboardglow_spaceRepairGeneration!=generation',repair)
        self.assertIn('keyboardglow_object(owner,@selector(keyplane))!=strongPlane',repair)
        self.assertIn('keyboardglow_nativeLayoutForKeyView(candidate)!=layout',repair)
        self.assertIn('keyboardglow_styleCap(view)',repair)
        self.assertIn('keyboardglow_spaceAppearanceState(view)==31u',repair)
        self.assertIn('keyboardglow_scheduleSpaceRepair((UIView *)self,key,(UIView *)self,keyboardglow_object((UIView *)self,@selector(keyplane)),0)',hook)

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
        resolve=hook[hook.index('static UIView *keyboardglow_normalKeyViewAfterRelease'):hook.index('static UIView *keyboardglow_resolveCurrentCap')]
        self.assertIn('keyboardglow_normalReleaseGeometryMatches',resolve)
        self.assertIn('keyboardglow_object(candidate,@selector(key))==box.keyboardglow_key',resolve)
        self.assertNotIn('candidate!=box.keyboardglow_view',resolve)
        resolver=hook[hook.index('static UIView *keyboardglow_resolveCurrentCap'):hook.index('static BOOL keyboardglow_refreshReleasedCap')]
        self.assertIn('if (box.keyboardglow_touchEnded) return keyboardglow_normalKeyViewAfterRelease(layout,box)',resolver)
        self.assertLess(resolver.index('if (box.keyboardglow_touchEnded) return keyboardglow_normalKeyViewAfterRelease(layout,box)'),
                        resolver.index('if (!view && !box.keyboardglow_touchEnded) view=box.keyboardglow_view'))
        self.assertNotIn('else if (!CATransform3DIsIdentity(background.transform))',hook[hook.index('static KeyboardGlowLayers *keyboardglow_pressedLayers'):hook.index('static BOOL keyboardglow_recentSafeSpaceContext')])
        touchup=hook[hook.index('- (void)touchUp:'):hook.index('- (void)touchCancelled:')]
        self.assertLess(touchup.index('%orig;'),touchup.index('keyboardglow_afterNativeRelease'))
        self.assertIn('static const double delays[]={0.04,0.12,0.24,0.42,0.68,1.02,1.40}',hook)
        self.assertIn('for (NSUInteger i=0;i<sizeof(delays)/sizeof(delays[0]);i++) dispatch_after',hook)

    def test_pressed_transform_accepts_bounded_axis_aligned_scale_and_rejects_rotation(self):
        effects=src('Sources/KeyboardGlowEffects.m')
        helper=effects[effects.index('static BOOL keyboardglow_axisAlignedTransform'):effects.index('@implementation KeyboardGlowLayers')]
        self.assertIn('t.m11>=0.35 && t.m11<=3.0',helper)
        self.assertIn('t.m22>=0.35 && t.m22<=3.0',helper)
        self.assertIn('fabs(t.m12)<eps',helper)
        self.assertIn('isfinite(values[i])',helper)
        self.assertIn('!keyboardglow_axisAlignedTransform(background.transform)',effects)
        self.assertIn('tint.bounds=background.bounds',effects)
        self.assertIn('tint.position=background.position',effects)
        self.assertIn('tint.transform=background.transform',effects)

    def test_handoff_animation_starts_from_explicit_visible_opacity(self):
        effects=src('Sources/KeyboardGlowEffects.m')
        handoff=effects[effects.index('BOOL keyboardglow_handoffPressedFade'):effects.index('void keyboardglow_fadePressedFallback')]
        self.assertIn('keyboardglow_fadePressedTintStateUntilFrom(fresh,deadline,alpha)',handoff)
        explicit=effects[effects.index('static void keyboardglow_fadePressedTintStateUntilFrom'):effects.index('static void keyboardglow_fadePressedTintStateUntil(')]
        self.assertIn('fade.fromValue=@(visible)',explicit)
        self.assertIn('fade.duration=MIN(1.8,remaining)',explicit)
        self.assertIn('sample>0.01',handoff)

        effects=src('Sources/KeyboardGlowEffects.m')
        handoff=effects[effects.index('BOOL keyboardglow_handoffPressedFade'):effects.index('void keyboardglow_fadePressedFallback')]
        self.assertIn('oldTint.superlayer==oldOwner.layer',handoff)
        self.assertIn('oldOwner.window==layout.window',handoff)
        self.assertIn('if (isfinite(sample) && sample>0.01) alpha=MIN(alpha,sample)',handoff)
        self.assertIn('currentFadeVisible',handoff)
        self.assertIn('CATransform3DEqualToTransform(current.keyboardglow_tint.transform,background.transform)',handoff)

    def test_effects_preserve_strict_layers_and_report_real_outcome(self):
        effects=src('Sources/KeyboardGlowEffects.m')
        self.assertIn('BOOL keyboardglow_applyKeyAppearanceWithReason',effects)
        for reason in ('appearance-combined-layer','appearance-background-parent','appearance-glyph-parent','appearance-glyph-empty','appearance-layer-order'):
            self.assertIn(reason,effects)
        handoff=effects[effects.index('BOOL keyboardglow_handoffPressedFade'):effects.index('void keyboardglow_fadePressedFallback')]
        for guard in ('remaining<=0','remaining>1.8','bi<ti && ti<gi','keyboardglow_nativeLayoutForKeyView(newKey)!=layout','keyboardglow_fadePressedTintStateUntilFrom(fresh,deadline,alpha)'):
            self.assertIn(guard,handoff)
        self.assertNotIn('[layout.layer addSublayer:',handoff)
        self.assertNotIn('addSubview:',handoff)
        self.assertIn('MIN(1.8,remaining)',effects)
