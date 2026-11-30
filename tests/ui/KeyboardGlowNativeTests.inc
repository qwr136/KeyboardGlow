// Native render/runtime fixtures. Include this file from KeyboardGlowUIKitTests.m
// after PlainDisplayFixtures.inc; run keyboardglow_runNativeTests() on main.
#import "KeyboardGlowPrivate.h"
#import "KeyboardGlowNative.h"

@class KeyboardGlowNativeFixtureLayout, KeyboardGlowNativeFixturePlaneView;
@class KeyboardGlowNativeFixtureFactoryBase, KeyboardGlowNativeFixtureFactory;
@class KeyboardGlowNativeFixtureKeyView, KeyboardGlowNativeFixtureTraits;
static Class keyboardglow_nativeFixtureClass(const char *name);
#define objc_getClass keyboardglow_nativeFixtureClass
#include "../../Sources/KeyboardGlowNative.m"
#undef objc_getClass

@interface KeyboardGlowNativeFixtureTraits : NSObject <NSCopying>
@property(nonatomic,copy) NSString *hashString;
@property(nonatomic,strong) id geometry;
@end
@implementation KeyboardGlowNativeFixtureTraits
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    KeyboardGlowNativeFixtureTraits *copy=[KeyboardGlowNativeFixtureTraits new];
    copy.hashString=self.hashString; copy.geometry=self.geometry; return copy;
}
@end

@interface KeyboardGlowNativeFixtureFactoryBase : NSObject
@end
@implementation KeyboardGlowNativeFixtureFactoryBase
@end
@interface KeyboardGlowNativeFixtureFactory : KeyboardGlowNativeFixtureFactoryBase
@property(nonatomic,copy) NSString *baseHash;
@property(nonatomic,strong) id nativeDisplay;
@property(nonatomic) NSUInteger traitsOriginalCalls, displayOriginalCalls;
@property(nonatomic) BOOL nestTraitsNext, nestDisplayNext;
- (id)traitsForKey:(id)key onKeyplane:(id)plane;
- (id)displayContentsForKey:(id)key;
@end
@implementation KeyboardGlowNativeFixtureFactory
- (id)traitsForKey:(id)key onKeyplane:(id)plane {
    (void)key; (void)plane; self.traitsOriginalCalls++;
    KeyboardGlowNativeFixtureTraits *traits=[KeyboardGlowNativeFixtureTraits new];
    traits.hashString=self.baseHash ?: @"native-hash";
    if (self.nestTraitsNext) { self.nestTraitsNext=NO; (void)[self traitsForKey:key onKeyplane:plane]; }
    return traits;
}
- (id)displayContentsForKey:(id)key {
    (void)key; self.displayOriginalCalls++;
    if (!self.nativeDisplay) {
        Class contents=NSClassFromString(@"KeyboardGlowUIKitKGUPlainDisplay");
        id display=[contents new]; [display setValue:@"Space" forKey:@"displayString"];
        [display setValue:[contents new] forKey:@"fallbackContents"];
        self.nativeDisplay=display;
    }
    if (self.nestDisplayNext) { self.nestDisplayNext=NO; (void)[self displayContentsForKey:key]; }
    return self.nativeDisplay;
}
@end

@interface KeyboardGlowNativeFixtureLayout : UIView
@property(nonatomic,strong) id keyplane;
@end
@implementation KeyboardGlowNativeFixtureLayout
@end
@interface KeyboardGlowNativeFixturePlaneView : UIView
@property(nonatomic,strong) id factory;
@property(nonatomic,strong) id keyplane;
@property(nonatomic,copy) NSArray<UIView *> *activeKeyViews; // nil unless explicitly registered.
@end
@implementation KeyboardGlowNativeFixturePlaneView
@end
// Matching selector names on an unrelated UIView must not confer ownership.
@interface KeyboardGlowNativeFixtureUntrustedPlaneView : UIView
@property(nonatomic,strong) id keyplane;
@property(nonatomic,copy) NSArray<UIView *> *activeKeyViews;
@end
@implementation KeyboardGlowNativeFixtureUntrustedPlaneView
@end
@interface KeyboardGlowNativeFixtureKey : NSObject
@property(nonatomic,copy) NSString *name;
@end
@implementation KeyboardGlowNativeFixtureKey
@end
@interface KeyboardGlowNativeFixtureKeyView : UIView
@property(nonatomic,strong) id key;
@property(nonatomic,strong) id keyplane;
@property(nonatomic,strong) id factory;
@property(nonatomic) NSUInteger cacheOriginalCalls, drawOriginalCalls, layerOriginalCalls;
@property(nonatomic) NSUInteger setNeedsDisplayCalls;
@property(nonatomic,strong) NSDictionary *observedCache;
@property(nonatomic,strong) id observedLayerTraits, observedDrawTraits, observedDrawContents;
@property(nonatomic) BOOL armNestedCallbacks;
@property(nonatomic) BOOL disableInDraw;
- (id)cacheKeysForRenderFlags:(id)flags;
- (void)drawContentsOfRenderers:(id)renderers;
- (void)displayLayer:(id)layer;
@end
@implementation KeyboardGlowNativeFixtureKeyView
- (void)setNeedsDisplay { self.setNeedsDisplayCalls++; [super setNeedsDisplay]; }
- (id)cacheKeysForRenderFlags:(id)flags {
    self.cacheOriginalCalls++;
    return @{@"background":@"background-native", @"title":@"title-native",
             @"glyph-token":@"glyph-token-native", @"other-token":@"other-native",
             @"flags": [flags description] ?: @"flags-native"};
}
- (void)drawContentsOfRenderers:(id)renderers {
    (void)renderers; self.drawOriginalCalls++;
    if (self.disableInDraw) { self.disableInDraw=NO; keyboardglow_nativeConfigure(NO,nil); }
    self.observedDrawTraits=[self.factory traitsForKey:self.key onKeyplane:self.keyplane];
    self.observedDrawContents=[self.factory displayContentsForKey:self.key];
}
- (void)displayLayer:(id)layer {
    (void)layer; self.layerOriginalCalls++;
    if (self.armNestedCallbacks) {
        self.armNestedCallbacks=NO;
        ((KeyboardGlowNativeFixtureFactory *)self.factory).nestTraitsNext=YES;
        ((KeyboardGlowNativeFixtureFactory *)self.factory).nestDisplayNext=YES;
    }
    self.observedLayerTraits=[self.factory traitsForKey:self.key onKeyplane:self.keyplane];
    self.observedCache=[self cacheKeysForRenderFlags:@4];
    [self drawContentsOfRenderers:@[@"native-renderer"]];
}
@end

