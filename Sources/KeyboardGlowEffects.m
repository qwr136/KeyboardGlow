#import "KeyboardGlowEffects.h"
#import "KeyboardGlowPolicy.h"
#import "KeyboardGlowStyle.h"
#import <objc/runtime.h>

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

@interface KeyboardGlowPressState : NSObject
@property(nonatomic, weak) UIView *keyboardglow_keyView;
@property(nonatomic, strong) CALayer *keyboardglow_fill;
@property(nonatomic, strong) CALayer *keyboardglow_aura;
@end
@implementation KeyboardGlowPressState
@end

static char keyboardglow_appearanceKey;
static char keyboardglow_pressGlowKey;
static char keyboardglow_pressGenerationKey;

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

static NSUInteger keyboardglow_advancePressGeneration(UIView *layout) {
    NSUInteger generation = [objc_getAssociatedObject(layout, &keyboardglow_pressGenerationKey) unsignedIntegerValue] + 1;
    objc_setAssociatedObject(layout, &keyboardglow_pressGenerationKey, @(generation), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return generation;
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

BOOL keyboardglow_showGlow(UIView *layout, UIView *keyView,
                           KeyboardGlowLayers *layers, CGPoint pointInLayout,
                           NSArray<NSValue *> *neighborFramesInLayout,
                           BOOL neighborGeometryComplete, BOOL *gapAuraApplied,
                           UIColor *tint) {
    if (gapAuraApplied) *gapAuraApplied = NO;
    if (!NSThread.isMainThread || !layout.window || !keyView.window ||
        keyView.window != layout.window || ![keyView isDescendantOfView:layout] ||
        !layers || ![tint isKindOfClass:UIColor.class]) return NO;
    CALayer *root = keyView.layer;
    CALayer *bg = layers.keyboardglow_background;
    CALayer *glyph = layers.keyboardglow_glyph;
    if (!keyboardglow_backgroundFlag(layers.keyboardglow_separate, layers.keyboardglow_combined) ||
        !bg || !glyph || bg == glyph || bg.superlayer != root || glyph.superlayer != root ||
        !bg.contents || !keyboardglow_canPlaceCap(bg.frame, root.bounds)) return NO;
    NSArray<CALayer *> *sublayers = root.sublayers;
    NSUInteger bgIndex = [sublayers indexOfObjectIdenticalTo:bg];
    NSUInteger glyphIndex = [sublayers indexOfObjectIdenticalTo:glyph];
    if (bgIndex == NSNotFound || glyphIndex == NSNotFound || bgIndex >= glyphIndex) return NO;

    CGRect frame = bg.frame;
    CGFloat width = CGRectGetWidth(frame), height = CGRectGetHeight(frame);
    if (width <= 1.0 || height <= 1.0) return NO;
    KeyboardGlowPressState *old = objc_getAssociatedObject(layout, &keyboardglow_pressGlowKey);
    if (old) {
        [old.keyboardglow_fill removeAllAnimations];
        [old.keyboardglow_aura removeAllAnimations];
        [old.keyboardglow_fill removeFromSuperlayer];
        [old.keyboardglow_aura removeFromSuperlayer];
        objc_setAssociatedObject(layout, &keyboardglow_pressGlowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSUInteger generation = keyboardglow_advancePressGeneration(layout);

    CGPoint local = [keyView convertPoint:pointInLayout fromView:layout];
    if (!isfinite(local.x) || !isfinite(local.y) ||
        !CGRectContainsPoint(CGRectInset(frame, -2.0, -2.0), local))
        local = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    CGFloat u = MIN(MAX((local.x - CGRectGetMinX(frame)) / width, 0.0), 1.0);
    CGFloat v = MIN(MAX((local.y - CGRectGetMinY(frame)) / height, 0.0), 1.0);
    CGPoint corners[] = {CGPointMake(0,0), CGPointMake(1,0), CGPointMake(0,1), CGPointMake(1,1)};
    CGPoint far = corners[0]; CGFloat distance = -1;
    for (NSUInteger i=0; i<4; ++i) {
        CGFloat dx=(corners[i].x-u)*width, dy=(corners[i].y-v)*height;
        CGFloat d=dx*dx+dy*dy;
        if (d>distance) { distance=d; far=corners[i]; }
    }

    CAGradientLayer *fill = [CAGradientLayer layer];
    fill.name = @"KeyboardGlow.current-key-cap";
    fill.type = kCAGradientLayerRadial;
    fill.frame = frame;
    fill.startPoint = CGPointMake(u,v);
    fill.endPoint = CGPointMake(u+(far.x-u)*0.94, v+(far.y-v)*0.94);
    UIColor *core = [tint colorWithAlphaComponent:0.54];
    UIColor *edge = [tint colorWithAlphaComponent:0.12];
    fill.colors = @[(id)core.CGColor, (id)edge.CGColor, (id)UIColor.clearColor.CGColor];
    fill.locations = @[@0.0, @0.58, @1.0];
    CALayer *mask = [CALayer layer];
    mask.frame = fill.bounds;
    mask.contents = bg.contents;
    mask.contentsGravity = bg.contentsGravity;
    mask.contentsScale = bg.contentsScale;
    mask.contentsRect = bg.contentsRect;
    mask.contentsCenter = bg.contentsCenter;
    fill.mask = mask;

    CALayer *aura = nil;
    BOOL hasGapAura = NO;
    if (neighborGeometryComplete && neighborFramesInLayout.count) {
        CGFloat spread = 3.0;
        CGRect auraFrame = CGRectInset(frame, -spread, -spread);
        CGRect targetInAura = CGRectOffset(frame, -auraFrame.origin.x, -auraFrame.origin.y);
        UIBezierPath *allowed = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0,0,auraFrame.size.width,auraFrame.size.height)
                                                            cornerRadius:MIN(10.0, height*0.30)];
        [allowed appendPath:[UIBezierPath bezierPathWithRoundedRect:targetInAura
                                                       cornerRadius:MIN(9.0, height*0.24)]];
        for (NSValue *value in neighborFramesInLayout) {
            CGRect neighborLayout = value.CGRectValue;
            if (!keyboardglow_canPlaceCap(neighborLayout, layout.bounds)) continue;
            CGRect neighborLocal = [keyView convertRect:neighborLayout fromView:layout];
            CGRect neighborInAura = CGRectOffset(neighborLocal, -auraFrame.origin.x, -auraFrame.origin.y);
            if (CGRectIntersectsRect(neighborInAura, CGRectMake(0,0,auraFrame.size.width,auraFrame.size.height))) {
                [allowed appendPath:[UIBezierPath bezierPathWithRect:neighborInAura]];
                hasGapAura = YES;
            }
        }
        if (hasGapAura) {
            aura = [CALayer layer];
            aura.name = @"KeyboardGlow.current-key-gap-aura";
            aura.frame = auraFrame;
            aura.backgroundColor = UIColor.clearColor.CGColor;
            aura.shadowColor = tint.CGColor;
            aura.shadowOpacity = 0.82;
            aura.shadowRadius = spread;
            aura.shadowOffset = CGSizeZero;
            aura.shadowPath = [UIBezierPath bezierPathWithRoundedRect:targetInAura
                                                        cornerRadius:MIN(9.0, height*0.24)].CGPath;
            CAShapeLayer *gapMask = [CAShapeLayer layer];
            gapMask.frame = aura.bounds;
            gapMask.path = allowed.CGPath;
            gapMask.fillRule = kCAFillRuleEvenOdd;
            aura.mask = gapMask;
        }
    }
    fill.opacity = 1.0;
    aura.opacity = 1.0;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [root insertSublayer:fill below:glyph];
    if (aura) [root insertSublayer:aura above:fill];
    [CATransaction commit];

    CABasicAnimation *appear = [CABasicAnimation animationWithKeyPath:@"opacity"];
    appear.fromValue = @0.15; appear.toValue = @1.0; appear.duration = 0.07;
    appear.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [fill addAnimation:appear forKey:@"KeyboardGlow.local-appear"];
    [aura addAnimation:appear forKey:@"KeyboardGlow.gap-appear"];
    KeyboardGlowPressState *state = [KeyboardGlowPressState new];
    state.keyboardglow_keyView = keyView;
    state.keyboardglow_fill = fill;
    state.keyboardglow_aura = aura;
    objc_setAssociatedObject(layout, &keyboardglow_pressGlowKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    (void)generation;
    if (gapAuraApplied) *gapAuraApplied = hasGapAura;
    return YES;
}

void keyboardglow_endGlow(UIView *layout, BOOL fade) {
    if (!NSThread.isMainThread) return;
    KeyboardGlowPressState *state = objc_getAssociatedObject(layout, &keyboardglow_pressGlowKey);
    if (![state isKindOfClass:KeyboardGlowPressState.class]) return;
    NSUInteger generation = keyboardglow_advancePressGeneration(layout);
    CALayer *fill = state.keyboardglow_fill;
    CALayer *aura = state.keyboardglow_aura;
    if (!fade || UIAccessibilityIsReduceMotionEnabled() || !layout.window) {
        [fill removeAllAnimations]; [aura removeAllAnimations];
        [fill removeFromSuperlayer]; [aura removeFromSuperlayer];
        objc_setAssociatedObject(layout, &keyboardglow_pressGlowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    float fillOpacity = fill.presentationLayer ? fill.presentationLayer.opacity : fill.opacity;
    float auraOpacity = aura.presentationLayer ? aura.presentationLayer.opacity : aura.opacity;
    CABasicAnimation *fillFade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fillFade.fromValue = @(fillOpacity); fillFade.toValue = @0; fillFade.duration = 0.20;
    fillFade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    CABasicAnimation *auraFade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    auraFade.fromValue = @(auraOpacity); auraFade.toValue = @0; auraFade.duration = 0.24;
    auraFade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [CATransaction begin];
    [CATransaction setCompletionBlock:^{
        NSNumber *current = objc_getAssociatedObject(layout, &keyboardglow_pressGenerationKey);
        if (current.unsignedIntegerValue == generation &&
            objc_getAssociatedObject(layout, &keyboardglow_pressGlowKey) == state) {
            [fill removeFromSuperlayer]; [aura removeFromSuperlayer];
            objc_setAssociatedObject(layout, &keyboardglow_pressGlowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }];
    [CATransaction setDisableActions:YES]; fill.opacity = 0; aura.opacity = 0;
    [CATransaction setDisableActions:NO];
    [fill addAnimation:fillFade forKey:@"KeyboardGlow.local-fade"];
    [aura addAnimation:auraFade forKey:@"KeyboardGlow.gap-fade"];
    [CATransaction commit];
}
