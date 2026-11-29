#import "KeyboardGlowEffects.h"
#import "KeyboardGlowPolicy.h"
#import "KeyboardGlowStyle.h"
#import <objc/runtime.h>

@implementation KeyboardGlowLayers
@end

@interface KeyboardGlowKeyAppearance : NSObject
@property(nonatomic, weak) CALayer *keyboardglow_originalGlyph;
@property(nonatomic, strong) UILabel *keyboardglow_title;
@property(nonatomic, strong) CALayer *keyboardglow_tint;
@end
@implementation KeyboardGlowKeyAppearance
@end

static char keyboardglow_appearanceKey;
static char keyboardglow_pressGlowKey;
static char keyboardglow_pressGenerationKey;

static NSUInteger keyboardglow_advancePressGeneration(UIView *layout) {
    NSUInteger generation = [objc_getAssociatedObject(layout, &keyboardglow_pressGenerationKey) unsignedIntegerValue] + 1;
    objc_setAssociatedObject(layout, &keyboardglow_pressGenerationKey, @(generation), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return generation;
}

static void keyboardglow_clearTitle(KeyboardGlowKeyAppearance *a) {
    [a.keyboardglow_title removeFromSuperview];
    a.keyboardglow_title = nil;
    // Acquire only a visible glyph. Don't retain or edit its image or backing store.
    a.keyboardglow_originalGlyph.hidden = NO;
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
    if (a.keyboardglow_originalGlyph != glyph || !title.length || !glyph.contents) keyboardglow_clearTitle(a);
    if (title.length && glyph.contents && (glyph == a.keyboardglow_originalGlyph || !glyph.hidden) &&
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

void keyboardglow_showGlow(UIView *layout, CGPoint origin, UIColor *tint) {
    CGRect bounds = layout.bounds;
    if (!NSThread.isMainThread || !layout.window || CGRectIsEmpty(bounds) ||
        !isfinite(origin.x) || !isfinite(origin.y) || !CGRectContainsPoint(bounds, origin)) return;
    NSUInteger generation = keyboardglow_advancePressGeneration(layout);
    CAGradientLayer *glow = objc_getAssociatedObject(layout, &keyboardglow_pressGlowKey);
    if (![glow isKindOfClass:CAGradientLayer.class]) {
        [glow removeFromSuperlayer];
        glow = [CAGradientLayer layer];
        glow.name = @"KeyboardGlow.keyboard-wave";
        glow.type = kCAGradientLayerRadial;
        glow.zPosition = 1000;
        glow.masksToBounds = YES;
        objc_setAssociatedObject(layout, &keyboardglow_pressGlowKey, glow, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![tint isKindOfClass:UIColor.class]) {
        tint = [UIColor colorWithHue:(CGFloat)arc4random_uniform(36000) / 36000.0
                          saturation:0.86 brightness:0.98 alpha:1.0];
    }
    CGFloat width = CGRectGetWidth(bounds), height = CGRectGetHeight(bounds);
    CGPoint center = CGPointMake(MIN(MAX(origin.x - CGRectGetMinX(bounds), 0), width),
                                 MIN(MAX(origin.y - CGRectGetMinY(bounds), 0), height));
    CGFloat u = center.x / MAX(width, 1), v = center.y / MAX(height, 1);
    CGPoint corners[] = {CGPointMake(0,0), CGPointMake(1,0), CGPointMake(0,1), CGPointMake(1,1)};
    CGPoint end = corners[0]; CGFloat farthest = -1;
    for (NSUInteger i = 0; i < 4; ++i) {
        CGFloat dx = (corners[i].x-u)*width, dy = (corners[i].y-v)*height;
        CGFloat dist = dx*dx + dy*dy;
        if (dist > farthest) { farthest = dist; end = corners[i]; }
    }
    CGFloat dx = end.x-u, dy = end.y-v;
    // Extend slightly beyond the furthest edge so the wash reaches every row.
    CGPoint expandedEnd = CGPointMake(u + dx * 1.14, v + dy * 1.14);
    CGPoint start = CGPointMake(u + dx*0.015, v + dy*0.015);
    UIColor *core = [tint colorWithAlphaComponent:0.52];
    UIColor *middle = [tint colorWithAlphaComponent:0.34];
    UIColor *edge = [tint colorWithAlphaComponent:0.09];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [glow removeAllAnimations];
    glow.mask = nil;
    if (glow.superlayer != layout.layer) [layout.layer addSublayer:glow];
    glow.frame = bounds;
    glow.startPoint = CGPointMake(u,v);
    glow.endPoint = expandedEnd;
    glow.colors = @[(__bridge id)core.CGColor, (__bridge id)middle.CGColor, (__bridge id)edge.CGColor];
    glow.locations = @[@0.0, @0.56, @1.0];
    glow.opacity = 1.0;
    [CATransaction commit];

    CAKeyframeAnimation *wave = [CAKeyframeAnimation animationWithKeyPath:@"endPoint"];
    wave.values = @[[NSValue valueWithCGPoint:start], [NSValue valueWithCGPoint:expandedEnd]];
    wave.keyTimes = @[@0, @1];
    wave.duration = 0.62;
    wave.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [glow addAnimation:wave forKey:@"KeyboardGlow.wave"];
    CABasicAnimation *bloom = [CABasicAnimation animationWithKeyPath:@"opacity"];
    bloom.fromValue = @0.92; bloom.toValue = @0.68; bloom.duration = 0.48;
    bloom.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [glow addAnimation:bloom forKey:@"KeyboardGlow.bloom"];
    (void)generation;
}

void keyboardglow_endGlow(UIView *layout, BOOL fade) {
    if (!NSThread.isMainThread) return;
    CALayer *base = objc_getAssociatedObject(layout, &keyboardglow_pressGlowKey);
    if (![base isKindOfClass:CAGradientLayer.class]) return;
    CAGradientLayer *glow = (CAGradientLayer *)base;
    NSUInteger generation = keyboardglow_advancePressGeneration(layout);
    if (!fade || UIAccessibilityIsReduceMotionEnabled() || !layout.window) {
        [glow removeAllAnimations];
        [glow removeFromSuperlayer];
        objc_setAssociatedObject(layout, &keyboardglow_pressGlowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    CAGradientLayer *presentation = (CAGradientLayer *)glow.presentationLayer;
    float startOpacity = presentation ? presentation.opacity : glow.opacity;
    CGPoint origin = presentation ? presentation.startPoint : glow.startPoint;
    CGPoint edge = presentation ? presentation.endPoint : glow.endPoint;
    [glow removeAllAnimations];

    // A transparent-to-opaque radial mask grows from the pressed key outward.
    // The expanding clear center makes the disappearance front travel outward,
    // rather than dimming the entire keyboard at once.
    CAGradientLayer *mask = [CAGradientLayer layer];
    mask.type = kCAGradientLayerRadial;
    mask.frame = glow.bounds;
    mask.startPoint = origin;
    CGPoint initial = CGPointMake(origin.x + (edge.x-origin.x)*0.006,
                                  origin.y + (edge.y-origin.y)*0.006);
    mask.endPoint = edge;
    mask.colors = @[(id)UIColor.clearColor.CGColor, (id)UIColor.whiteColor.CGColor];
    mask.locations = @[@0.0, @1.0];
    glow.mask = mask;

    CAKeyframeAnimation *clearFront = [CAKeyframeAnimation animationWithKeyPath:@"endPoint"];
    clearFront.values = @[[NSValue valueWithCGPoint:initial], [NSValue valueWithCGPoint:edge]];
    clearFront.keyTimes = @[@0, @1];
    clearFront.duration = 0.46;
    clearFront.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
    [mask addAnimation:clearFront forKey:@"KeyboardGlow.clear-outward"];
    CABasicAnimation *release = [CABasicAnimation animationWithKeyPath:@"opacity"];
    release.fromValue = @(startOpacity); release.toValue = @0; release.duration = 0.46;
    release.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    release.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [CATransaction begin];
    [CATransaction setCompletionBlock:^{
        NSNumber *current = objc_getAssociatedObject(layout, &keyboardglow_pressGenerationKey);
        if (current.unsignedIntegerValue == generation &&
            objc_getAssociatedObject(layout, &keyboardglow_pressGlowKey) == glow) {
            [glow removeFromSuperlayer];
            objc_setAssociatedObject(layout, &keyboardglow_pressGlowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }];
    [CATransaction setDisableActions:YES];
    glow.opacity = 0;
    [CATransaction setDisableActions:NO];
    [glow addAnimation:release forKey:@"KeyboardGlow.release"];
    [CATransaction commit];
}
