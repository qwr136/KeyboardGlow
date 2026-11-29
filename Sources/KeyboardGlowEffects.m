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

@interface KeyboardGlowWaveSet : NSObject
@property(nonatomic, strong) NSMutableArray<CALayer *> *keyboardglow_waves;
@end
@implementation KeyboardGlowWaveSet
@end

static char keyboardglow_appearanceKey;
static char keyboardglow_waveSetKey;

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

static CGPoint keyboardglow_waveRayEnd(CGPoint center, CGPoint direction, CGRect keyFrame) {
    CGFloat tx = direction.x > 1e-5 ? (CGRectGetMaxX(keyFrame)-center.x)/direction.x :
                 direction.x < -1e-5 ? (CGRectGetMinX(keyFrame)-center.x)/direction.x : CGFLOAT_MAX;
    CGFloat ty = direction.y > 1e-5 ? (CGRectGetMaxY(keyFrame)-center.y)/direction.y :
                 direction.y < -1e-5 ? (CGRectGetMinY(keyFrame)-center.y)/direction.y : CGFLOAT_MAX;
    CGFloat t = MIN(tx > 0 ? tx : CGFLOAT_MAX, ty > 0 ? ty : CGFLOAT_MAX);
    return isfinite(t) && t < CGFLOAT_MAX ? CGPointMake(center.x + direction.x*t, center.y + direction.y*t) : center;
}

static UIBezierPath *keyboardglow_contourPath(CGPoint center, CGRect startFrame,
                                               CGSize size, CGFloat progress,
                                               CGFloat spacing, CGFloat phase) {
    CGPoint corners[] = {CGPointZero, CGPointMake(size.width,0),
        CGPointMake(0,size.height), CGPointMake(size.width,size.height)};
    CGFloat outer = 0;
    for (NSUInteger i=0; i<4; ++i) outer = MAX(outer, hypot(corners[i].x-center.x,corners[i].y-center.y));
    outer += 12.0 + spacing;
    BOOL hasStart = CGRectContainsPoint(CGRectInset(startFrame,-1,-1),center) &&
                    startFrame.size.width > 2 && startFrame.size.height > 2;
    const NSUInteger samples = 96;
    UIBezierPath *path = [UIBezierPath bezierPath];
    for (NSUInteger i=0; i<samples; ++i) {
        CGFloat angle = (CGFloat)i * (2.0*M_PI/(CGFloat)samples);
        CGPoint dir = CGPointMake(cos(angle),sin(angle));
        CGFloat inner = 9.0;
        if (hasStart) {
            CGPoint edge = keyboardglow_waveRayEnd(center,dir,startFrame);
            inner = MAX(4.0,hypot(edge.x-center.x,edge.y-center.y));
        }
        CGFloat radius = inner + (outer-inner)*progress + spacing;
        CGFloat amp = MIN(3.6,MAX(0.6,radius*0.018));
        CGFloat contour = 0.50*sin(angle*3.0+phase) + 0.29*sin(angle*6.0-phase*0.73) +
                          0.14*cos(angle*9.0+phase*0.51) + 0.07*sin(angle*13.0-phase);
        radius += amp*contour;
        CGPoint point=CGPointMake(center.x+dir.x*radius,center.y+dir.y*radius);
        if (i==0) [path moveToPoint:point]; else [path addLineToPoint:point];
    }
    [path closePath];
    return path;
}

