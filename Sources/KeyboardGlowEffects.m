#import "KeyboardGlowEffects.h"
#import "KeyboardGlowPolicy.h"
#import "KeyboardGlowStyle.h"
#import <objc/runtime.h>
#import <math.h>
#import <stdlib.h>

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
    if (!NSThread.isMainThread) return;
    CALayer *bg = layers.keyboardglow_background;
    CALayer *glyph = layers.keyboardglow_glyph;
    CALayer *root = key.layer;
    // Never replace a combined keycap image or any plane-level image.
    if ((!title.length && !color) || !key.window || key.hidden || !bg || !glyph || bg == glyph ||
        !keyboardglow_backgroundFlag(layers.keyboardglow_separate, layers.keyboardglow_combined) ||
        bg.superlayer != root || glyph.superlayer != root ||
        !CATransform3DIsIdentity(bg.transform) || !CATransform3DIsIdentity(glyph.transform) ||
        !keyboardglow_canPlaceCap(bg.frame, root.bounds)) {
        keyboardglow_restoreKey(key);
        return;
    }
    NSArray<CALayer *> *sublayers = root.sublayers;
    NSUInteger backgroundIndex = [sublayers indexOfObjectIdenticalTo:bg];
    NSUInteger glyphIndex = [sublayers indexOfObjectIdenticalTo:glyph];
    if (backgroundIndex >= glyphIndex || glyphIndex == NSNotFound) {
        keyboardglow_restoreKey(key);
        return;
    }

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
        ![keyView isDescendantOfView:layout]) { if (reason) *reason="key-view-outside-layout"; return NO; }
    if (!layers || ![color isKindOfClass:UIColor.class]) { if (reason) *reason="layers-or-color-missing"; return NO; }
    CALayer *root=keyView.layer, *background=layers.keyboardglow_background, *glyph=layers.keyboardglow_glyph;
    if (!background || !glyph || background==glyph || background.superlayer!=root || glyph.superlayer!=root ||
        !background.contents || !keyboardglow_backgroundFlag(layers.keyboardglow_separate,layers.keyboardglow_combined) ||
        !CATransform3DIsIdentity(background.transform) || !CATransform3DIsIdentity(glyph.transform) ||
        !keyboardglow_canPlaceCap(background.frame,root.bounds)) { if (reason) *reason="render-layers-not-separate-or-valid"; return NO; }
    NSUInteger bgIndex=[root.sublayers indexOfObjectIdenticalTo:background];
    NSUInteger glyphIndex=[root.sublayers indexOfObjectIdenticalTo:glyph];
    if (bgIndex==NSNotFound || glyphIndex==NSNotFound || bgIndex>=glyphIndex) {
        if (reason) *reason="render-layer-order-invalid";
        return NO;
    }
    KeyboardGlowPressedTint *old=objc_getAssociatedObject(keyView,&keyboardglow_pressedTintKey);
    if (old) keyboardglow_removePressedTint(old);

    CALayer *tint=[CALayer layer];
    tint.name=@"KeyboardGlow.pressed-key-background";
    tint.frame=background.frame;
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
    if (reason) *reason = "pressed-key-frame-invalid";
    if (!NSThread.isMainThread || !layout.window || ![color isKindOfClass:UIColor.class] ||
        !keyboardglow_canPlaceCap(frame, layout.bounds)) return NO;
    KeyboardGlowPressedTint *old = objc_getAssociatedObject(layout, &keyboardglow_pressedLayoutTintKey);
    if (old) keyboardglow_removePressedTint(old);
    CALayer *tint = [CALayer layer];
    tint.name = @"KeyboardGlow.pressed-key-frame-fallback";
    tint.frame = frame;
    tint.backgroundColor = color.CGColor;
    tint.opacity = 0.42;
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.frame = tint.bounds;
    mask.path = [UIBezierPath bezierPathWithRoundedRect:mask.bounds
                                           cornerRadius:MIN(9.0, mask.bounds.size.height * 0.24)].CGPath;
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

static void keyboardglow_fadePressedTintState(KeyboardGlowPressedTint *state) {
    CALayer *tint = state.keyboardglow_tint;
    if (!state || !tint) return;
    UIView *keyView = state.keyboardglow_keyView;
    if (!state.keyboardglow_isLayoutFallback && (!keyView || tint.superlayer != keyView.layer)) {
        keyboardglow_removePressedTint(state);
        return;
    }
    float visible = tint.presentationLayer ? tint.presentationLayer.opacity : tint.opacity;
    [tint removeAllAnimations];
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    const CFTimeInterval maximumFadeDuration = 1.8;
    fade.fromValue = @(visible); fade.toValue = @0; fade.duration = maximumFadeDuration;
    fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [CATransaction begin];
    [CATransaction setCompletionBlock:^{
        if (state.keyboardglow_isLayoutFallback) keyboardglow_removePressedTint(state);
        else if (objc_getAssociatedObject(keyView, &keyboardglow_pressedTintKey) == state)
            keyboardglow_removePressedTint(state);
    }];
    [CATransaction setDisableActions:YES]; tint.opacity = 0;
    [CATransaction setDisableActions:NO];
    [tint addAnimation:fade forKey:@"KeyboardGlow.pressed-key-fade"];
    [CATransaction commit];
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
