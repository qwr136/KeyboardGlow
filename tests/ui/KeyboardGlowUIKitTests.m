#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <math.h>
#import "KeyboardGlowEffects.h"
#import "KeyboardGlowStyle.h"

// This is an isolated UIKit fixture, NOT an Apple keyboard/private-class imitation.
static NSMutableArray *results;
static UIWindow *testWindow;
static UIView *layout;
static NSHashTable *livePressed, *liveSets;
static CFTimeInterval suiteStart;
static __weak CALayer *keyboardglow_detachedGlyph;
static void keyboardglow_uikitCheck(BOOL ok, NSString *message) {
    if (!ok) @throw [NSException exceptionWithName:@"UIKitAssertion" reason:message userInfo:nil];
}
static void keyboardglow_uikitWriteProgress(void) {
    if (!results) return;
    NSUInteger failures=0;
    for (NSDictionary *c in results) if (![c[@"passed"] boolValue]) failures++;
    NSDictionary *progress=@{@"suite":@"KeyboardGlowEffectsUIKit",@"completed":@NO,
        @"main_thread":@(NSThread.isMainThread),@"cases":[results copy],
        @"total":@(results.count),@"passed":@(results.count-failures),@"failed":@(failures)};
    NSData *data=[NSJSONSerialization dataWithJSONObject:progress options:NSJSONWritingPrettyPrinted error:nil];
    NSString *documents=NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
    if (data && documents.length) [data writeToFile:[documents stringByAppendingPathComponent:@"KeyboardGlowEffectsUIKit-progress.json"] atomically:YES];
}
static void keyboardglow_uikitCase(NSString *name, void (^body)(void)) {
    @autoreleasepool {
        CFTimeInterval start = CACurrentMediaTime();
        @try { body(); [results addObject:@{@"name":name,@"passed":@YES,@"seconds":@(CACurrentMediaTime()-start)}]; }
        @catch (NSException *e) { [results addObject:@{@"name":name,@"passed":@NO,@"error":e.reason ?: e.name,@"seconds":@(CACurrentMediaTime()-start)}]; }
        keyboardglow_uikitWriteProgress();
    }
}
// Observe production-state lifetime without reading/guessing association keys.
// Use a compiler-generated Objective-C init IMP, preserving init's ARC +1 ABI.
// The production subclasses inherit NSObject init; no superclass state is skipped.
@interface KeyboardGlowUIKitKGStateLifetimeProbe : NSObject
@end
@implementation KeyboardGlowUIKitKGStateLifetimeProbe
- (instancetype)init {
    self = [super init];
    if (self) {
        if ([NSStringFromClass(self.class) isEqual:@"KeyboardGlowPressedTint"]) [livePressed addObject:self];
        if ([NSStringFromClass(self.class) isEqual:@"KeyboardGlowPressedTintSet"]) [liveSets addObject:self];
    }
    return self;
}
@end
static void keyboardglow_uikitObserve(NSString *name, NSHashTable *table) {
    (void)table;
    Class cls = NSClassFromString(name);
    keyboardglow_uikitCheck(cls != Nil && class_getSuperclass(cls) == NSObject.class, [@"unexpected production class: " stringByAppendingString:name]);
    Method inherited = class_getInstanceMethod(cls, @selector(init));
    keyboardglow_uikitCheck(method_getImplementation(inherited) == method_getImplementation(class_getInstanceMethod(NSObject.class,@selector(init))), @"state init must be inherited from NSObject");
    Method probe = class_getInstanceMethod(KeyboardGlowUIKitKGStateLifetimeProbe.class,@selector(init));
    keyboardglow_uikitCheck(class_addMethod(cls,@selector(init),method_getImplementation(probe),method_getTypeEncoding(probe)),@"install lifetime-only init observer");
}
static UIImage *keyboardglow_uikitImage(UIColor *color) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1; format.opaque = NO;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(20,20) format:format]
        imageWithActions:^(UIGraphicsImageRendererContext *context) { [color setFill]; UIRectFill(CGRectMake(0,0,20,20)); }];
}
@interface KeyboardGlowUIKitKGFixture : NSObject
@property(nonatomic,strong) UIView *key;
@property(nonatomic,strong) KeyboardGlowLayers *layers;
@end
@implementation KeyboardGlowUIKitKGFixture
@end
static KeyboardGlowUIKitKGFixture *keyboardglow_uikitFixture(void) {
    KeyboardGlowUIKitKGFixture *f = [KeyboardGlowUIKitKGFixture new];
    f.key = [[UIView alloc] initWithFrame:CGRectMake(32,40,100,44)];
    f.key.backgroundColor = UIColor.clearColor;
    [layout addSubview:f.key];
    f.layers = [KeyboardGlowLayers new];
    f.layers.keyboardglow_separate = 5;
    CALayer *bg = [CALayer layer]; bg.frame = CGRectMake(2,2,96,40);
    bg.contents = (__bridge id)keyboardglow_uikitImage(UIColor.whiteColor).CGImage;
    bg.contentsScale = 1; [f.key.layer addSublayer:bg];
    CALayer *glyph = [CALayer layer]; glyph.frame = CGRectMake(48,20,4,4);
    glyph.contents = (__bridge id)keyboardglow_uikitImage(UIColor.blackColor).CGImage;
    [f.key.layer addSublayer:glyph];
    f.layers.keyboardglow_background = bg; f.layers.keyboardglow_glyph = glyph;
    return f;
}
static NSArray<UILabel *> *keyboardglow_uikitLabels(UIView *key) {
    NSMutableArray *a = [NSMutableArray array];
    for (UIView *v in key.subviews) if ([v isKindOfClass:UILabel.class]) [a addObject:v];
    return a;
}
static CALayer *keyboardglow_uikitNamed(CALayer *root, NSString *name) {
    for (CALayer *layer in root.sublayers) if ([layer.name isEqual:name]) return layer;
    return nil;
}
static CALayer *keyboardglow_uikitExtra(KeyboardGlowUIKitKGFixture *f) {
    for (CALayer *l in f.key.layer.sublayers)
        if (l != f.layers.keyboardglow_background && l != f.layers.keyboardglow_glyph &&
            ![l.delegate isKindOfClass:UIView.class]) return l;
    return nil;
}
static void keyboardglow_uikitReset(void) {
    keyboardglow_endGlow(layout, YES);
    for (UIView *key in layout.subviews.copy) { keyboardglow_restoreKey(key); [key removeFromSuperview]; }
    layout.bounds = CGRectMake(0,0,300,260);
    [CATransaction flush];
}
// Capture the fixture's actual CALayer tree. RGBA conversion is explicit, not a
// screenshot, source-string assertion, or a claim about Apple's keyboard pixels.
static NSArray<NSNumber *> *keyboardglow_uikitPixel(UIView *view, CGPoint point) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1; format.opaque = YES;
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:view.bounds.size format:format]
        imageWithActions:^(UIGraphicsImageRendererContext *ctx) { [view.layer renderInContext:ctx.CGContext]; }];
    // Crop first, then convert just one pixel: no bitmap row-orientation assumption.
    CGImageRef crop = CGImageCreateWithImageInRect(image.CGImage,CGRectMake(floor(point.x),floor(point.y),1,1));
    keyboardglow_uikitCheck(crop != NULL, @"sample point is inside rendered image");
    unsigned char bytes[4] = {0,0,0,0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(bytes,1,1,8,4,space,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    keyboardglow_uikitCheck(context != NULL, @"RGBA render context");
    CGContextDrawImage(context,CGRectMake(0,0,1,1),crop);
    NSArray *rgba = @[@(bytes[0]),@(bytes[1]),@(bytes[2]),@(bytes[3])];
    CGContextRelease(context); CGColorSpaceRelease(space); CGImageRelease(crop);
    return rgba;
}
static void keyboardglow_uikitRedAt(UIView *view, CGPoint point) {
    NSArray *p = keyboardglow_uikitPixel(view,point);
    keyboardglow_uikitCheck([p[0] intValue] > 230 && [p[1] intValue] < 210 && [p[2] intValue] < 210,
          [NSString stringWithFormat:@"untinted/inset pixel %@ => %@",NSStringFromCGPoint(point),p]);
}
static void keyboardglow_uikitEdges(UIView *view, CGRect r) {
    keyboardglow_uikitRedAt(view,CGPointMake(CGRectGetMidX(r),CGRectGetMinY(r)+0.5));
    keyboardglow_uikitRedAt(view,CGPointMake(CGRectGetMidX(r),CGRectGetMaxY(r)-0.5));
    keyboardglow_uikitRedAt(view,CGPointMake(CGRectGetMinX(r)+0.5,CGRectGetMidY(r)));
    keyboardglow_uikitRedAt(view,CGPointMake(CGRectGetMaxX(r)-0.5,CGRectGetMidY(r)));
}
#include "PlainDisplayFixtures.inc"
#include "KeyboardGlowNativeTests.inc"
#include "KeyboardGlowRecoveryTests.inc"
static void keyboardglow_uikitSynchronousCases(void) {
    keyboardglow_uikitPlainDisplayCases();
    keyboardglow_runNativeTests();
    keyboardglow_uikitRecoveryCases();
    keyboardglow_uikitCase(@"production-style-color", ^{
        keyboardglow_uikitCheck([keyboardglow_validTitle(@"  fixture  ") isEqual:@"fixture"],@"production title parser");
        keyboardglow_uikitCheck(keyboardglow_colorFromHex(@"#FF0000") != nil,@"production color parser");
    });
    keyboardglow_uikitCase(@"appearance-safe-separate-layers", ^{
        keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *f = keyboardglow_uikitFixture();
        keyboardglow_applyKeyAppearance(f.key,f.layers,@"fixture",UIColor.redColor);
        keyboardglow_uikitCheck(keyboardglow_uikitLabels(f.key).count == 1 && f.layers.keyboardglow_glyph.hidden,@"label replaces native glyph");
        keyboardglow_uikitCheck(keyboardglow_spaceAppearanceState(f.key) == 31u,@"label visible in actual UIWindow");
        CALayer *tint = keyboardglow_uikitExtra(f); keyboardglow_uikitCheck(tint && tint.mask.contents == f.layers.keyboardglow_background.contents,@"native background mask");
        NSArray *ls = f.key.layer.sublayers;
        keyboardglow_uikitCheck([ls indexOfObject:tint] > [ls indexOfObject:f.layers.keyboardglow_background] &&
              [ls indexOfObject:tint] < [ls indexOfObject:f.layers.keyboardglow_glyph],@"tint below glyph");
        keyboardglow_uikitCheck(CGRectEqualToRect(tint.frame,f.layers.keyboardglow_background.frame),@"no extra inset");
    });
    keyboardglow_uikitCase(@"redraw-preserves-label-and-hides-native-glyph", ^{
        keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *f = keyboardglow_uikitFixture();
        keyboardglow_applyKeyAppearance(f.key,f.layers,@"fixture",UIColor.redColor);
        UILabel *label = keyboardglow_uikitLabels(f.key).firstObject;
        f.layers.keyboardglow_glyph.hidden = NO; // a native redraw just made it visible again
        keyboardglow_uikitCheck(keyboardglow_preserveSpaceLabelForRedraw(f.key),@"pre-redraw handler accepted");
        keyboardglow_uikitCheck(keyboardglow_uikitLabels(f.key).firstObject == label && label.superview == f.key,@"no destructive label removal");
        keyboardglow_uikitCheck(f.layers.keyboardglow_glyph.hidden,@"native glyph immediately hidden");
        keyboardglow_applyKeyAppearance(f.key,f.layers,@"fixture",UIColor.redColor);
        keyboardglow_uikitCheck(keyboardglow_uikitLabels(f.key).count == 1 && keyboardglow_uikitLabels(f.key).firstObject == label,@"redraw idempotent");
    });
    keyboardglow_uikitCase(@"transient-detach-preserves-space-title", ^{
        keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *f=keyboardglow_uikitFixture();
        keyboardglow_applyKeyAppearance(f.key,f.layers,@"fixture",UIColor.redColor);
        UILabel *label=keyboardglow_uikitLabels(f.key).firstObject;
        [f.key removeFromSuperview]; f.layers.keyboardglow_glyph.hidden=NO;
        keyboardglow_uikitCheck(keyboardglow_preserveSpaceLabelForRedraw(f.key),@"same key keeps its visible title during temporary detach");
        keyboardglow_uikitCheck(label.superview==f.key && f.layers.keyboardglow_glyph.hidden,@"detached interval retains custom glyph and hides native glyph");
        [layout addSubview:f.key];
        keyboardglow_uikitCheck(keyboardglow_spaceAppearanceState(f.key)==31u,@"same key restores fully visible after reattach");
    });
    keyboardglow_uikitCase(@"glyph-identity-change-and-restore-all", ^{
        keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *f = keyboardglow_uikitFixture();
        @autoreleasepool {
        keyboardglow_applyKeyAppearance(f.key,f.layers,@"fixture",UIColor.redColor);
        UILabel *label = keyboardglow_uikitLabels(f.key).firstObject;
        CALayer *old = f.layers.keyboardglow_glyph;
        CALayer *replacement = [CALayer layer]; replacement.frame = old.frame; replacement.contents = old.contents;
        [f.key.layer addSublayer:replacement]; f.layers.keyboardglow_glyph = replacement;
        keyboardglow_applyKeyAppearance(f.key,f.layers,@"fixture2",UIColor.blueColor);
        keyboardglow_uikitCheck(old.hidden && replacement.hidden,@"both original glyph identities remain suppressed");
        keyboardglow_uikitCheck(keyboardglow_uikitLabels(f.key).count == 1 && keyboardglow_uikitLabels(f.key).firstObject == label,@"reuse label across glyph identity");
        keyboardglow_restoreKey(f.key);
        keyboardglow_uikitCheck(!old.hidden && !replacement.hidden,@"restore every original glyph, not only latest");
        keyboardglow_uikitCheck(keyboardglow_uikitLabels(f.key).count == 0 && keyboardglow_spaceAppearanceState(f.key) == 0,@"no appearance state");
        [old removeFromSuperlayer]; keyboardglow_detachedGlyph=old; old = nil;
        }
        [CATransaction flush]; // CA may retain a detached layer until its transaction/frame commits.
        keyboardglow_uikitCheck(f.key.layer.sublayers.count == 2,@"only native background and replacement remain");
    });
    keyboardglow_uikitCase(@"appearance-rejects-combined-offwindow-and-disabled", ^{
        keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *f = keyboardglow_uikitFixture();
        keyboardglow_applyKeyAppearance(f.key,f.layers,@"fixture",UIColor.redColor);
        f.layers.keyboardglow_combined = 1;
        keyboardglow_applyKeyAppearance(f.key,f.layers,@"fixture",UIColor.redColor);
        keyboardglow_uikitCheck(!keyboardglow_uikitLabels(f.key).count && !f.layers.keyboardglow_glyph.hidden && !keyboardglow_uikitExtra(f),@"combined layer restores state");
        f.layers.keyboardglow_combined = 0;
        keyboardglow_applyKeyAppearance(f.key,f.layers,@"fixture",UIColor.redColor);
        [f.key removeFromSuperview];
        keyboardglow_applyKeyAppearance(f.key,f.layers,@"fixture",UIColor.redColor);
        keyboardglow_uikitCheck(!keyboardglow_uikitLabels(f.key).count && !f.layers.keyboardglow_glyph.hidden,@"off-window apply clears existing appearance");
        [layout addSubview:f.key];
        keyboardglow_applyKeyAppearance(f.key,f.layers,@"fixture",UIColor.redColor);
        keyboardglow_applyKeyAppearance(f.key,f.layers,nil,nil);
        keyboardglow_uikitCheck(!keyboardglow_uikitLabels(f.key).count && !keyboardglow_uikitExtra(f),@"disabled appearance clears");
    });
    keyboardglow_uikitCase(@"appearance-boundary-pixels-no-two-point-inset", ^{
        keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *f = keyboardglow_uikitFixture();
        keyboardglow_applyKeyAppearance(f.key,f.layers,nil,UIColor.redColor);
        keyboardglow_uikitEdges(f.key,f.layers.keyboardglow_background.frame);
        NSArray *glyph = keyboardglow_uikitPixel(f.key,CGPointMake(50,22));
        keyboardglow_uikitCheck([glyph[0] intValue] < 30 && [glyph[1] intValue] < 30,@"native glyph not covered by tint");
    });
    keyboardglow_uikitCase(@"pressed-key-mask-order-and-boundary-pixels", ^{
        keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *f = keyboardglow_uikitFixture(); const char *reason = NULL;
        keyboardglow_uikitCheck(keyboardglow_showPressedKey(layout,f.key,f.layers,UIColor.redColor,&reason),@"pressed key accepted");
        keyboardglow_uikitCheck(reason && strcmp(reason,"pressed-key-background-changed") == 0,@"success reason");
        CALayer *tint = keyboardglow_uikitNamed(f.key.layer,@"KeyboardGlow.pressed-key-background");
        keyboardglow_uikitCheck(tint && tint.mask.contents == f.layers.keyboardglow_background.contents,@"mask copies native image");
        keyboardglow_uikitCheck(CGRectEqualToRect(tint.frame,f.layers.keyboardglow_background.frame),@"exact background geometry");
        NSArray *ls = f.key.layer.sublayers;
        keyboardglow_uikitCheck([ls indexOfObject:tint] == [ls indexOfObject:f.layers.keyboardglow_background]+1 &&
              [ls indexOfObject:tint] < [ls indexOfObject:f.layers.keyboardglow_glyph],@"background < tint < glyph");
        keyboardglow_uikitEdges(f.key,tint.frame);
        NSArray *p = keyboardglow_uikitPixel(f.key,CGPointMake(50,22)); keyboardglow_uikitCheck([p[0] intValue] < 30,@"glyph remains black");
        keyboardglow_endGlow(layout,YES);
        keyboardglow_uikitCheck(!tint.superlayer,@"disable removes pressed layer");
    });
    keyboardglow_uikitCase(@"pressed-frame-layout-coordinates-and-exact-geometry", ^{
        keyboardglow_uikitReset(); layout.bounds = CGRectMake(11,13,300,260);
        CGRect frame = CGRectMake(37,51,120,42); const char *reason = NULL;
        keyboardglow_uikitCheck(keyboardglow_showPressedFrame(layout,frame,UIColor.redColor,&reason),@"layout frame accepted");
        CALayer *tint = keyboardglow_uikitNamed(layout.layer,@"KeyboardGlow.pressed-key-frame-fallback");
        keyboardglow_uikitCheck(CGRectEqualToRect(tint.frame,frame),@"must use supplied layout coordinates without inset/offset");
        keyboardglow_uikitCheck(fabs(tint.opacity-0.42) < 0.001 && CGColorEqualToColor(tint.backgroundColor,UIColor.redColor.CGColor),@"temporary color/opacity");
        keyboardglow_uikitCheck(reason && strcmp(reason,"pressed-key-frame-fallback-applied") == 0,@"frame success reason");
        keyboardglow_endGlow(layout,NO); keyboardglow_uikitCheck(tint.superlayer == layout.layer,@"non-clearing end leaves active layer");
        keyboardglow_endGlow(layout,YES); keyboardglow_uikitCheck(!tint.superlayer,@"disabled clears frame layer");
    });
    keyboardglow_uikitCase(@"native-geometry-preserves-frame-radius-and-selected-corners", ^{
        keyboardglow_uikitReset(); CGRect frame = CGRectMake(37,51,120,42); CGFloat radius = 6;
        UIRectCorner corners = UIRectCornerTopLeft | UIRectCornerBottomRight;
        keyboardglow_uikitCheck(keyboardglow_showPressedGeometry(layout,frame,radius,corners,UIColor.redColor,NULL),@"native geometry accepted");
        CALayer *tint = keyboardglow_uikitNamed(layout.layer,@"KeyboardGlow.pressed-key-frame-fallback");
        keyboardglow_uikitCheck(CGRectEqualToRect(tint.frame,frame),@"native geometry is not inset");
        CAShapeLayer *mask = (id)tint.mask;
        CGPathRef expected = [UIBezierPath bezierPathWithRoundedRect:tint.bounds byRoundingCorners:corners cornerRadii:CGSizeMake(radius,radius)].CGPath;
        keyboardglow_uikitCheck([mask isKindOfClass:CAShapeLayer.class] && CGPathEqualToPath(mask.path,expected),@"system radius and selected corners preserved exactly");
        keyboardglow_uikitEdges(layout,frame); keyboardglow_uikitRedAt(layout,CGPointMake(CGRectGetMidX(frame),CGRectGetMidY(frame)));
        keyboardglow_endGlow(layout,YES);
        keyboardglow_uikitCheck(!keyboardglow_showPressedGeometry(layout,frame,NAN,corners,UIColor.redColor,NULL),@"nonfinite radius refused");
        keyboardglow_uikitCheck(!keyboardglow_showPressedGeometry(layout,frame,30,corners,UIColor.redColor,NULL),@"oversized radius refused");
    });
    keyboardglow_uikitCase(@"pressed-frame-boundary-pixels", ^{
        keyboardglow_uikitReset(); CGRect frame = CGRectMake(37,51,120,42);
        keyboardglow_uikitCheck(keyboardglow_showPressedFrame(layout,frame,UIColor.redColor,NULL),@"frame accepted");
        keyboardglow_uikitEdges(layout,frame); keyboardglow_uikitRedAt(layout,CGPointMake(CGRectGetMidX(frame),CGRectGetMidY(frame)));
        keyboardglow_endGlow(layout,YES);
    });
    keyboardglow_uikitCase(@"pressed-rejects-combined-invalid-and-detached", ^{
        keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *f = keyboardglow_uikitFixture(); const char *reason = NULL;
        f.layers.keyboardglow_combined = 1;
        keyboardglow_uikitCheck(!keyboardglow_showPressedKey(layout,f.key,f.layers,UIColor.redColor,&reason),@"combined refused");
        keyboardglow_uikitCheck(reason && strcmp(reason,"render-layers-not-separate-or-valid") == 0,@"combined reason");
        f.layers.keyboardglow_combined = 0; [f.key removeFromSuperview];
        keyboardglow_uikitCheck(!keyboardglow_showPressedKey(layout,f.key,f.layers,UIColor.redColor,&reason),@"off-window key refused");
        UIView *detached = [[UIView alloc] initWithFrame:layout.bounds];
        keyboardglow_uikitCheck(!keyboardglow_showPressedFrame(detached,CGRectMake(10,10,50,40),UIColor.redColor,&reason),@"off-window layout refused");
        keyboardglow_uikitCheck(!keyboardglow_showPressedFrame(layout,CGRectMake(-20,0,50,40),UIColor.redColor,&reason),@"out-of-bounds refused");
        keyboardglow_uikitCheck(!keyboardglow_showPressedFrame(layout,CGRectMake(NAN,0,50,40),UIColor.redColor,&reason),@"nonfinite refused");
        keyboardglow_uikitCheck(!keyboardglow_uikitNamed(layout.layer,@"KeyboardGlow.pressed-key-frame-fallback"),@"no layer from invalid calls");
    });
    keyboardglow_uikitReset();
}
static void keyboardglow_uikitLater(NSTimeInterval seconds, dispatch_block_t body) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(seconds*NSEC_PER_SEC)),dispatch_get_main_queue(),body);
}
static void keyboardglow_uikitFinish(void) {
    keyboardglow_uikitCase(@"glyph-released-after-real-transaction-commits", ^{
        keyboardglow_uikitCheck(CACurrentMediaTime()-suiteStart>=1.85,@"actual runloop and frame commits elapsed");
        keyboardglow_uikitCheck(keyboardglow_detachedGlyph==nil,@"old glyph released after transactions, not retained by appearance tracking");
    });
    keyboardglow_uikitCase(@"final-associated-state-and-layer-cleanup", ^{
        keyboardglow_uikitReset();
        keyboardglow_uikitCheck(livePressed.allObjects.count == 0 && liveSets.allObjects.count == 0,@"weak probes: no retained production pressed-state/set associations");
        keyboardglow_uikitCheck(!layout.layer.sublayers.count,@"no residual fixture or pressed layers");
    });
    NSUInteger failures = 0; for (NSDictionary *c in results) if (![c[@"passed"] boolValue]) failures++;
    NSDictionary *report = @{@"suite":@"KeyboardGlowEffectsUIKit",@"completed":@YES,@"main_thread":@(NSThread.isMainThread),
        @"scope":@"Real Simulator UIKit isolated layers; NOT iOS 16.5 Apple keyboard acceptance",@"cases":results,
        @"total":@(results.count),@"passed":@(results.count-failures),@"failed":@(failures),
        @"seconds":@(CACurrentMediaTime()-suiteStart),@"production_sources":@[@"Sources/KeyboardGlowEffects.m",@"Sources/KeyboardGlowStyle.m",@"Sources/KeyboardGlowNative.m"]};
    NSData *json = [NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted error:nil];
    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
    [[NSFileManager defaultManager] createDirectoryAtPath:documents withIntermediateDirectories:YES attributes:nil error:nil];
    [json writeToFile:[documents stringByAppendingPathComponent:@"KeyboardGlowEffectsUIKit.json"] atomically:YES];
    puts([[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding].UTF8String); fflush(stdout);
}
static void keyboardglow_uikitReplacementRace(BOOL frameMode, dispatch_block_t done) {
    keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *f = keyboardglow_uikitFixture(); CGRect rect = CGRectMake(150,80,110,42);
    if (frameMode) {
        keyboardglow_showPressedFrame(layout,rect,UIColor.redColor,NULL);
        keyboardglow_fadeLatestPressedKey(layout);
    } else {
        keyboardglow_showPressedKey(layout,f.key,f.layers,UIColor.redColor,NULL);
        keyboardglow_fadePressedKey(f.key);
    }
    keyboardglow_uikitLater(0.20, ^{
        BOOL ok = frameMode ? keyboardglow_showPressedFrame(layout,rect,UIColor.blueColor,NULL) :
            keyboardglow_showPressedKey(layout,f.key,f.layers,UIColor.blueColor,NULL);
        CALayer *newLayer = keyboardglow_uikitNamed(frameMode ? layout.layer : f.key.layer,
            frameMode ? @"KeyboardGlow.pressed-key-frame-fallback" : @"KeyboardGlow.pressed-key-background");
        keyboardglow_uikitLater(1.85, ^{
            keyboardglow_uikitCase(frameMode ? @"frame-old-fade-callback-does-not-clear-new-press" : @"key-old-fade-callback-does-not-clear-new-press", ^{
                keyboardglow_uikitCheck(ok && newLayer.superlayer == (frameMode ? layout.layer : f.key.layer),@"new layer survives previous fade completion");
                keyboardglow_uikitCheck(CGColorEqualToColor(newLayer.backgroundColor,UIColor.blueColor.CGColor),@"new press color retained");
                keyboardglow_uikitCheck(fabs(newLayer.opacity-(frameMode ? 0.42 : 0.62)) < 0.001,@"new press not faded by old callback");
                keyboardglow_endGlow(layout,YES); keyboardglow_uikitCheck(!newLayer.superlayer,@"closing clears replacement");
            });
            done();
        });
    });
}
static void keyboardglow_uikitFade(BOOL frameMode, dispatch_block_t done) {
    keyboardglow_uikitReset(); KeyboardGlowUIKitKGFixture *f = keyboardglow_uikitFixture();
    BOOL ok = frameMode ? keyboardglow_showPressedFrame(layout,CGRectMake(150,80,110,42),UIColor.redColor,NULL) :
        keyboardglow_showPressedKey(layout,f.key,f.layers,UIColor.redColor,NULL);
    __weak CALayer *weakTint = keyboardglow_uikitNamed(frameMode ? layout.layer : f.key.layer,
        frameMode ? @"KeyboardGlow.pressed-key-frame-fallback" : @"KeyboardGlow.pressed-key-background");
    CFTimeInterval start = CACurrentMediaTime();
    if (frameMode) keyboardglow_fadeLatestPressedKey(layout); else keyboardglow_fadePressedKey(f.key);
    keyboardglow_uikitCase(frameMode ? @"frame-fade-schedules-real-coreanimation" : @"key-fade-schedules-real-coreanimation", ^{
        CABasicAnimation *animation = (id)[weakTint animationForKey:@"KeyboardGlow.pressed-key-fade"];
        keyboardglow_uikitCheck(ok && animation && fabs(animation.duration-1.8) < 0.001,@"production 1.8s animation installed");
        keyboardglow_uikitCheck(weakTint.superlayer != nil,@"not removed synchronously instead of fading");
    });
    [CATransaction flush];
    keyboardglow_uikitLater(1.85, ^{
        keyboardglow_uikitCase(frameMode ? @"frame-fade-real-wait-no-retained-associations" : @"key-fade-real-wait-no-retained-associations", ^{
            keyboardglow_uikitCheck(CACurrentMediaTime()-start >= 1.84,@"real elapsed wait, no fake clock");
            keyboardglow_uikitCheck(!weakTint.superlayer && weakTint == nil,@"faded layer deallocated");
            keyboardglow_uikitCheck(livePressed.allObjects.count == 0 && liveSets.allObjects.count == 0,@"production pressed state and set released, not just detached");
        });
        done();
    });
}
@interface KeyboardGlowUIKitKGAppDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation KeyboardGlowUIKitKGAppDelegate
- (void)applicationDidFinishLaunching:(UIApplication *)application {
    (void)application;
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    testWindow = self.window; testWindow.rootViewController = [UIViewController new];
    [testWindow makeKeyAndVisible];
    layout = [[UIView alloc] initWithFrame:CGRectMake(20,80,300,260)];
    layout.backgroundColor = UIColor.whiteColor; [testWindow.rootViewController.view addSubview:layout];
    keyboardglow_uikitLater(0.25, ^{
        suiteStart = CACurrentMediaTime(); results = [NSMutableArray array];
        livePressed = [NSHashTable weakObjectsHashTable]; liveSets = [NSHashTable weakObjectsHashTable];
        keyboardglow_uikitCase(@"production-state-lifetime-probes", ^{
            keyboardglow_uikitObserve(@"KeyboardGlowPressedTint",livePressed); keyboardglow_uikitObserve(@"KeyboardGlowPressedTintSet",liveSets);
        });
        keyboardglow_uikitSynchronousCases();
        keyboardglow_uikitLater(0.05, ^{ keyboardglow_uikitFade(NO, ^{ keyboardglow_uikitFade(YES, ^{
            keyboardglow_uikitReplacementRace(NO, ^{ keyboardglow_uikitReplacementRace(YES, ^{ keyboardglow_uikitLater(0.1, ^{ keyboardglow_uikitRecoveryFade(^{ keyboardglow_uikitFinish(); }); }); }); });
        }); }); });
    });
    return;
}
@end
#define keyboardglow_main main
int keyboardglow_main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(KeyboardGlowUIKitKGAppDelegate.class)); }
}
