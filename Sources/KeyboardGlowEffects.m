#import "KeyboardGlowPrivate.h"
#import "KeyboardGlowEffects.h"
#import "KeyboardGlowNative.h"
#import "KeyboardGlowPolicy.h"
#import "KeyboardGlowStyle.h"
#import <objc/runtime.h>
#import <math.h>
#import <stdlib.h>

static BOOL keyboardglow_axisAlignedTransform(CATransform3D t) {
    const CGFloat values[]={t.m11,t.m12,t.m13,t.m14,t.m21,t.m22,t.m23,t.m24,
        t.m31,t.m32,t.m33,t.m34,t.m41,t.m42,t.m43,t.m44};
    for (NSUInteger i=0;i<sizeof(values)/sizeof(values[0]);i++) if (!isfinite(values[i])) return NO;
    const CGFloat eps=0.0001;
    return t.m11>=0.35 && t.m11<=3.0 && t.m22>=0.35 && t.m22<=3.0 &&
        fabs(t.m12)<eps && fabs(t.m13)<eps && fabs(t.m14)<eps &&
        fabs(t.m21)<eps && fabs(t.m23)<eps && fabs(t.m24)<eps &&
        fabs(t.m31)<eps && fabs(t.m32)<eps && fabs(t.m34)<eps &&
        fabs(t.m43)<eps && fabs(t.m33-1)<eps && fabs(t.m44-1)<eps;
}

@implementation KeyboardGlowLayers
@end

@interface KeyboardGlowKeyAppearance : NSObject
@property(nonatomic, weak) CALayer *keyboardglow_originalGlyph;
@property(nonatomic, strong) NSHashTable<CALayer *> *keyboardglow_hiddenGlyphs;
@property(nonatomic, strong) UILabel *keyboardglow_title;
@property(nonatomic, strong) CALayer *keyboardglow_tint;
@end
@implementation KeyboardGlowKeyAppearance
@end

@interface KeyboardGlowPressedTint : NSObject
@property(nonatomic, weak) UIView *keyboardglow_keyView;
@property(nonatomic, weak) UIView *keyboardglow_layout;
@property(nonatomic, strong) CALayer *keyboardglow_tint;
@property(nonatomic) BOOL keyboardglow_isLayoutFallback;
@property(nonatomic) CFTimeInterval keyboardglow_fadeDeadline;
@end
@implementation KeyboardGlowPressedTint
@end

@interface KeyboardGlowPressedTintSet : NSObject
@property(nonatomic, strong) NSMutableArray<KeyboardGlowPressedTint *> *keyboardglow_active;
@end
@implementation KeyboardGlowPressedTintSet
@end

static char keyboardglow_appearanceKey;
static char keyboardglow_pressedTintKey;
static char keyboardglow_pressedTintSetKey;
static char keyboardglow_pressedLayoutTintKey;

unsigned keyboardglow_spaceAppearanceState(UIView *keyView) {
    KeyboardGlowKeyAppearance *a = objc_getAssociatedObject(keyView, &keyboardglow_appearanceKey);
    if (!a) return 0;
    unsigned state = 0;
    UILabel *label = a.keyboardglow_title;
    CALayer *glyph = a.keyboardglow_originalGlyph;
    if (label) state |= 1u;
    if (label.superview == keyView) state |= 2u;
    if (label && !label.hidden && label.alpha > 0.01 && keyView.window &&
        !keyView.hidden && keyView.alpha > 0.01 && label.window == keyView.window) state |= 4u;
    if (glyph && glyph.superlayer == keyView.layer && glyph.contents) state |= 8u;
    if (glyph.hidden) state |= 16u;
    return state;
}

BOOL keyboardglow_preserveSpaceLabelForRedraw(UIView *keyView) {
    if (!NSThread.isMainThread || !keyView) return NO;
    KeyboardGlowKeyAppearance *a = objc_getAssociatedObject(keyView, &keyboardglow_appearanceKey);
    UILabel *label = a.keyboardglow_title;
    if (!a || !label || label.superview != keyView || label.hidden || label.alpha <= 0.01) return NO;
    CALayer *glyph = a.keyboardglow_originalGlyph;
    if (glyph) {
        if (!a.keyboardglow_hiddenGlyphs) a.keyboardglow_hiddenGlyphs = [NSHashTable weakObjectsHashTable];
        [a.keyboardglow_hiddenGlyphs addObject:glyph];
        glyph.hidden = YES;
    }
    return YES;
}

static void keyboardglow_clearTitle(KeyboardGlowKeyAppearance *a) {
    [a.keyboardglow_title removeFromSuperview];
    a.keyboardglow_title = nil;
    for (CALayer *glyph in a.keyboardglow_hiddenGlyphs.allObjects) glyph.hidden = NO;
    [a.keyboardglow_hiddenGlyphs removeAllObjects];
    a.keyboardglow_originalGlyph = nil;
}