static Class keyboardglow_nativeFixtureClass(const char *name) {
    if (!name) return Nil;
    if (!strcmp(name,"UIKBKeyView")) return KeyboardGlowNativeFixtureKeyView.class;
    if (!strcmp(name,"UIKeyboardLayoutStar")) return KeyboardGlowNativeFixtureLayout.class;
    if (!strcmp(name,"UIKBKeyplaneView")) return KeyboardGlowNativeFixturePlaneView.class;
    if (!strcmp(name,"UIKBRenderFactory")) return KeyboardGlowNativeFixtureFactoryBase.class;
    if (!strcmp(name,"UIKBKeyDisplayContents")) return NSClassFromString(@"KeyboardGlowUIKitKGUPlainDisplay");
    return Nil;
}

@interface KeyboardGlowNativeFixtureGraph : NSObject
@property(nonatomic,strong) KeyboardGlowNativeFixtureLayout *layout;
@property(nonatomic,strong) KeyboardGlowNativeFixturePlaneView *planeView;
@property(nonatomic,strong) KeyboardGlowNativeFixtureKeyView *view;
@property(nonatomic,strong) KeyboardGlowNativeFixtureKey *key;
@property(nonatomic,strong) KeyboardGlowNativeFixtureFactory *factory;
@end
@implementation KeyboardGlowNativeFixtureGraph
@end
static BOOL keyboardglow_nativeFixtureSafe=YES;
static BOOL keyboardglow_nativeFixtureSafety(UIView *candidate) {
    (void)candidate; return keyboardglow_nativeFixtureSafe;
}
static void keyboardglow_nativeFixtureDiagnostic(UIView *view,const char *stage) { (void)view; (void)stage; }
static KeyboardGlowNativeFixtureGraph *keyboardglow_nativeFixtureGraph(void) {
    KeyboardGlowNativeFixtureGraph *g=[KeyboardGlowNativeFixtureGraph new];
    id plane=[NSObject new];
    g.layout=[[KeyboardGlowNativeFixtureLayout alloc] initWithFrame:CGRectMake(0,0,280,90)];
    g.layout.keyplane=plane;
    g.factory=[KeyboardGlowNativeFixtureFactory new]; g.factory.baseHash=@"native-hash";
    g.planeView=[[KeyboardGlowNativeFixturePlaneView alloc] initWithFrame:g.layout.bounds];
    g.planeView.factory=g.factory; g.planeView.keyplane=plane;
    g.key=[KeyboardGlowNativeFixtureKey new]; g.key.name=@"Space-Key";
    g.view=[[KeyboardGlowNativeFixtureKeyView alloc] initWithFrame:CGRectMake(20,20,180,44)];
    g.view.key=g.key; g.view.keyplane=plane; g.view.factory=g.factory;
    [g.planeView addSubview:g.view]; [g.layout addSubview:g.planeView];
    [layout addSubview:g.layout]; // Host's real UIWindow-backed container.
    keyboardglow_nativeLayout(g.layout,YES);
    return g;
}
static void keyboardglow_nativeRender(KeyboardGlowNativeFixtureGraph *g) {
    [g.view displayLayer:g.view.layer];
}
static KeyboardGlowNativeTicket *keyboardglow_nativeTicketForView(UIView *view) {
    return objc_getAssociatedObject(view,&keyboardglow_nativePendingKey);
}
static BOOL keyboardglow_nativeAllValuesHaveSuffix(NSDictionary *dict, NSString *suffix) {
    if (![dict isKindOfClass:NSDictionary.class] || !dict.count || !suffix.length) return NO;
    for (id value in dict.allValues)
        if (![value isKindOfClass:NSString.class] || ![value hasSuffix:suffix]) return NO;
    return YES;
}

