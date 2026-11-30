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
@end
@implementation KeyboardGlowNativeFixturePlaneView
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
    keyboardglow_nativeConfigure(NO,nil);
}
