// Real UIKit regression for current-key retry inputs and fixed-deadline release handoff.
static void keyboardglow_uikitLater(NSTimeInterval seconds, dispatch_block_t body);
static void keyboardglow_uikitRecoveryCases(void) {
    keyboardglow_uikitCase(@"appearance-and-pressed-tint-accept-bounded-axis-scale-only", ^{
        keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *f=keyboardglow_uikitFixture();
        f.layers.keyboardglow_background.transform=CATransform3DMakeScale(1.02,1.02,1);
        f.layers.keyboardglow_glyph.transform=CATransform3DMakeScale(1.02,1.02,1);
        const char *reason=NULL;
        keyboardglow_uikitCheck(keyboardglow_applyKeyAppearanceWithReason(f.key,f.layers,@"Custom",nil,&reason) &&
            !strcmp(reason,"appearance-applied") && keyboardglow_spaceAppearanceState(f.key)==31u,
            @"finite axis-aligned magnification preserves owned space label");
        keyboardglow_restoreKey(f.key);
        keyboardglow_uikitCheck(keyboardglow_showPressedKey(layout,f.key,f.layers,UIColor.redColor,&reason),
            @"finite axis-aligned magnification supports exact background tint");
        CALayer *tint=keyboardglow_uikitNamed(f.key.layer,@"KeyboardGlow.pressed-key-background");
        keyboardglow_uikitCheck(tint && CGRectEqualToRect(tint.frame,f.layers.keyboardglow_background.frame) &&
            CATransform3DEqualToTransform(tint.transform,f.layers.keyboardglow_background.transform) &&
            CGPointEqualToPoint(tint.position,f.layers.keyboardglow_background.position) &&
            CGPointEqualToPoint(tint.anchorPoint,f.layers.keyboardglow_background.anchorPoint) &&
            keyboardglow_uikitPixel(f.key,CGPointMake(5,5))[1].intValue<205 &&
            keyboardglow_uikitPixel(f.key,CGPointMake(50,22))[0].intValue<20,
            @"scaled tint follows cap geometry and keeps glyph above color");
        keyboardglow_endGlow(layout,YES);
        f.layers.keyboardglow_background.transform=CATransform3DMakeRotation(0.1,0,0,1);
        keyboardglow_uikitCheck(!keyboardglow_applyKeyAppearanceWithReason(f.key,f.layers,@"Custom",nil,&reason) &&
            !strcmp(reason,"appearance-background-transform"),@"rotation remains fail closed");
        keyboardglow_uikitCheck(!keyboardglow_showPressedKey(layout,f.key,f.layers,UIColor.redColor,&reason),
            @"rotation does not guess a pressed tint frame");
        keyboardglow_uikitReset();
    });
    keyboardglow_uikitCase(@"detached-zero-presentation-does-not-collapse-valid-release-fade", ^{
        keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *old=keyboardglow_uikitFixture();
        keyboardglow_showPressedKey(layout,old.key,old.layers,UIColor.redColor,NULL);
        keyboardglow_fadePressedKey(old.key);
        CALayer *oldTint=keyboardglow_uikitNamed(old.key.layer,@"KeyboardGlow.pressed-key-background");
        oldTint.opacity=0;
        CABasicAnimation *zero=[CABasicAnimation animationWithKeyPath:@"opacity"];
        zero.fromValue=@0; zero.toValue=@0; zero.duration=1.0;
        [oldTint addAnimation:zero forKey:@"KeyboardGlow.test-stale-zero"];
        [old.key removeFromSuperview];
        KeyboardGlowUIKitKGFixture *normal=keyboardglow_uikitFixture();
        CFTimeInterval deadline=CACurrentMediaTime()+1.4; const char *reason=NULL;
        keyboardglow_uikitCheck(keyboardglow_handoffPressedFade(layout,old.key,normal.key,normal.layers,
            UIColor.redColor,deadline,&reason),@"normal key accepts same-touch remaining fade");
        CALayer *fresh=keyboardglow_uikitNamed(normal.key.layer,@"KeyboardGlow.pressed-key-background");
        CABasicAnimation *fade=(id)[fresh animationForKey:@"KeyboardGlow.pressed-key-fade"];
        keyboardglow_uikitCheck(fade && [fade.fromValue doubleValue]>0.1 && fade.duration>1.3 && fade.duration<=1.4,
            @"unrendered previous key cannot create invisible zero-to-zero normal state");
        keyboardglow_endGlow(layout,YES); keyboardglow_uikitReset();
    });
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
    keyboardglow_uikitCase(@"release-handoff-prefers-normal-sized-key-after-popup-detaches", ^{
        keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *popup=keyboardglow_uikitFixture();
        popup.key.frame=CGRectMake(12,24,190,80);
        keyboardglow_showPressedKey(layout,popup.key,popup.layers,UIColor.systemGreenColor,NULL);
        keyboardglow_fadePressedKey(popup.key); [popup.key removeFromSuperview];
        KeyboardGlowUIKitKGFixture *normal=keyboardglow_uikitFixture();
        CFTimeInterval deadline=CACurrentMediaTime()+1.6; const char *reason=NULL;
        keyboardglow_uikitCheck(keyboardglow_handoffPressedFade(layout,popup.key,normal.key,normal.layers,
            UIColor.systemGreenColor,deadline,&reason),@"detached magnified key hands color to normal target");
        CALayer *resting=keyboardglow_uikitNamed(normal.key.layer,@"KeyboardGlow.pressed-key-background");
        CABasicAnimation *fade=(id)[resting animationForKey:@"KeyboardGlow.pressed-key-fade"];
        keyboardglow_uikitCheck(resting && resting.superlayer==normal.key.layer && fade &&
            [fade.fromValue doubleValue]>0.1 && fade.duration>1.5 && fade.duration<=1.6 &&
            [normal.key.layer.sublayers indexOfObject:resting]<[normal.key.layer.sublayers indexOfObject:normal.layers.keyboardglow_glyph],
            @"normal-sized key remains visibly tinted below glyph until shared deadline");
        keyboardglow_endGlow(layout,YES); keyboardglow_uikitReset();
    });
    keyboardglow_uikitCase(@"release-handoff-reuses-original-view-only-after-normal-restoration", ^{
        keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *f=keyboardglow_uikitFixture();
        f.layers.keyboardglow_background.transform=CATransform3DMakeScale(1.35,1.35,1);
        f.layers.keyboardglow_glyph.transform=CATransform3DMakeScale(1.35,1.35,1);
        keyboardglow_showPressedKey(layout,f.key,f.layers,UIColor.systemGreenColor,NULL);
        CALayer *popupTint=keyboardglow_uikitNamed(f.key.layer,@"KeyboardGlow.pressed-key-background");
        keyboardglow_uikitCheck(CATransform3DEqualToTransform(popupTint.transform,f.layers.keyboardglow_background.transform),@"press tint follows popup transform");
        keyboardglow_fadePressedKey(f.key);
        f.layers.keyboardglow_background.transform=CATransform3DIdentity;
        f.layers.keyboardglow_glyph.transform=CATransform3DIdentity;
        CFTimeInterval deadline=CACurrentMediaTime()+1.6; const char *reason=NULL;
        keyboardglow_uikitCheck(keyboardglow_handoffPressedFade(layout,f.key,f.key,f.layers,UIColor.systemGreenColor,deadline,&reason),@"same native key is accepted only after it shrinks back to resting geometry");
        CALayer *resting=keyboardglow_uikitNamed(f.key.layer,@"KeyboardGlow.pressed-key-background");
        CABasicAnimation *fade=(id)[resting animationForKey:@"KeyboardGlow.pressed-key-fade"];
        keyboardglow_uikitCheck(resting!=popupTint && CATransform3DEqualToTransform(resting.transform,CATransform3DIdentity) &&
            fade && [fade.fromValue doubleValue]>0.3 && fade.duration>1.5 && fade.duration<=1.6,
            @"same-view normal cap receives visible color for original remaining fade");
        keyboardglow_endGlow(layout,YES);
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
