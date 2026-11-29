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

void keyboardglow_showGlow(UIView *layout, CGRect frame) {
    if (!NSThread.isMainThread || !layout.window || !keyboardglow_canPlaceCap(frame, layout.bounds)) return;
    CAShapeLayer *glow = objc_getAssociatedObject(layout, &keyboardglow_pressGlowKey);
    if (!glow) {
        glow = [CAShapeLayer layer];
        glow.name = @"KeyboardGlow.press";
        glow.zPosition = 10;
        glow.fillColor = nil;
        UIColor *tint = [UIColor colorWithRed:0.44 green:0.83 blue:1.0 alpha:1];
        glow.strokeColor = tint.CGColor;
        glow.shadowColor = tint.CGColor;
        glow.shadowRadius = 4;
        glow.shadowOpacity = 0.85;
        glow.shadowOffset = CGSizeZero;
        glow.lineWidth = 1.65;
        objc_setAssociatedObject(layout, &keyboardglow_pressGlowKey, glow, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [glow removeAllAnimations];
    if (glow.superlayer != layout.layer) [layout.layer addSublayer:glow];
    glow.frame = frame;
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(glow.bounds, 1, 1)
                                                   cornerRadius:MIN(6.0, frame.size.height * 0.2)];
    glow.path = path.CGPath;
    glow.shadowPath = [UIBezierPath bezierPathWithRoundedRect:glow.bounds cornerRadius:6].CGPath;
    glow.opacity = 0;
    // Hard timeout even if UIKit changes layout before sending the release.
    CAKeyframeAnimation *pulse = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    pulse.values = @[@1, @1, @0];
    pulse.keyTimes = @[@0, @0.83, @1];
    pulse.duration = 1.20;
    [glow addAnimation:pulse forKey:@"KeyboardGlow.press"];
    [CATransaction commit];
}

void keyboardglow_endGlow(UIView *layout, BOOL fade) {
    if (!NSThread.isMainThread) return;
    CAShapeLayer *glow = objc_getAssociatedObject(layout, &keyboardglow_pressGlowKey);
    if (!glow) return;
    if (!fade || UIAccessibilityIsReduceMotionEnabled()) {
        [glow removeAllAnimations];
        [glow removeFromSuperlayer];
        objc_setAssociatedObject(layout, &keyboardglow_pressGlowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    CALayer *presentation = glow.presentationLayer;
    float start = presentation ? presentation.opacity : ([glow animationForKey:@"KeyboardGlow.press"] ? 1 : 0);
    [glow removeAllAnimations];
    if (start <= 0) return;
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:@"opacity"];
    animation.fromValue = @(start);
    animation.toValue = @0;
    animation.duration = 0.20;
    animation.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [glow addAnimation:animation forKey:@"KeyboardGlow.release"];
}
