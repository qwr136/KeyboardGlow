// Real UIKit regression for current-key retry inputs and fixed-deadline release handoff.
static void keyboardglow_uikitLater(NSTimeInterval seconds, dispatch_block_t body);
static void keyboardglow_uikitRecoveryCases(void) {
    keyboardglow_uikitCase(@"appearance-reports-real-reject-and-late-ready", ^{
        keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *f=keyboardglow_uikitFixture();
        const char *reason=NULL; id image=f.layers.keyboardglow_glyph.contents;
        f.layers.keyboardglow_glyph.contents=nil;
        keyboardglow_uikitCheck(!keyboardglow_applyKeyAppearanceWithReason(f.key,f.layers,@"Custom",nil,&reason) &&
            !strcmp(reason,"appearance-glyph-empty") && !(keyboardglow_spaceAppearanceState(f.key)&1),@"void attempt is not mistaken for successful title");
        f.layers.keyboardglow_glyph.contents=image;
        keyboardglow_uikitCheck(keyboardglow_applyKeyAppearanceWithReason(f.key,f.layers,@"Custom",nil,&reason) &&
            !strcmp(reason,"appearance-applied") && keyboardglow_spaceAppearanceState(f.key)==31u,@"same key succeeds when actual glyph becomes ready");
        f.layers.keyboardglow_glyph=f.layers.keyboardglow_background;
        keyboardglow_uikitCheck(!keyboardglow_applyKeyAppearanceWithReason(f.key,f.layers,@"Custom",nil,&reason) &&
            !strcmp(reason,"appearance-combined-layer"),@"combined representation still rejected with exact reason");
    });
    keyboardglow_uikitCase(@"release-handoff-preserves-remaining-deadline-and-original-glyph", ^{
        keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *active=keyboardglow_uikitFixture();
        keyboardglow_showPressedKey(layout,active.key,active.layers,UIColor.redColor,NULL);
        CALayer *previous=keyboardglow_uikitNamed(active.key.layer,@"KeyboardGlow.pressed-key-background");
        keyboardglow_fadePressedKey(active.key); [active.key removeFromSuperview];
        KeyboardGlowUIKitKGFixture *rest=keyboardglow_uikitFixture();
        CFTimeInterval deadline=CACurrentMediaTime()+1.2; const char *reason=NULL;
        keyboardglow_uikitCheck(keyboardglow_handoffPressedFade(layout,active.key,rest.key,rest.layers,UIColor.redColor,deadline,&reason),@"detached active view hands only color to live idle key");
        CALayer *current=keyboardglow_uikitNamed(rest.key.layer,@"KeyboardGlow.pressed-key-background");
        CABasicAnimation *animation=(id)[current animationForKey:@"KeyboardGlow.pressed-key-fade"];
        keyboardglow_uikitCheck(!previous.superlayer && current.superlayer==rest.key.layer && animation &&
            animation.duration>1.1 && animation.duration<=1.2 && [animation.fromValue floatValue]<0.62 &&
            current.opacity==0,@"handoff neither restarts 1.8 seconds nor leaves both layers");
        NSArray *order=rest.key.layer.sublayers;
        keyboardglow_uikitCheck([order indexOfObject:current]>[order indexOfObject:rest.layers.keyboardglow_background] &&
            [order indexOfObject:current]<[order indexOfObject:rest.layers.keyboardglow_glyph] &&
            !rest.layers.keyboardglow_glyph.hidden,@"color stays below real current glyph, no window overlay");
        keyboardglow_uikitCheck(keyboardglow_handoffPressedFade(layout,rest.key,rest.key,rest.layers,UIColor.redColor,deadline,&reason) &&
            !strcmp(reason,"fade-same-target-retained") && current==keyboardglow_uikitNamed(rest.key.layer,@"KeyboardGlow.pressed-key-background"),@"repeat redraw does not recreate or restart fade");
        keyboardglow_endGlow(layout,YES); keyboardglow_uikitCheck(!current.superlayer,@"disable removes transferred tint");
    });
    keyboardglow_uikitCase(@"release-handoff-rejects-expired-offwindow-and-combined", ^{
        keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *f=keyboardglow_uikitFixture(); const char *reason=NULL;
        keyboardglow_uikitCheck(!keyboardglow_handoffPressedFade(layout,nil,f.key,f.layers,UIColor.redColor,CACurrentMediaTime()-0.1,&reason) &&
            !strcmp(reason,"fade-deadline-invalid"),@"expired release never revives");
        f.layers.keyboardglow_combined=1;
        keyboardglow_uikitCheck(!keyboardglow_handoffPressedFade(layout,nil,f.key,f.layers,UIColor.redColor,CACurrentMediaTime()+1.0,&reason),@"release cannot bypass composite layer rejection");
        f.layers.keyboardglow_combined=0; [f.key removeFromSuperview];
        keyboardglow_uikitCheck(!keyboardglow_handoffPressedFade(layout,nil,f.key,f.layers,UIColor.redColor,CACurrentMediaTime()+1.0,&reason) &&
            !strcmp(reason,"fade-target-invisible"),@"release target must really be in the original window");
    });
    keyboardglow_uikitCase(@"release-handoff-revalidates-reordered-layer-and-mask", ^{
        keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *f=keyboardglow_uikitFixture();
        CFTimeInterval deadline=CACurrentMediaTime()+1.5; const char *reason=NULL;
        keyboardglow_uikitCheck(keyboardglow_handoffPressedFade(layout,nil,f.key,f.layers,UIColor.redColor,deadline,&reason),@"first handoff");
        CALayer *first=keyboardglow_uikitNamed(f.key.layer,@"KeyboardGlow.pressed-key-background");
        [first removeFromSuperlayer]; [f.key.layer addSublayer:first]; // Now OVER the glyph: forbidden.
        keyboardglow_uikitCheck(keyboardglow_handoffPressedFade(layout,f.key,f.key,f.layers,UIColor.redColor,deadline,&reason),@"same deadline repairs changed layer order");
        CALayer *current=keyboardglow_uikitNamed(f.key.layer,@"KeyboardGlow.pressed-key-background");
        NSArray *order=f.key.layer.sublayers;
        keyboardglow_uikitCheck(current!=first && !first.superlayer && [order indexOfObject:current]<[order indexOfObject:f.layers.keyboardglow_glyph],@"no stale tint above glyph survives fast path");
        f.layers.keyboardglow_combined=1;
        keyboardglow_uikitCheck(!keyboardglow_handoffPressedFade(layout,f.key,f.key,f.layers,UIColor.redColor,deadline,&reason),@"existing animation cannot bypass combined refusal");
        keyboardglow_endGlow(layout,YES);
    });
    keyboardglow_uikitCase(@"released-fallbacks-on-different-keys-are-independent", ^{
        keyboardglow_uikitReset(); CGRect a=CGRectMake(10,20,55,40), b=CGRectMake(80,20,55,40);
        keyboardglow_showPressedFrame(layout,a,UIColor.redColor,NULL);
        CALayer *first=keyboardglow_uikitNamed(layout.layer,@"KeyboardGlow.pressed-key-frame-fallback");
        keyboardglow_fadeLatestPressedKey(layout);
        keyboardglow_showPressedFrame(layout,b,UIColor.blueColor,NULL);
        keyboardglow_uikitCheck(first.superlayer==layout.layer && [first animationForKey:@"KeyboardGlow.pressed-key-fade"],@"press B must not cut short released A fallback");
        keyboardglow_endGlow(layout,YES);
        keyboardglow_uikitCheck(!first.superlayer && !keyboardglow_uikitNamed(layout.layer,@"KeyboardGlow.pressed-key-frame-fallback"),@"disable clears independent released and active fallbacks");
    });
}
static void keyboardglow_uikitRecoveryFade(dispatch_block_t done) {
    keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *old=keyboardglow_uikitFixture();
    keyboardglow_showPressedKey(layout,old.key,old.layers,UIColor.redColor,NULL);
    keyboardglow_fadePressedKey(old.key); [old.key removeFromSuperview];
    KeyboardGlowUIKitKGFixture *rest=keyboardglow_uikitFixture();
    CFTimeInterval deadline=CACurrentMediaTime()+1.6;
    BOOL accepted=keyboardglow_handoffPressedFade(layout,old.key,rest.key,rest.layers,UIColor.redColor,deadline,NULL);
    __weak CALayer *tint=keyboardglow_uikitNamed(rest.key.layer,@"KeyboardGlow.pressed-key-background");
    [CATransaction flush];
    keyboardglow_uikitLater(0.15, ^{
        keyboardglow_uikitCase(@"released-key-remains-presented-after-native-active-view-removal", ^{
            keyboardglow_uikitCheck(accepted && !old.key.window && rest.key.window==testWindow && tint.superlayer==rest.key.layer,@"actual detached view cannot take the new tint out of render tree");
            CALayer *presentation=tint.presentationLayer;
            keyboardglow_uikitCheck(presentation && presentation.opacity>0.01 && presentation.opacity<0.62,@"real presentation layer is partway through fade, not instant model opacity");
        });
        keyboardglow_uikitLater(1.55, ^{
            keyboardglow_uikitCase(@"release-handoff-expires-without-retaining-native-views", ^{
                keyboardglow_uikitCheck(CACurrentMediaTime()>deadline && tint==nil,@"fixed-deadline handoff layer actually released");
                keyboardglow_uikitCheck(livePressed.allObjects.count==0 && liveSets.allObjects.count==0,@"no tint association survives transfer completion");
            });
            done();
        });
    });
}