// Keep the ordinary descendant graph above unchanged. Only these cases reparent
// the SAME real UIView into the UIWindow-backed test root, beside its layout.
static CGPoint keyboardglow_nativeFixtureSibling(KeyboardGlowNativeFixtureGraph *g) {
    g.layout.frame=CGRectMake(11,17,280,90);
    g.layout.bounds=CGRectMake(7,9,280,90);
    [layout addSubview:g.view];
    g.view.frame=CGRectMake(150,47,120,40);
    g.view.bounds=CGRectMake(3,5,120,40);
    g.planeView.activeKeyViews=@[g.view];
    return [g.layout convertPoint:CGPointMake(CGRectGetMidX(g.view.bounds),CGRectGetMidY(g.view.bounds)) fromView:g.view];
}
static void keyboardglow_nativeFixtureDisposeSibling(KeyboardGlowNativeFixtureGraph *g) {
    keyboardglow_endGlow(g.layout,YES);
    keyboardglow_nativeConfigure(NO,nil);
    keyboardglow_nativeFixtureSafe=YES;
    g.planeView.activeKeyViews=nil;
    [g.view removeFromSuperview]; [g.layout removeFromSuperview];
}
static KeyboardGlowLayers *keyboardglow_nativeFixtureLayers(UIView *view) {
    view.backgroundColor=UIColor.clearColor;
    KeyboardGlowLayers *layers=[KeyboardGlowLayers new];
    layers.keyboardglow_separate=5;
    CALayer *background=[CALayer layer]; background.frame=CGRectInset(view.bounds,2,2);
    background.contents=(__bridge id)keyboardglow_uikitImage(UIColor.whiteColor).CGImage;
    background.contentsScale=1; [view.layer addSublayer:background];
    CALayer *glyph=[CALayer layer];
    glyph.frame=CGRectMake(CGRectGetMidX(view.bounds)-2,CGRectGetMidY(view.bounds)-2,4,4);
    glyph.contents=(__bridge id)keyboardglow_uikitImage(UIColor.blackColor).CGImage;
    glyph.contentsScale=1; [view.layer addSublayer:glyph];
    layers.keyboardglow_background=background; layers.keyboardglow_glyph=glyph;
    return layers;
}
static void keyboardglow_nativeFixtureRejectSibling(KeyboardGlowNativeFixtureGraph *g,CGPoint point) {
    keyboardglow_uikitCheck(!keyboardglow_nativeLayoutForKeyView(g.view),@"untrusted sibling has no owner");
    keyboardglow_uikitCheck(!keyboardglow_nativeKeyViewForTouch(g.layout,g.key,point),@"untrusted sibling cannot resolve a touch");
    keyboardglow_nativeRender(g);
    keyboardglow_uikitCheck(!keyboardglow_nativeTicketForView(g.view) &&
        [g.view.observedCache[@"background"] isEqual:@"background-native"] &&
        [[g.view.observedDrawTraits hashString] isEqual:@"native-hash"] &&
        g.view.observedDrawContents==g.factory.nativeDisplay && !keyboardglow_nativeSpaceActive(g.key),
        @"rejected sibling cannot namespace caches, replace native display, or leave an applied marker");
}
static void keyboardglow_runNativeSiblingTests(void) {
    keyboardglow_uikitCase(@"native-sibling-active-owner-touch-and-display-ticket", ^{
        keyboardglow_nativeFixtureSafe=YES; keyboardglow_nativeConfigure(YES,@"A");
        KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        @try {
            UIView *original=g.view; CGPoint point=keyboardglow_nativeFixtureSibling(g);
            keyboardglow_uikitCheck(g.view==original && g.view.superview==g.layout.superview &&
                ![g.view isDescendantOfView:g.layout] && g.view.window==testWindow,@"same UIView is a real same-window sibling");
            keyboardglow_uikitCheck(CGRectContainsPoint(g.layout.bounds,point) && !CGRectContainsPoint(g.view.bounds,point),@"hit requires UIKit coordinate conversion, not raw bounds comparison");
            keyboardglow_uikitCheck(keyboardglow_nativeLayoutForKeyView(g.view)==g.layout &&
                keyboardglow_nativeKeyViewForTouch(g.layout,g.key,point)==g.view,@"registered sibling resolves exact owner and converted touch");
            keyboardglow_uikitCheck(!keyboardglow_nativeKeyViewForTouch(g.layout,g.key,CGPointMake(8,10)) &&
                !keyboardglow_nativeKeyViewForTouch(g.layout,[KeyboardGlowNativeFixtureKey new],point) &&
                !keyboardglow_nativeKeyViewForTouch(g.layout,g.key,CGPointMake(NAN,point.y)),@"miss, wrong key identity, and nonfinite point rejected");
            keyboardglow_nativeRender(g); KeyboardGlowNativeTicket *ticket=keyboardglow_nativeTicketForView(g.view);
            keyboardglow_uikitCheck(ticket && ticket.keyboardglow_view==g.view && ticket.keyboardglow_key==g.key &&
                ticket.keyboardglow_plane==g.layout.keyplane && ticket.keyboardglow_outerIssued && ticket.keyboardglow_innerIssued,
                @"real displayLayer dispatch obtains and consumes native ticket");
            keyboardglow_uikitCheck(keyboardglow_nativeAllValuesHaveSuffix(g.view.observedCache,ticket.keyboardglow_suffix) &&
                [[g.view.observedDrawTraits hashString] isEqual:[@"native-hash" stringByAppendingString:ticket.keyboardglow_suffix]] &&
                [[g.view.observedDrawContents valueForKey:@"displayString"] isEqual:@"A"] && keyboardglow_nativeSpaceActive(g.key),@"both caches and displayed contents use sibling ticket");
            keyboardglow_uikitCheck(g.view.observedDrawContents!=g.factory.nativeDisplay &&
                [[g.factory.nativeDisplay valueForKey:@"displayString"] isEqual:@"Space"] && [g.key.name isEqual:@"Space-Key"] &&
                !NSThread.currentThread.threadDictionary[keyboardglow_scopeName],@"native objects unchanged and scope restored");
            keyboardglow_nativeConfigure(NO,nil);
            keyboardglow_uikitCheck(ticket.keyboardglow_revoked && !keyboardglow_nativeTicketForView(g.view),@"disable still revokes sibling ticket");
        } @finally { keyboardglow_nativeFixtureDisposeSibling(g); }
    });
    keyboardglow_uikitCase(@"native-sibling-pressed-tint-on-key-layer-not-layout", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        @try {
            (void)keyboardglow_nativeFixtureSibling(g);
            // Pixel helper renders a zero-origin viewport; ownership/touch above uses nonzero bounds.
            g.view.bounds=(CGRect){CGPointZero,g.view.bounds.size};
            KeyboardGlowLayers *layers=keyboardglow_nativeFixtureLayers(g.view);
            NSArray *layoutLayers=[g.layout.layer.sublayers copy];
            const char *reason=NULL;
            keyboardglow_uikitCheck(keyboardglow_showPressedKey(g.layout,g.view,layers,UIColor.redColor,&reason),@"registered sibling receives production pressed tint");
            CALayer *tint=keyboardglow_uikitNamed(g.view.layer,@"KeyboardGlow.pressed-key-background");
            NSArray *order=g.view.layer.sublayers;
            keyboardglow_uikitCheck(tint && tint.superlayer==g.view.layer && tint.superlayer!=g.layout.layer &&
                [g.layout.layer.sublayers isEqualToArray:layoutLayers] &&
                !keyboardglow_uikitNamed(g.layout.layer,@"KeyboardGlow.pressed-key-frame-fallback"),@"tint attaches only to real key root; layout layer tree unchanged");
            keyboardglow_uikitCheck(tint.mask.contents==layers.keyboardglow_background.contents &&
                CGRectEqualToRect(tint.frame,layers.keyboardglow_background.frame) &&
                [order indexOfObjectIdenticalTo:tint]==[order indexOfObjectIdenticalTo:layers.keyboardglow_background]+1 &&
                [order indexOfObjectIdenticalTo:tint]<[order indexOfObjectIdenticalTo:layers.keyboardglow_glyph],@"native white mask and strict background < tint < black glyph order");
            [CATransaction flush]; keyboardglow_uikitEdges(g.view,tint.frame);
            NSArray *glyph=keyboardglow_uikitPixel(g.view,CGPointMake(CGRectGetMidX(g.view.bounds),CGRectGetMidY(g.view.bounds)));
            keyboardglow_uikitCheck([glyph[0] intValue]<30 && [glyph[1] intValue]<30 && [glyph[2] intValue]<30,@"real black glyph stays visible above red pressed pixels");
            keyboardglow_endGlow(g.layout,YES);
            keyboardglow_uikitCheck(!tint.superlayer,@"owner cleanup removes external key tint");
            layers.keyboardglow_combined=1;
            keyboardglow_uikitCheck(!keyboardglow_showPressedKey(g.layout,g.view,layers,UIColor.redColor,NULL),@"registered sibling does not bypass original combined-layer refusal");
        } @finally { keyboardglow_nativeFixtureDisposeSibling(g); }
    });
    keyboardglow_uikitCase(@"native-sibling-fallback-promoted-to-actual-key-cleans-old-layer", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        @try {
            (void)keyboardglow_nativeFixtureSibling(g);
            keyboardglow_uikitCheck(keyboardglow_showPressedFrame(g.layout,CGRectMake(20,20,100,40),UIColor.redColor,NULL),@"fallback while key has no layers");
            CALayer *fallback=keyboardglow_uikitNamed(g.layout.layer,@"KeyboardGlow.pressed-key-frame-fallback");
            keyboardglow_uikitCheck(fallback.superlayer==g.layout.layer,@"fallback exists before promotion");
            KeyboardGlowLayers *layers=keyboardglow_nativeFixtureLayers(g.view);
            keyboardglow_uikitCheck(keyboardglow_showPressedKey(g.layout,g.view,layers,UIColor.redColor,NULL),@"same cap now has drawable layers");
            CALayer *keyTint=keyboardglow_uikitNamed(g.view.layer,@"KeyboardGlow.pressed-key-background");
            keyboardglow_uikitCheck(!fallback.superlayer && !keyboardglow_uikitNamed(g.layout.layer,@"KeyboardGlow.pressed-key-frame-fallback") && keyTint.superlayer==g.view.layer,@"promotion removes only layout fallback");
            keyboardglow_fadePressedKey(g.view); keyboardglow_fadePressedFallback(g.layout);
            keyboardglow_uikitCheck([keyTint animationForKey:@"KeyboardGlow.pressed-key-fade"]!=nil && !fallback.superlayer,@"release cannot leave layout tint behind");
        } @finally { keyboardglow_nativeFixtureDisposeSibling(g); }
    });
    keyboardglow_uikitCase(@"native-sibling-notregistered-rejects-render-and-pressed-tint", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        @try {
            CGPoint point=keyboardglow_nativeFixtureSibling(g); g.planeView.activeKeyViews=nil;
            keyboardglow_nativeFixtureRejectSibling(g,point);
            KeyboardGlowLayers *layers=keyboardglow_nativeFixtureLayers(g.view);
            keyboardglow_uikitCheck(!keyboardglow_showPressedKey(g.layout,g.view,layers,UIColor.redColor,NULL) &&
                !keyboardglow_uikitNamed(g.view.layer,@"KeyboardGlow.pressed-key-background") &&
                !keyboardglow_uikitNamed(g.layout.layer,@"KeyboardGlow.pressed-key-frame-fallback"),@"unregistered sibling cannot attach either tint path");
            KeyboardGlowNativeFixtureKeyView *other=[KeyboardGlowNativeFixtureKeyView new];
            other.key=g.key; other.keyplane=g.layout.keyplane;
            g.planeView.activeKeyViews=@[other];
            keyboardglow_nativeFixtureRejectSibling(g,point); // Same key/plane is NOT the same UIView.
        } @finally { keyboardglow_nativeFixtureDisposeSibling(g); }
    });
    keyboardglow_uikitCase(@"native-sibling-registry-must-be-real-plane-inside-owner", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        @try {
            CGPoint point=keyboardglow_nativeFixtureSibling(g);
            [layout addSubview:g.planeView]; // Correct class and identity, but NOT inside this layout.
            keyboardglow_nativeFixtureRejectSibling(g,point);
            KeyboardGlowNativeFixtureUntrustedPlaneView *impostor=[KeyboardGlowNativeFixtureUntrustedPlaneView new];
            impostor.keyplane=g.layout.keyplane; impostor.activeKeyViews=@[g.view];
            [g.layout addSubview:impostor];
            keyboardglow_nativeFixtureRejectSibling(g,point); // Correct selectors and values, wrong source class.
        } @finally { [g.planeView removeFromSuperview]; keyboardglow_nativeFixtureDisposeSibling(g); }
    });
    keyboardglow_uikitCase(@"native-sibling-wrong-keyplane-rejected", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        @try {
            CGPoint point=keyboardglow_nativeFixtureSibling(g); id plane=g.layout.keyplane;
            g.view.keyplane=[NSObject new]; keyboardglow_nativeFixtureRejectSibling(g,point);
            g.view.keyplane=plane; g.planeView.keyplane=[NSObject new]; keyboardglow_nativeFixtureRejectSibling(g,point);
            g.planeView.keyplane=plane;
            keyboardglow_uikitCheck(keyboardglow_nativeLayoutForKeyView(g.view)==g.layout,@"all three plane identities must agree");
        } @finally { keyboardglow_nativeFixtureDisposeSibling(g); }
    });
    keyboardglow_uikitCase(@"native-sibling-unsafe-layout-rejected", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        @try {
            CGPoint point=keyboardglow_nativeFixtureSibling(g); keyboardglow_nativeRender(g);
            keyboardglow_uikitCheck(keyboardglow_nativeTicketForView(g.view)!=nil,@"authorized before safety transition");
            keyboardglow_nativeFixtureSafe=NO; keyboardglow_nativeFixtureRejectSibling(g,point);
            KeyboardGlowLayers *layers=keyboardglow_nativeFixtureLayers(g.view);
            keyboardglow_uikitCheck(!keyboardglow_showPressedKey(g.layout,g.view,layers,UIColor.redColor,NULL),@"external Effects path also rechecks layout safety");
        } @finally { keyboardglow_nativeFixtureDisposeSibling(g); }
    });
    keyboardglow_uikitCase(@"native-sibling-offwindow-and-changed-window-rejected", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        UIWindow *other=[[UIWindow alloc] initWithFrame:testWindow.bounds];
        other.rootViewController=[UIViewController new];
        @try {
            CGPoint point=keyboardglow_nativeFixtureSibling(g); keyboardglow_nativeRender(g);
            keyboardglow_uikitCheck(keyboardglow_nativeTicketForView(g.view)!=nil,@"ticket exists before detaching");
            [g.view removeFromSuperview]; keyboardglow_nativeFixtureRejectSibling(g,point);
            [other makeKeyAndVisible]; [other.rootViewController.view layoutIfNeeded];
            [other.rootViewController.view addSubview:g.view];
            keyboardglow_uikitCheck(g.view.window==other && other!=g.layout.window,@"real UIView changes UIWindow, not a mocked getter");
            keyboardglow_nativeFixtureRejectSibling(g,point);
            [layout addSubview:g.view]; [g.layout removeFromSuperview];
            keyboardglow_nativeFixtureRejectSibling(g,point);
        } @finally { keyboardglow_nativeFixtureDisposeSibling(g); other.hidden=YES; [testWindow makeKeyAndVisible]; }
    });
    keyboardglow_uikitCase(@"native-sibling-two-layout-owners-rejected", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        KeyboardGlowNativeFixtureGraph *other=keyboardglow_nativeFixtureGraph();
        @try {
            CGPoint point=keyboardglow_nativeFixtureSibling(g);
            other.layout.keyplane=g.layout.keyplane; other.planeView.keyplane=g.layout.keyplane;
            other.planeView.activeKeyViews=@[g.view];
            keyboardglow_nativeFixtureRejectSibling(g,point);
            CGPoint otherPoint=[other.layout convertPoint:point fromView:g.layout];
            keyboardglow_uikitCheck(!keyboardglow_nativeKeyViewForTouch(other.layout,g.key,otherPoint),@"neither claimant may win enumeration order");
            other.planeView.activeKeyViews=nil;
            keyboardglow_uikitCheck(keyboardglow_nativeLayoutForKeyView(g.view)==g.layout,@"unique owner resolves again after conflicting claim removed");
        } @finally { keyboardglow_nativeFixtureDisposeSibling(g); [other.layout removeFromSuperview]; }
    });
    keyboardglow_uikitCase(@"native-sibling-preserves-space-and-plain-display-restrictions", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        @try {
            (void)keyboardglow_nativeFixtureSibling(g); g.key.name=@"Return-Key";
            keyboardglow_uikitCheck(keyboardglow_nativeLayoutForKeyView(g.view)==g.layout,@"ordinary safe key ownership does not require Space-Key");
            keyboardglow_nativeRender(g);
            keyboardglow_uikitCheck(!keyboardglow_nativeTicketForView(g.view) && g.view.observedDrawContents==g.factory.nativeDisplay,@"non-space sibling does not receive custom native title");
            g.key.name=@"Space-Key"; [g.factory.nativeDisplay setValue:@"" forKey:@"displayString"];
            keyboardglow_nativeRender(g);
            keyboardglow_uikitCheck(!keyboardglow_nativeTicketForView(g.view) && g.view.observedDrawContents==g.factory.nativeDisplay,@"registered sibling cannot bypass empty native display refusal");
        } @finally { keyboardglow_nativeFixtureDisposeSibling(g); }
    });
    keyboardglow_uikitCase(@"native-sibling-new-space-view-text-fallback-and-cleanup", ^{
        keyboardglow_nativeConfigure(YES,@"Custom"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        KeyboardGlowNativeFixtureKeyView *rest=g.view;
        @try {
            // The pressed view is a NEW object: preserving a label on the idle view cannot help it.
            g.view=[[KeyboardGlowNativeFixtureKeyView alloc] initWithFrame:rest.frame];
            g.view.key=g.key; g.view.keyplane=g.layout.keyplane; g.view.factory=g.factory;
            (void)keyboardglow_nativeFixtureSibling(g);
            KeyboardGlowUIKitKGUPlainDisplay *complex=[KeyboardGlowUIKitKGUPlainDisplay new];
            complex.displayString=@"Space"; complex.forceImageKeycap=YES; g.factory.nativeDisplay=complex;
            keyboardglow_nativeRender(g);
            keyboardglow_uikitCheck(!keyboardglow_nativeTicketForView(g.view) && g.view.observedDrawContents==complex,@"original nonplain Native refusal preserved");
            keyboardglow_uikitCheck(keyboardglow_nativeLayoutForKeyView(g.view)==g.layout && g.view!=rest,@"replacement instance resolves from current system registration");
            KeyboardGlowLayers *layers=keyboardglow_nativeFixtureLayers(g.view);
            keyboardglow_applyKeyAppearance(g.view,layers,@"Custom",nil);
            UILabel *title=keyboardglow_uikitLabels(g.view).firstObject;
            keyboardglow_uikitCheck([title.text isEqual:@"Custom"] && title.window==testWindow &&
                !title.hidden && title.alpha>0.01 && layers.keyboardglow_glyph.hidden &&
                keyboardglow_spaceAppearanceState(g.view)==31u,@"separate glyph fallback displays custom title on NEW active key");
            keyboardglow_uikitCheck(!keyboardglow_uikitLabels(rest).count && [complex.displayString isEqual:@"Space"] && complex.forceImageKeycap,@"neither idle view nor original display value modified");
            keyboardglow_restoreKey(g.view);
            keyboardglow_uikitCheck(!keyboardglow_uikitLabels(g.view).count && !layers.keyboardglow_glyph.hidden,@"fallback restores exact native glyph");
        } @finally { keyboardglow_nativeFixtureDisposeSibling(g); }
    });
    keyboardglow_uikitCase(@"native-sibling-new-presentation-revokes-outside-ticket", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        @try {
            (void)keyboardglow_nativeFixtureSibling(g); keyboardglow_nativeRender(g);
            KeyboardGlowNativeTicket *ticket=keyboardglow_nativeTicketForView(g.view);
            keyboardglow_uikitCheck(ticket!=nil,@"active sibling ticket exists");
            keyboardglow_nativeLayout(g.layout,YES);
            keyboardglow_uikitCheck(ticket.keyboardglow_revoked && !keyboardglow_nativeTicketForView(g.view) &&
                !keyboardglow_nativeSpaceActive(g.key),@"generation switch revokes even though key is outside layout subtree");
        } @finally { keyboardglow_nativeFixtureDisposeSibling(g); }
    });
    keyboardglow_uikitCase(@"native-sibling-active-array-and-subtree-budgets", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        UIView *otherKeys=[UIView new]; [layout addSubview:otherKeys];
        @try {
            CGPoint point=keyboardglow_nativeFixtureSibling(g);
            NSMutableArray *active=[NSMutableArray arrayWithObject:g.view];
            for (NSUInteger i=1;i<64;i++) {
                KeyboardGlowNativeFixtureKeyView *other=[KeyboardGlowNativeFixtureKeyView new];
                other.key=[KeyboardGlowNativeFixtureKey new]; other.keyplane=g.layout.keyplane;
                [otherKeys addSubview:other]; [active addObject:other];
            }
            g.planeView.activeKeyViews=active;
            keyboardglow_uikitCheck(keyboardglow_nativeLayoutForKeyView(g.view)==g.layout &&
                keyboardglow_nativeKeyViewForTouch(g.layout,g.key,point)==g.view,@"64 active entries, one identity match, are accepted");
            KeyboardGlowNativeFixtureKeyView *extra=[KeyboardGlowNativeFixtureKeyView new];
            extra.key=[KeyboardGlowNativeFixtureKey new]; extra.keyplane=g.layout.keyplane;
            [otherKeys addSubview:extra]; [active addObject:extra]; g.planeView.activeKeyViews=active;
            keyboardglow_nativeFixtureRejectSibling(g,point); // Match is first: no early success before the size check.
            g.planeView.activeKeyViews=@[g.view];
            for (NSUInteger i=0;i<126;i++) [g.layout addSubview:[UIView new]];
            keyboardglow_uikitCheck(keyboardglow_nativeLayoutForKeyView(g.view)==g.layout &&
                keyboardglow_nativeKeyViewForTouch(g.layout,g.key,point)==g.view,@"128 nodes including layout and planeView are accepted");
            [g.layout addSubview:[UIView new]];
            keyboardglow_nativeFixtureRejectSibling(g,point); // Registered plane is first, overflow still fails closed.
        } @finally { keyboardglow_nativeFixtureDisposeSibling(g); [otherKeys removeFromSuperview]; }
    });
    keyboardglow_uikitCase(@"native-sibling-active-getter-wrong-signature-not-called", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        __block NSUInteger calls=0;
        // Runtime-only subclass deliberately advertises a scalar getter. As with
        // all IMP blocks, arguments are self + explicit arguments, NEVER _cmd.
        Class bad=objc_allocateClassPair(KeyboardGlowNativeFixturePlaneView.class,
            "KeyboardGlowNativeFixtureWrongActiveGetter",0);
        IMP getter=imp_implementationWithBlock(^NSUInteger(id receiver) { (void)receiver; calls++; return 0; });
        keyboardglow_uikitCheck(bad && class_addMethod(bad,@selector(activeKeyViews),getter,
            [[NSString stringWithFormat:@"%s@:",@encode(NSUInteger)] UTF8String]),@"install intentionally wrong scalar getter signature");
        objc_registerClassPair(bad);
        @try {
            CGPoint point=keyboardglow_nativeFixtureSibling(g);
            KeyboardGlowNativeFixturePlaneView *replacement=[[bad alloc] initWithFrame:g.planeView.frame];
            replacement.factory=g.factory; replacement.keyplane=g.layout.keyplane;
            replacement.activeKeyViews=@[g.view];
            [g.planeView removeFromSuperview]; g.planeView=replacement; [g.layout addSubview:replacement];
            keyboardglow_nativeFixtureRejectSibling(g,point);
            keyboardglow_uikitCheck(calls==0,@"signature validator rejects scalar activeKeyViews without invoking it as an object getter");
        } @finally {
            keyboardglow_nativeFixtureDisposeSibling(g);
            // The registered test-only class retains its IMP for process lifetime.
        }
    });
}