void keyboardglow_restoreKey(UIView *key) {
    if (!NSThread.isMainThread) return;
    KeyboardGlowKeyAppearance *a = objc_getAssociatedObject(key, &keyboardglow_appearanceKey);
    if (!a) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    keyboardglow_clearTitle(a);
    [a.keyboardglow_tint removeFromSuperlayer];
    objc_setAssociatedObject(key, &keyboardglow_appearanceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [CATransaction commit];
}

void keyboardglow_applyKeyAppearance(UIView *key, KeyboardGlowLayers *layers,
                                     NSString *title, UIColor *color) {
    (void)keyboardglow_applyKeyAppearanceWithReason(key,layers,title,color,NULL);
}

BOOL keyboardglow_applyKeyAppearanceWithReason(UIView *key, KeyboardGlowLayers *layers,
                                     NSString *title, UIColor *color, const char **reason) {
    if (reason) *reason="appearance-unknown";
    if (!NSThread.isMainThread) { if (reason) *reason="appearance-not-main"; return NO; }
    CALayer *bg = layers.keyboardglow_background;
    CALayer *glyph = layers.keyboardglow_glyph;
    CALayer *root = key.layer;
    // Reject unsafe/composite surfaces, but report the exact boundary instead
    // of labelling every attempted call as a successfully applied appearance.
    const char *failure=NULL;
    if (!title.length && !color) failure="appearance-disabled";
    else if (!key.window || key.hidden || key.alpha<=0.01) failure="appearance-view-invisible";
    else if (!bg) failure="appearance-background-missing";
    else if (!glyph) failure="appearance-glyph-missing";
    else if (bg==glyph) failure="appearance-combined-layer";
    else if (!keyboardglow_backgroundFlag(layers.keyboardglow_separate,layers.keyboardglow_combined)) failure="appearance-flags-rejected";
    else if (bg.superlayer!=root) failure="appearance-background-parent";
    else if (glyph.superlayer!=root) failure="appearance-glyph-parent";
    else if (!keyboardglow_axisAlignedTransform(bg.transform)) failure="appearance-background-transform";
    else if (!keyboardglow_axisAlignedTransform(glyph.transform)) failure="appearance-glyph-transform";
    else if (!keyboardglow_canPlaceCap(bg.frame,root.bounds)) failure="appearance-background-frame";
    NSArray<CALayer *> *sublayers=root.sublayers;
    NSUInteger backgroundIndex=bg?[sublayers indexOfObjectIdenticalTo:bg]:NSNotFound;
    NSUInteger glyphIndex=glyph?[sublayers indexOfObjectIdenticalTo:glyph]:NSNotFound;
    if (!failure && (backgroundIndex==NSNotFound || glyphIndex==NSNotFound || backgroundIndex>=glyphIndex))
        failure="appearance-layer-order";
    if (failure) { if (reason) *reason=failure; keyboardglow_restoreKey(key); return NO; }

    KeyboardGlowKeyAppearance *a = objc_getAssociatedObject(key, &keyboardglow_appearanceKey);
    if (!a) {
        a = [KeyboardGlowKeyAppearance new];
        objc_setAssociatedObject(key, &keyboardglow_appearanceKey, a, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!title.length || !glyph.contents) keyboardglow_clearTitle(a);
    BOOL pluginOwnsHiddenGlyph = [a.keyboardglow_hiddenGlyphs containsObject:glyph];
    if (title.length && glyph.contents && (pluginOwnsHiddenGlyph || !glyph.hidden) &&
        keyboardglow_canReplaceGlyph(layers.keyboardglow_separate, layers.keyboardglow_combined)) {
        if (!a.keyboardglow_title) {
            UILabel *label = [UILabel new];
            label.userInteractionEnabled = NO;
            label.accessibilityElementsHidden = YES;
            label.textAlignment = NSTextAlignmentCenter;
            label.adjustsFontSizeToFitWidth = YES;
            label.minimumScaleFactor = 0.72;
            label.lineBreakMode = NSLineBreakByTruncatingTail;
            a.keyboardglow_title = label;
            [key addSubview:label];
        }
        UILabel *label = a.keyboardglow_title;
        label.frame = CGRectInset(bg.frame, MIN(5.0, bg.frame.size.width * 0.08), 0);
        label.font = [UIFont systemFontOfSize:MIN(15.0, bg.frame.size.height * 0.45)];
        label.textColor = UIColor.labelColor;
        label.text = title;
        if (!a.keyboardglow_hiddenGlyphs) a.keyboardglow_hiddenGlyphs = [NSHashTable weakObjectsHashTable];
        [a.keyboardglow_hiddenGlyphs addObject:glyph];
        a.keyboardglow_originalGlyph = glyph;
        glyph.hidden = YES;
    }
    // Mask a sibling by the stock background's image; foreground, hit testing
    // and native disabled/enabled rendering continue to belong to UIKit.
    if (color && bg.contents && !bg.hidden) {
        CALayer *tint = a.keyboardglow_tint;
        if (!tint) {
            tint = [CALayer layer];
            tint.mask = [CALayer layer];
            a.keyboardglow_tint = tint;
        }
        if (tint.superlayer != root || [root.sublayers indexOfObjectIdenticalTo:tint] != backgroundIndex + 1) {
            [tint removeFromSuperlayer];
            [root insertSublayer:tint above:bg];
        }
        tint.frame = bg.frame;
        tint.backgroundColor = color.CGColor;
        tint.opacity = bg.opacity;
        tint.shadowColor = color.CGColor;
        tint.shadowOpacity = CGColorGetAlpha(color.CGColor) * 0.78;
        tint.shadowRadius = 3.5;
        tint.shadowOffset = CGSizeZero;
        tint.shadowPath = [UIBezierPath bezierPathWithRoundedRect:tint.bounds
                                                      cornerRadius:MIN(9.0, tint.bounds.size.height * 0.24)].CGPath;
        tint.mask.frame = tint.bounds;
        tint.mask.contents = bg.contents;
        tint.mask.contentsGravity = bg.contentsGravity;
        tint.mask.contentsScale = bg.contentsScale;
        tint.mask.contentsRect = bg.contentsRect;
        tint.mask.contentsCenter = bg.contentsCenter;
    } else {
        [a.keyboardglow_tint removeFromSuperlayer];
        a.keyboardglow_tint = nil;
    }
    [CATransaction commit];
    BOOL titleOK=!title.length || (a.keyboardglow_title.superview==key &&
        [a.keyboardglow_title.text isEqualToString:title] && glyph.hidden);
    BOOL colorOK=!color || a.keyboardglow_tint.superlayer==root;
    if (reason) *reason=!titleOK ? (!glyph.contents ? "appearance-glyph-empty" : "appearance-glyph-hidden-unowned") :
        (!colorOK ? "appearance-background-not-drawable" : "appearance-applied");
    return titleOK && colorOK;
}

static void keyboardglow_removePressedTint(KeyboardGlowPressedTint *state) {
    if (!state) return;
    [state.keyboardglow_tint removeAllAnimations];
    [state.keyboardglow_tint removeFromSuperlayer];
    UIView *keyView=state.keyboardglow_keyView;
    if (keyView && objc_getAssociatedObject(keyView,&keyboardglow_pressedTintKey)==state)
        objc_setAssociatedObject(keyView,&keyboardglow_pressedTintKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *layout=state.keyboardglow_layout;
    if (state.keyboardglow_isLayoutFallback &&
        objc_getAssociatedObject(layout,&keyboardglow_pressedLayoutTintKey)==state)
        objc_setAssociatedObject(layout,&keyboardglow_pressedLayoutTintKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    KeyboardGlowPressedTintSet *set=objc_getAssociatedObject(layout,&keyboardglow_pressedTintSetKey);
    [set.keyboardglow_active removeObjectIdenticalTo:state];
    if (!set.keyboardglow_active.count)
        objc_setAssociatedObject(layout,&keyboardglow_pressedTintSetKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

BOOL keyboardglow_showPressedKey(UIView *layout, UIView *keyView,
                                  KeyboardGlowLayers *layers, UIColor *color, const char **reason) {
    if (reason) *reason="unknown";
    if (!NSThread.isMainThread) { if (reason) *reason="not-main-thread"; return NO; }
    if (!layout.window || !keyView.window || layout.window!=keyView.window ||
        (![keyView isDescendantOfView:layout] && keyboardglow_nativeLayoutForKeyView(keyView)!=layout)) {
        if (reason) *reason="key-view-outside-layout"; return NO;
    }
    if (!layers || ![color isKindOfClass:UIColor.class]) { if (reason) *reason="layers-or-color-missing"; return NO; }
    CALayer *root=keyView.layer, *background=layers.keyboardglow_background, *glyph=layers.keyboardglow_glyph;
    if (!background || !glyph || background==glyph || background.superlayer!=root || glyph.superlayer!=root ||
        !background.contents || !keyboardglow_backgroundFlag(layers.keyboardglow_separate,layers.keyboardglow_combined)) {
        if (reason) *reason="render-layers-not-separate-or-valid"; return NO;
    }
    if (!keyboardglow_axisAlignedTransform(background.transform)) { if (reason) *reason="cap-background-transform"; return NO; }
    if (!keyboardglow_axisAlignedTransform(glyph.transform)) { if (reason) *reason="cap-glyph-transform"; return NO; }
    if (!keyboardglow_canPlaceCap(background.frame,root.bounds)) { if (reason) *reason="cap-background-frame"; return NO; }
    NSUInteger bgIndex=[root.sublayers indexOfObjectIdenticalTo:background];
    NSUInteger glyphIndex=[root.sublayers indexOfObjectIdenticalTo:glyph];
    if (bgIndex==NSNotFound || glyphIndex==NSNotFound || bgIndex>=glyphIndex) {
        if (reason) *reason="render-layer-order-invalid";
        return NO;
    }
    // A previously valid rectangle fallback must not survive promotion to the
    // actual active key. Do not clear unrelated keys that are still fading.
    KeyboardGlowPressedTint *fallback=objc_getAssociatedObject(layout,&keyboardglow_pressedLayoutTintKey);
    if (fallback) keyboardglow_removePressedTint(fallback);
    KeyboardGlowPressedTint *old=objc_getAssociatedObject(keyView,&keyboardglow_pressedTintKey);
    if (old) keyboardglow_removePressedTint(old);

    CALayer *tint=[CALayer layer];
    tint.name=@"KeyboardGlow.pressed-key-background";
    tint.bounds=background.bounds;
    tint.position=background.position;
    tint.anchorPoint=background.anchorPoint;
    tint.transform=background.transform;
    tint.backgroundColor=color.CGColor;
    tint.opacity=0.62;
    CALayer *mask=[CALayer layer];
    mask.frame=tint.bounds;
    mask.contents=background.contents;
    mask.contentsGravity=background.contentsGravity;
    mask.contentsScale=background.contentsScale;
    mask.contentsRect=background.contentsRect;
    mask.contentsCenter=background.contentsCenter;
    tint.mask=mask;
    tint.zPosition=background.zPosition;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [root insertSublayer:tint above:background];
    [CATransaction commit];

    KeyboardGlowPressedTint *state=[KeyboardGlowPressedTint new];
    state.keyboardglow_keyView=keyView;
    state.keyboardglow_layout=layout;
    state.keyboardglow_tint=tint;
    objc_setAssociatedObject(keyView,&keyboardglow_pressedTintKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    KeyboardGlowPressedTintSet *set=objc_getAssociatedObject(layout,&keyboardglow_pressedTintSetKey);
    if (!set) { set=[KeyboardGlowPressedTintSet new]; set.keyboardglow_active=[NSMutableArray array];
        objc_setAssociatedObject(layout,&keyboardglow_pressedTintSetKey,set,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    while (set.keyboardglow_active.count>=8) keyboardglow_removePressedTint(set.keyboardglow_active.firstObject);
    [set.keyboardglow_active addObject:state];
    if (reason) *reason="pressed-key-background-changed";
    return YES;
}

BOOL keyboardglow_showPressedFrame(UIView *layout, CGRect frame, UIColor *color, const char **reason) {
    return keyboardglow_showPressedGeometry(layout, frame, MIN(9.0,frame.size.height*0.24),
                                           UIRectCornerAllCorners, color, reason);
}

BOOL keyboardglow_showPressedGeometry(UIView *layout, CGRect frame, CGFloat radius,
                                      UIRectCorner corners, UIColor *color, const char **reason) {
    if (reason) *reason = "pressed-key-frame-invalid";
    if (!NSThread.isMainThread || !layout.window || ![color isKindOfClass:UIColor.class] ||
        !keyboardglow_canPlaceCap(frame, layout.bounds) || !isfinite(radius) || radius<0 ||
        radius>MIN(frame.size.width,frame.size.height)/2 || (corners & ~UIRectCornerAllCorners)) return NO;
    KeyboardGlowPressedTint *old = objc_getAssociatedObject(layout, &keyboardglow_pressedLayoutTintKey);
    if (old) keyboardglow_removePressedTint(old);
    KeyboardGlowPressedTintSet *existingSet=objc_getAssociatedObject(layout,&keyboardglow_pressedTintSetKey);
    for (KeyboardGlowPressedTint *entry in existingSet.keyboardglow_active.copy)
        if (entry.keyboardglow_isLayoutFallback && CGRectEqualToRect(entry.keyboardglow_tint.frame,frame))
            keyboardglow_removePressedTint(entry);
    CALayer *tint = [CALayer layer];
    tint.name = @"KeyboardGlow.pressed-key-frame-fallback";
    tint.frame = frame;
    tint.backgroundColor = color.CGColor;
    tint.opacity = 0.42;
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.frame = tint.bounds;
    mask.path = [UIBezierPath bezierPathWithRoundedRect:mask.bounds byRoundingCorners:corners
                                          cornerRadii:CGSizeMake(radius,radius)].CGPath;
    tint.mask = mask;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [layout.layer addSublayer:tint];
    [CATransaction commit];
    KeyboardGlowPressedTint *state = [KeyboardGlowPressedTint new];
    state.keyboardglow_layout = layout;
    state.keyboardglow_tint = tint;
    state.keyboardglow_isLayoutFallback = YES;
    objc_setAssociatedObject(layout, &keyboardglow_pressedLayoutTintKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    KeyboardGlowPressedTintSet *set = objc_getAssociatedObject(layout, &keyboardglow_pressedTintSetKey);
    if (!set) {
        set = [KeyboardGlowPressedTintSet new];
        set.keyboardglow_active = [NSMutableArray array];
        objc_setAssociatedObject(layout, &keyboardglow_pressedTintSetKey, set, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    while (set.keyboardglow_active.count >= 8) keyboardglow_removePressedTint(set.keyboardglow_active.firstObject);
    [set.keyboardglow_active addObject:state];
    if (reason) *reason = "pressed-key-frame-fallback-applied";
    return YES;
}

static void keyboardglow_fadePressedTintStateUntilFrom(KeyboardGlowPressedTint *state,CFTimeInterval deadline,CGFloat explicitOpacity) {
    CALayer *tint=state.keyboardglow_tint;
    if (!state || !tint) return;
    UIView *keyView=state.keyboardglow_keyView;
    if (!state.keyboardglow_isLayoutFallback && (!keyView || tint.superlayer!=keyView.layer)) {
        keyboardglow_removePressedTint(state); return;
    }
    CFTimeInterval remaining=deadline-CACurrentMediaTime();
    if (remaining<=0) { keyboardglow_removePressedTint(state); return; }
    if (state.keyboardglow_fadeDeadline>0 && [tint animationForKey:@"KeyboardGlow.pressed-key-fade"] &&
        fabs(state.keyboardglow_fadeDeadline-deadline)<0.001) return;
    state.keyboardglow_fadeDeadline=deadline;
    UIView *layout=state.keyboardglow_layout;
    if (state.keyboardglow_isLayoutFallback && objc_getAssociatedObject(layout,&keyboardglow_pressedLayoutTintKey)==state)
        objc_setAssociatedObject(layout,&keyboardglow_pressedLayoutTintKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CGFloat visible=isfinite(explicitOpacity) ? MIN(1.0,MAX(0.0,explicitOpacity)) : 0.0;
    [tint removeAllAnimations];
    CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue=@(visible); fade.toValue=@0; fade.duration=MIN(1.8,remaining);
    fade.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [CATransaction begin];
    [CATransaction setCompletionBlock:^{
        if (state.keyboardglow_isLayoutFallback) keyboardglow_removePressedTint(state);
        else if (objc_getAssociatedObject(keyView,&keyboardglow_pressedTintKey)==state) keyboardglow_removePressedTint(state);
    }];
    [CATransaction setDisableActions:YES]; tint.opacity=0;
    [CATransaction setDisableActions:NO]; [tint addAnimation:fade forKey:@"KeyboardGlow.pressed-key-fade"];
    [CATransaction commit];
}

static void keyboardglow_fadePressedTintStateUntil(KeyboardGlowPressedTint *state,CFTimeInterval deadline) {
    CALayer *tint=state.keyboardglow_tint;
    CGFloat model=tint.opacity;
    CALayer *presentation=tint.presentationLayer;
    CGFloat sampled=presentation ? presentation.opacity : model;
    // If CoreAnimation has not committed a newly rendered tint yet, prefer the
    // model alpha. A zero presentation sample must not erase a visibly installed cap.
    CGFloat visible=(isfinite(sampled) && sampled>0.01) ? sampled :
        ((isfinite(model) && model>0.01) ? model : (state.keyboardglow_isLayoutFallback ? 0.42 : 0.62));
    keyboardglow_fadePressedTintStateUntilFrom(state,deadline,visible);
}

static void keyboardglow_fadePressedTintState(KeyboardGlowPressedTint *state) {
    if (!state || state.keyboardglow_fadeDeadline>0) return;
    keyboardglow_fadePressedTintStateUntil(state,CACurrentMediaTime()+1.8);
}

unsigned keyboardglow_pressedEffectState(UIView *keyView,UIView *layout) {
    if (!NSThread.isMainThread) return 0;
    KeyboardGlowPressedTint *state=objc_getAssociatedObject(keyView,&keyboardglow_pressedTintKey);
    KeyboardGlowPressedTint *fallback=objc_getAssociatedObject(layout,&keyboardglow_pressedLayoutTintKey);
    unsigned bits=0;
    if (state) bits|=1;
    if (state && state.keyboardglow_tint.superlayer==keyView.layer) bits|=2;
    if (keyView.window && !keyView.hidden && keyView.alpha>0.01) bits|=4;
    if ([state.keyboardglow_tint animationForKey:@"KeyboardGlow.pressed-key-fade"]) bits|=8;
    if (fallback.keyboardglow_tint.superlayer==layout.layer && fallback) bits|=16;
    if ([fallback.keyboardglow_tint animationForKey:@"KeyboardGlow.pressed-key-fade"]) bits|=32;
    return bits;
}

void keyboardglow_pressedEffectMetrics(UIView *keyView,UIView *layout,KeyboardGlowPressedEffectMetrics *metrics) {
    if (!metrics) return;
    *metrics=(KeyboardGlowPressedEffectMetrics){.keyModelOpacity=-1,.keyPresentationOpacity=-1,
        .fallbackModelOpacity=-1,.fallbackPresentationOpacity=-1};
    if (!NSThread.isMainThread) return;
    KeyboardGlowPressedTint *key=objc_getAssociatedObject(keyView,&keyboardglow_pressedTintKey);
    KeyboardGlowPressedTint *fallback=objc_getAssociatedObject(layout,&keyboardglow_pressedLayoutTintKey);
    if (!fallback && layout) {
        KeyboardGlowPressedTintSet *set=objc_getAssociatedObject(layout,&keyboardglow_pressedTintSetKey);
        for (KeyboardGlowPressedTint *candidate in set.keyboardglow_active.reverseObjectEnumerator)
            if (candidate.keyboardglow_isLayoutFallback && candidate.keyboardglow_layout==layout &&
                candidate.keyboardglow_tint.superlayer==layout.layer) { fallback=candidate; break; }
    }
    if (key.keyboardglow_tint) {
        CALayer *layer=key.keyboardglow_tint;
        metrics->keyTintAttached=(layer.superlayer==keyView.layer);
        metrics->keyFadeAttached=([layer animationForKey:@"KeyboardGlow.pressed-key-fade"]!=nil);
        metrics->keyModelOpacity=layer.opacity;
        CALayer *presentation=layer.presentationLayer;
        metrics->keyPresentationOpacity=presentation ? presentation.opacity : -1;
    }
    if (fallback.keyboardglow_tint) {
        CALayer *layer=fallback.keyboardglow_tint;
        metrics->fallbackAttached=(layer.superlayer==layout.layer);
        metrics->fallbackFadeAttached=([layer animationForKey:@"KeyboardGlow.pressed-key-fade"]!=nil);
        metrics->fallbackModelOpacity=layer.opacity;
        CALayer *presentation=layer.presentationLayer;
        metrics->fallbackPresentationOpacity=presentation ? presentation.opacity : -1;
    }
}

// Never move/snapshot the native key view. Retarget ONLY our own color into a
// separately validated current key's background/glyph gap, using the old deadline.
BOOL keyboardglow_handoffPressedFade(UIView *layout,UIView *oldKey,UIView *newKey,
    KeyboardGlowLayers *layers,UIColor *color,CFTimeInterval deadline,const char **reason) {
    CFTimeInterval remaining=deadline-CACurrentMediaTime();
    if (!NSThread.isMainThread || !isfinite(deadline) || remaining<=0 || remaining>1.8) {
        if (reason) *reason="fade-deadline-invalid"; return NO;
    }
    if (!newKey.window || newKey.window!=layout.window || newKey.hidden || newKey.alpha<=0.01) {
        if (reason) *reason="fade-target-invisible"; return NO;
    }
    if (![newKey isDescendantOfView:layout] && keyboardglow_nativeLayoutForKeyView(newKey)!=layout) {
        if (reason) *reason="fade-target-owner-rejected"; return NO;
    }
    KeyboardGlowPressedTint *current=objc_getAssociatedObject(newKey,&keyboardglow_pressedTintKey);
    CALayer *background=layers.keyboardglow_background,*glyph=layers.keyboardglow_glyph,*root=newKey.layer;
    NSArray *order=root.sublayers;
    NSUInteger bi=background?[order indexOfObjectIdenticalTo:background]:NSNotFound;
    NSUInteger gi=glyph?[order indexOfObjectIdenticalTo:glyph]:NSNotFound;
    NSUInteger ti=current.keyboardglow_tint?[order indexOfObjectIdenticalTo:current.keyboardglow_tint]:NSNotFound;
    BOOL unchanged=background && glyph && background!=glyph && background.contents &&
        keyboardglow_backgroundFlag(layers.keyboardglow_separate,layers.keyboardglow_combined) &&
        background.superlayer==root && glyph.superlayer==root &&
        keyboardglow_axisAlignedTransform(background.transform) && keyboardglow_axisAlignedTransform(glyph.transform) &&
        keyboardglow_canPlaceCap(background.frame,root.bounds) && bi!=NSNotFound && gi!=NSNotFound &&
        ti!=NSNotFound && bi<ti && ti<gi && [color isKindOfClass:UIColor.class] &&
        current.keyboardglow_tint.mask.contents==background.contents &&
        current.keyboardglow_tint.mask.contentsScale==background.contentsScale &&
        CGRectEqualToRect(current.keyboardglow_tint.mask.contentsRect,background.contentsRect) &&
        CGRectEqualToRect(current.keyboardglow_tint.mask.contentsCenter,background.contentsCenter) &&
        [current.keyboardglow_tint.mask.contentsGravity isEqual:background.contentsGravity] &&
        current.keyboardglow_tint.zPosition==background.zPosition &&
        CATransform3DEqualToTransform(current.keyboardglow_tint.transform,background.transform) &&
        CGPointEqualToPoint(current.keyboardglow_tint.position,background.position) &&
        CGPointEqualToPoint(current.keyboardglow_tint.anchorPoint,background.anchorPoint);
    CALayer *currentPresentation=current.keyboardglow_tint.presentationLayer;
    CABasicAnimation *currentFade=(id)[current.keyboardglow_tint animationForKey:@"KeyboardGlow.pressed-key-fade"];
    CGFloat fromOpacity=[currentFade.fromValue respondsToSelector:@selector(doubleValue)]?[currentFade.fromValue doubleValue]:0;
    BOOL currentFadeVisible=currentFade && isfinite(fromOpacity) && fromOpacity>0.01 &&
        (!currentPresentation || currentPresentation.opacity>0.01 || remaining<=0.10);
    if (unchanged && current && currentFadeVisible && current.keyboardglow_layout==layout && current.keyboardglow_tint.superlayer==newKey.layer &&
        fabs(current.keyboardglow_fadeDeadline-deadline)<0.001 &&
        CGRectEqualToRect(current.keyboardglow_tint.frame,layers.keyboardglow_background.frame) &&
        [current.keyboardglow_tint animationForKey:@"KeyboardGlow.pressed-key-fade"]) {
        if (reason) *reason="fade-same-target-retained"; return YES;
    }
    KeyboardGlowPressedTint *old=objc_getAssociatedObject(oldKey,&keyboardglow_pressedTintKey);
    CGFloat alpha=0.62*MIN(1.0,remaining/1.8);
    CALayer *oldTint=old.keyboardglow_tint;
    UIView *oldOwner=old.keyboardglow_keyView;
    if (old && oldTint && oldOwner && oldOwner.window==layout.window && !oldOwner.hidden &&
        oldOwner.alpha>0.01 && oldTint.superlayer==oldOwner.layer &&
        objc_getAssociatedObject(oldOwner,&keyboardglow_pressedTintKey)==old) {
        CALayer *oldPresentation=oldTint.presentationLayer;
        CGFloat sample=oldPresentation ? oldPresentation.opacity : oldTint.opacity;
        // A detached/unrendered former key can report a stale zero sample even though
        // this touch still has time remaining. Never turn a valid handoff into 0→0.
        if (isfinite(sample) && sample>0.01) alpha=MIN(alpha,sample);
    }
    if (!keyboardglow_showPressedKey(layout,newKey,layers,color,reason)) return NO;
    KeyboardGlowPressedTint *fresh=objc_getAssociatedObject(newKey,&keyboardglow_pressedTintKey);
    if (old && old!=fresh) keyboardglow_removePressedTint(old);
    CGRect capInLayout=[newKey convertRect:layers.keyboardglow_background.frame toView:layout];
    KeyboardGlowPressedTintSet *set=objc_getAssociatedObject(layout,&keyboardglow_pressedTintSetKey);
    for (KeyboardGlowPressedTint *entry in set.keyboardglow_active.copy)
        if (entry.keyboardglow_isLayoutFallback && CGRectEqualToRect(entry.keyboardglow_tint.frame,capInLayout))
            keyboardglow_removePressedTint(entry);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    fresh.keyboardglow_tint.opacity=alpha; [CATransaction commit];
    keyboardglow_fadePressedTintStateUntilFrom(fresh,deadline,alpha);
    if (reason) *reason="fade-retargeted-to-current-key";
    return YES;
}

void keyboardglow_fadePressedFallback(UIView *layout) {
    if (!NSThread.isMainThread || !layout) return;
    keyboardglow_fadePressedTintState(objc_getAssociatedObject(layout,&keyboardglow_pressedLayoutTintKey));
}

void keyboardglow_fadeLatestPressedKey(UIView *layout) {
    KeyboardGlowPressedTintSet *set=objc_getAssociatedObject(layout,&keyboardglow_pressedTintSetKey);
    KeyboardGlowPressedTint *state=set.keyboardglow_active.lastObject;
    if (state) keyboardglow_fadePressedTintState(state);
}

void keyboardglow_fadePressedKey(UIView *keyView) {
    if (!NSThread.isMainThread || !keyView) return;
    keyboardglow_fadePressedTintState(objc_getAssociatedObject(keyView,&keyboardglow_pressedTintKey));
}

void keyboardglow_endGlow(UIView *layout, BOOL clearAll) {
    if (!NSThread.isMainThread || !clearAll) return;
    KeyboardGlowPressedTintSet *set=objc_getAssociatedObject(layout,&keyboardglow_pressedTintSetKey);
    for (KeyboardGlowPressedTint *state in set.keyboardglow_active.copy) keyboardglow_removePressedTint(state);
}

// An empty fallback is allocated even for ordinary text by UIKBRenderFactory.
// Permit only that empty value (and empty arrays), not a hidden alternate glyph.
static BOOL keyboardglow_plainAuxiliaryEmpty(id object, Class contentsClass, BOOL permitFallback) {
    for (NSString *name in @[@"displayStringImage",@"bundlePathOverride"])
        if (((id(*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(name))) return NO;
    for (NSString *name in @[@"secondaryDisplayStrings",@"secondaryDisplayStringImages",@"variantDisplayContents",@"highlightedVariantsList"]) {
        id value=((id(*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(name));
        if (value && (![value isKindOfClass:NSArray.class] || [value count]!=0)) return NO;
    }
    id fallback=((id(*)(id,SEL))objc_msgSend)(object,@selector(fallbackContents));
    if (!fallback) return YES;
    if (!permitFallback || object_getClass(fallback)!=contentsClass || fallback==object) return NO;
    id text=((id(*)(id,SEL))objc_msgSend)(fallback,@selector(displayString));
    if (text && (![text isKindOfClass:NSString.class] || [text length])) return NO;
    for (NSString *name in @[@"forceImageKeycap",@"stringKeycapOverImage",@"fillPath",@"force1xImages",@"flipImageHorizontally"])
        if (((BOOL(*)(id,SEL))objc_msgSend)(fallback,NSSelectorFromString(name))) return NO;
    if (((long long(*)(id,SEL))objc_msgSend)(fallback,@selector(displayPathType))!=0) return NO;
    return keyboardglow_plainAuxiliaryEmpty(fallback,contentsClass,NO);
}

// UIKBKeyDisplayContents is a display value, not the input key model. Preserve
// the native object, and decline image/variant/secondary representations.
id keyboardglow_copyPlainDisplayContents(id original, Class contentsClass, NSString *title) {
    if (!NSThread.isMainThread || !original || object_getClass(original)!=contentsClass ||
        ![title isKindOfClass:NSString.class] || !title.length || title.length>128) return nil;
    const char *oa[]={"@"};
    if (!keyboardglow_signature(class_getClassMethod(contentsClass,@selector(displayContents)),"@",NULL,0) ||
        !keyboardglow_signature(class_getInstanceMethod(contentsClass,@selector(setDisplayString:)),"v",oa,1)) return nil;
    for (NSString *name in @[@"displayString",@"displayStringImage",@"secondaryDisplayStrings",
            @"secondaryDisplayStringImages",@"variantDisplayContents",@"highlightedVariantsList",
            @"fallbackContents",@"bundlePathOverride"])
        if (!keyboardglow_signature(class_getInstanceMethod(contentsClass,NSSelectorFromString(name)),"@",NULL,0)) return nil;
    for (NSString *name in @[@"forceImageKeycap",@"stringKeycapOverImage",@"fillPath",@"force1xImages",@"flipImageHorizontally"])
        if (!keyboardglow_signature(class_getInstanceMethod(contentsClass,NSSelectorFromString(name)),@encode(BOOL),NULL,0) ||
            ((BOOL(*)(id,SEL))objc_msgSend)(original,NSSelectorFromString(name))) return nil;
    if (!keyboardglow_signature(class_getInstanceMethod(contentsClass,@selector(displayPathType)),@encode(long long),NULL,0) ||
        ((long long(*)(id,SEL))objc_msgSend)(original,@selector(displayPathType))!=0) return nil;
    id text=((id(*)(id,SEL))objc_msgSend)(original,@selector(displayString));
    if (![text isKindOfClass:NSString.class] || ![text length]) return nil;
    if (!keyboardglow_plainAuxiliaryEmpty(original,contentsClass,YES)) return nil;
    id fresh=((id(*)(id,SEL))objc_msgSend)(contentsClass,@selector(displayContents));
    if (!fresh || fresh==original || object_getClass(fresh)!=contentsClass) return nil;
    ((void(*)(id,SEL,id))objc_msgSend)(fresh,@selector(setDisplayString:),[title copy]);
    return fresh;
}