static void keyboardglow_removeWave(UIView *layout, CALayer *container) {
    [container removeAllAnimations];
    [container removeFromSuperlayer];
    KeyboardGlowWaveSet *set=objc_getAssociatedObject(layout,&keyboardglow_waveSetKey);
    [set.keyboardglow_waves removeObjectIdenticalTo:container];
    if (!set.keyboardglow_waves.count)
        objc_setAssociatedObject(layout,&keyboardglow_waveSetKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

BOOL keyboardglow_showGlow(UIView *layout, CGPoint touchPoint, CGRect keyFrameInLayout, UIColor *tint) {
    CGRect bounds=layout.bounds;
    if (!NSThread.isMainThread || !layout.window || CGRectIsEmpty(bounds) ||
        !isfinite(touchPoint.x) || !isfinite(touchPoint.y) || !CGRectContainsPoint(bounds,touchPoint) ||
        ![tint isKindOfClass:UIColor.class]) return NO;
    CGSize size=bounds.size;
    CGPoint center=CGPointMake(touchPoint.x-CGRectGetMinX(bounds),touchPoint.y-CGRectGetMinY(bounds));
    CGRect localKey=CGRectOffset(keyFrameInLayout,-CGRectGetMinX(bounds),-CGRectGetMinY(bounds));
    if (!keyboardglow_canPlaceCap(keyFrameInLayout,bounds)) localKey=CGRectNull;
    CGFloat hue=0, saturation=0, brightness=0, inputAlpha=1;
    if ([tint getHue:&hue saturation:&saturation brightness:&brightness alpha:&inputAlpha])
        tint=[UIColor colorWithHue:hue saturation:MIN(saturation,0.46)
                        brightness:MIN(brightness,0.94) alpha:1.0];
    (void)inputAlpha;

    KeyboardGlowWaveSet *set=objc_getAssociatedObject(layout,&keyboardglow_waveSetKey);
    if (!set) { set=[KeyboardGlowWaveSet new]; set.keyboardglow_waves=[NSMutableArray array];
        objc_setAssociatedObject(layout,&keyboardglow_waveSetKey,set,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    const NSUInteger maxWaves=8;
    while (set.keyboardglow_waves.count>=maxWaves) keyboardglow_removeWave(layout,set.keyboardglow_waves.firstObject);

    CALayer *container=[CALayer layer];
    container.name=@"KeyboardGlow.contour-wave";
    container.bounds=CGRectMake(0,0,size.width,size.height);
    container.position=CGPointMake(CGRectGetMidX(bounds),CGRectGetMidY(bounds));
    container.masksToBounds=YES;
    container.allowsGroupOpacity=YES;
    container.zPosition=999;
    [layout.layer addSublayer:container];
    [set.keyboardglow_waves addObject:container];

    CGFloat keyRadius = (!CGRectIsNull(localKey) && !CGRectIsEmpty(localKey))
        ? MAX(CGRectGetWidth(localKey), CGRectGetHeight(localKey)) * 0.78 : 28.0;
    CAGradientLayer *core = [CAGradientLayer layer];
    core.name = @"KeyboardGlow.contour-core";
    core.type = kCAGradientLayerRadial;
    core.frame = CGRectMake(center.x-keyRadius, center.y-keyRadius, keyRadius*2.0, keyRadius*2.0);
    core.startPoint = CGPointMake(0.5,0.5);
    core.endPoint = CGPointMake(1.0,1.0);
    UIColor *coreColor = [tint colorWithAlphaComponent:0.14];
    core.colors = @[(id)coreColor.CGColor,(id)[tint colorWithAlphaComponent:0.045].CGColor,
                    (id)UIColor.clearColor.CGColor];
    core.locations = @[@0.0,@0.58,@1.0];
    [container addSublayer:core];

    const NSUInteger ringCount=7;
    const CFTimeInterval ringDelay=0.018, ringDuration=0.39;
    CGFloat phase=(CGFloat)arc4random_uniform(10000)/10000.0*2.0*M_PI;
    UIColor *waveColor=tint;
    for (NSUInteger ring=0; ring<ringCount; ++ring) {
        CGFloat spacing=(CGFloat)ring*3.4;
        UIBezierPath *p0=keyboardglow_contourPath(center,localKey,size,0,spacing,phase+ring*0.045);
        UIBezierPath *p1=keyboardglow_contourPath(center,localKey,size,0.52,spacing,phase+0.23+ring*0.045);
        UIBezierPath *p2=keyboardglow_contourPath(center,localKey,size,1,spacing,phase+0.43+ring*0.045);
        CGFloat width=1.05+(CGFloat)(ring%3)*0.12;
        CGFloat delay=(CGFloat)ring*ringDelay;
        CAShapeLayer *halo=[CAShapeLayer layer];
        halo.name=@"KeyboardGlow.contour-halo"; halo.frame=container.bounds;
        halo.fillColor=UIColor.clearColor.CGColor;
        halo.strokeColor=[[waveColor colorWithAlphaComponent:0.15] CGColor];
        halo.lineWidth=width*5.0; halo.lineJoin=kCALineJoinRound; halo.lineCap=kCALineCapRound;
        CAShapeLayer *line=[CAShapeLayer layer];
        line.name=@"KeyboardGlow.contour-line"; line.frame=container.bounds;
        line.fillColor=UIColor.clearColor.CGColor;
        line.strokeColor=[[waveColor colorWithAlphaComponent:0.78] CGColor];
        line.lineWidth=width; line.lineJoin=kCALineJoinRound; line.lineCap=kCALineCapRound;
        [container addSublayer:halo]; [container addSublayer:line];
        NSArray *paths=@[(__bridge id)p0.CGPath,(__bridge id)p1.CGPath,(__bridge id)p2.CGPath];
        NSArray *times=@[@0,@0.58,@1];
        for (CAShapeLayer *shape in @[halo,line]) {
            shape.path=p0.CGPath;
            shape.opacity=0;
            CAKeyframeAnimation *pathAnim=[CAKeyframeAnimation animationWithKeyPath:@"path"];
            pathAnim.values=paths; pathAnim.keyTimes=times; pathAnim.duration=ringDuration;
            pathAnim.fillMode=kCAFillModeBoth;
            pathAnim.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
            CAKeyframeAnimation *alpha=[CAKeyframeAnimation animationWithKeyPath:@"opacity"];
            alpha.values= shape==line ? @[@0.84,@0.40,@0] : @[@0.46,@0.20,@0];
            alpha.keyTimes=times; alpha.duration=ringDuration;
            alpha.fillMode=kCAFillModeBoth;
            CAAnimationGroup *group=[CAAnimationGroup animation];
            group.animations=@[pathAnim,alpha]; group.duration=ringDuration;
            group.beginTime=CACurrentMediaTime()+delay; group.fillMode=kCAFillModeForwards;
            group.removedOnCompletion=NO;
            [shape addAnimation:group forKey:@"KeyboardGlow.contour-flow"];
        }
    }
    __weak UIView *weakLayout=layout; __weak CALayer *weakContainer=container;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((ringDuration+(ringCount-1)*ringDelay+0.08)*NSEC_PER_SEC)),
                   dispatch_get_main_queue(),^{
        UIView *strongLayout=weakLayout; CALayer *strongContainer=weakContainer;
        if (strongLayout && strongContainer) keyboardglow_removeWave(strongLayout,strongContainer);
    });
    return YES;
}

void keyboardglow_endGlow(UIView *layout, BOOL clearAll) {
    if (!NSThread.isMainThread) return;
    if (!clearAll) return; // touch-up must not truncate a running wave
    KeyboardGlowWaveSet *set=objc_getAssociatedObject(layout,&keyboardglow_waveSetKey);
    for (CALayer *wave in set.keyboardglow_waves.copy) keyboardglow_removeWave(layout,wave);
}