static void keyboardglow_runNativeTests(void) {
    keyboardglow_uikitCase(@"native-install-prefixed-runtime-only", ^{
        keyboardglow_uikitCheck(keyboardglow_installNativeRendering(keyboardglow_nativeFixtureSafety,keyboardglow_nativeFixtureDiagnostic),@"install exact owned fixture signatures");
    });
    keyboardglow_uikitCase(@"native-double-cache-immutable-originals", ^{
        keyboardglow_nativeFixtureSafe=YES; keyboardglow_nativeConfigure(YES,@"A");
        KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        BOOL factoryWasLazy=objc_getAssociatedObject(KeyboardGlowNativeFixtureFactory.class,&keyboardglow_nativeDisplayHookKey)==nil &&
            objc_getAssociatedObject(KeyboardGlowNativeFixtureFactory.class,&keyboardglow_nativeTraitsHookKey)==nil;
        @try {
            keyboardglow_nativeRender(g);
            keyboardglow_uikitCheck(factoryWasLazy && objc_getAssociatedObject(KeyboardGlowNativeFixtureFactory.class,&keyboardglow_nativeDisplayHookKey)!=nil &&
                objc_getAssociatedObject(KeyboardGlowNativeFixtureFactory.class,&keyboardglow_nativeTraitsHookKey)!=nil,@"actual factory class is hooked on first observed key draw");
            KeyboardGlowNativeTicket *t=keyboardglow_nativeTicketForView(g.view);
            keyboardglow_uikitCheck(t && keyboardglow_nativeAllValuesHaveSuffix(g.view.observedCache,t.keyboardglow_suffix),@"every outer string including token and flags namespaced");
            keyboardglow_uikitCheck([[g.view.observedDrawTraits hashString] isEqual:[@"native-hash" stringByAppendingString:t.keyboardglow_suffix]],@"inner namespace equals outer namespace exactly once");
            keyboardglow_uikitCheck([[g.view.observedDrawContents valueForKey:@"displayString"] isEqual:@"A"] && g.view.observedDrawContents!=g.factory.nativeDisplay,@"custom fresh plain display");
            keyboardglow_uikitCheck([[g.factory.nativeDisplay valueForKey:@"displayString"] isEqual:@"Space"] && [g.key.name isEqual:@"Space-Key"],@"native display and input key unmodified");
            keyboardglow_uikitCheck(g.view.layerOriginalCalls==1 && g.view.cacheOriginalCalls==1 && g.view.drawOriginalCalls==1 && g.factory.traitsOriginalCalls==3 && g.factory.displayOriginalCalls==2,@"one original per dispatch including one preflight per factory selector");
            keyboardglow_uikitCheck(!NSThread.currentThread.threadDictionary[keyboardglow_scopeName],@"scope restored after display");
        } @finally { [g.layout removeFromSuperview]; }
    });
    keyboardglow_uikitCase(@"native-disable-revokes-current-view-and-restores-next-draw", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        @try {
            keyboardglow_nativeRender(g); KeyboardGlowNativeTicket *old=keyboardglow_nativeTicketForView(g.view);
            NSUInteger before=g.view.setNeedsDisplayCalls; keyboardglow_nativeConfigure(NO,nil);
            keyboardglow_uikitCheck(old.keyboardglow_revoked && g.view.setNeedsDisplayCalls>before && !keyboardglow_nativeTicketForView(g.view),@"disable revokes ticket and invalidates existing native view");
            [g.view drawContentsOfRenderers:nil];
            keyboardglow_uikitCheck([[g.view.observedDrawTraits hashString] isEqual:@"native-hash"] && g.view.observedDrawContents==g.factory.nativeDisplay,@"next direct draw uses original hash and contents");
            keyboardglow_uikitCheck(!keyboardglow_nativeSpaceActive(g.key),@"disabled native title inactive");
        } @finally { [g.layout removeFromSuperview]; }
    });
    keyboardglow_uikitCase(@"native-title-A-to-B-revokes-both-cache-namespaces", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        @try {
            keyboardglow_nativeRender(g); KeyboardGlowNativeTicket *a=keyboardglow_nativeTicketForView(g.view);
            NSUInteger before=g.view.setNeedsDisplayCalls; keyboardglow_nativeConfigure(YES,@"B"); keyboardglow_nativeRender(g);
            KeyboardGlowNativeTicket *b=keyboardglow_nativeTicketForView(g.view);
            keyboardglow_uikitCheck(a.keyboardglow_revoked && g.view.setNeedsDisplayCalls>before && ![a.keyboardglow_suffix isEqual:b.keyboardglow_suffix],@"title change revokes old ticket and redraws");
            keyboardglow_uikitCheck(keyboardglow_nativeAllValuesHaveSuffix(g.view.observedCache,b.keyboardglow_suffix) && [[g.view.observedDrawTraits hashString] hasSuffix:b.keyboardglow_suffix] && [[g.view.observedDrawContents valueForKey:@"displayString"] isEqual:@"B"],@"both cache boundaries and glyph consume title B");
        } @finally { [g.layout removeFromSuperview]; }
    });
    keyboardglow_uikitCase(@"native-unsafe-and-no-context-pass-through", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        @try {
            keyboardglow_nativeFixtureSafe=NO; keyboardglow_nativeRender(g);
            keyboardglow_uikitCheck(!keyboardglow_nativeTicketForView(g.view) && [[g.view.observedDrawTraits hashString] isEqual:@"native-hash"] && g.view.observedDrawContents==g.factory.nativeDisplay,@"unsafe context passes original objects");
            keyboardglow_nativeFixtureSafe=YES; keyboardglow_nativeRender(g);
            keyboardglow_uikitCheck(keyboardglow_nativeTicketForView(g.view)!=nil,@"safe transition authorizes fresh render");
            keyboardglow_nativeConfigure(NO,nil);
            id outside=[g.factory traitsForKey:g.key onKeyplane:g.layout.keyplane];
            keyboardglow_uikitCheck([[outside hashString] isEqual:@"native-hash"] && [g.factory displayContentsForKey:g.key]==g.factory.nativeDisplay,@"no drawing scope passes through");
        } @finally { keyboardglow_nativeFixtureSafe=YES; [g.layout removeFromSuperview]; }
    });
    keyboardglow_uikitCase(@"native-rejected-followup-clears-applied-marker", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        @try {
            keyboardglow_nativeRender(g);
            keyboardglow_uikitCheck(keyboardglow_nativeSpaceActive(g.key),@"first native render active");
            [g.factory.nativeDisplay setValue:@"" forKey:@"displayString"];
            keyboardglow_nativeRender(g);
            keyboardglow_uikitCheck(!keyboardglow_nativeTicketForView(g.view) && !keyboardglow_nativeSpaceActive(g.key),@"rejected render clears stale applied marker");
        } @finally { [g.layout removeFromSuperview]; }
    });
    keyboardglow_uikitCase(@"native-partial-factory-hook-never-authorizes", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        SEL selector=@selector(traitsForKey:onKeyplane:);
        Method method=class_getInstanceMethod(KeyboardGlowNativeFixtureFactory.class,selector);
        IMP owned=method_getImplementation(method);
        __block NSUInteger foreignCalls=0;
        __weak id expectedFactory=g.factory,expectedKey=g.key,expectedPlane=g.layout.keyplane;
        // imp_implementationWithBlock receives self and explicit method arguments, NOT _cmd.
        IMP foreign=imp_implementationWithBlock(^id(id receiver,id key,id plane) {
            keyboardglow_uikitCheck(receiver==expectedFactory && key==expectedKey && plane==expectedPlane,@"foreign traits block receives self/key/plane without _cmd");
            foreignCalls++;
            KeyboardGlowNativeFixtureTraits *value=[KeyboardGlowNativeFixtureTraits new];
            value.hashString=@"foreign-hash"; return value;
        });
        @try {
            class_replaceMethod(KeyboardGlowNativeFixtureFactory.class,selector,foreign,method_getTypeEncoding(method));
            keyboardglow_nativeRender(g);
            keyboardglow_uikitCheck(!keyboardglow_nativeTicketForView(g.view) && [[g.view.observedDrawTraits hashString] isEqual:@"foreign-hash"] && g.view.observedDrawContents==g.factory.nativeDisplay,@"changed traits IMP refuses to reauthorize partial hooks");
            keyboardglow_uikitCheck(foreignCalls==2,@"foreign traits called exactly once at layer and draw stages");
        } @finally {
            class_replaceMethod(KeyboardGlowNativeFixtureFactory.class,selector,owned,method_getTypeEncoding(method));
            imp_removeBlock(foreign); [g.layout removeFromSuperview];
        }
    });
    keyboardglow_uikitCase(@"native-disable-mid-draw-finishes-isolated-transaction", ^{
        keyboardglow_nativeConfigure(YES,@"A"); KeyboardGlowNativeFixtureGraph *g=keyboardglow_nativeFixtureGraph();
        @try {
            g.view.disableInDraw=YES; keyboardglow_nativeRender(g);
            NSString *hash=[g.view.observedDrawTraits hashString];
            keyboardglow_uikitCheck([hash containsString:@"|com.minis.keyboardglow.space:"] && [[g.view.observedDrawContents valueForKey:@"displayString"] isEqual:@"A"],@"in-flight draw keeps same isolated snapshot, never system hash pollution");
            keyboardglow_uikitCheck(!keyboardglow_nativeTicketForView(g.view) && !keyboardglow_nativeSpaceActive(g.key),@"revoked transaction cannot reapply active title");
            [g.view drawContentsOfRenderers:nil];
            keyboardglow_uikitCheck([[g.view.observedDrawTraits hashString] isEqual:@"native-hash"] && g.view.observedDrawContents==g.factory.nativeDisplay,@"subsequent draw uses native original after disable");
        } @finally { [g.layout removeFromSuperview]; }
    });
    keyboardglow_uikitCase(@"native-wrong-signatures-and-inherited-methods-rejected", ^{
        const char *one[]={"@"};
        keyboardglow_uikitCheck(!keyboardglow_ownSignature(KeyboardGlowNativeFixtureFactoryBase.class,@selector(traitsForKey:onKeyplane:),"@",one,1),@"missing owned selector rejected");
        keyboardglow_uikitCheck(!keyboardglow_ownSignature(KeyboardGlowNativeFixtureKeyView.class,@selector(drawContentsOfRenderers:),"@",one,1),@"object-return expectation rejects void draw ABI");
        keyboardglow_uikitCheck(!keyboardglow_ownSignature(KeyboardGlowNativeFixtureKeyView.class,@selector(displayLayer:),"v",NULL,0),@"wrong arity rejected before dispatch");
    });
    keyboardglow_runNativeSiblingTests();
    keyboardglow_nativeConfigure(NO,nil);
}
