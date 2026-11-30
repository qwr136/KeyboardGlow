#import "KeyboardGlowNative.h"
#import "KeyboardGlowPrivate.h"
#import "KeyboardGlowEffects.h"
#import "KeyboardGlowPolicy.h"
#import "KeyboardGlowStyle.h"
#import <limits.h>
#import <math.h>

@interface KeyboardGlowNativeContext : NSObject
@property(nonatomic,weak) UIView *keyboardglow_layout;
@property(nonatomic,weak) UIView *keyboardglow_planeView;
@property(nonatomic,weak) UIView *keyboardglow_keyView;
@property(nonatomic,weak) UIWindow *keyboardglow_window;
@property(nonatomic,weak) id keyboardglow_plane;
@property(nonatomic) NSUInteger keyboardglow_generation;
@property(nonatomic) CGRect keyboardglow_frame;
@property(nonatomic) CGFloat keyboardglow_radius;
@property(nonatomic) UIRectCorner keyboardglow_corners;
@property(nonatomic) BOOL keyboardglow_hasGeometry;
@property(nonatomic,copy) NSString *keyboardglow_appliedTitle;
@end
@implementation KeyboardGlowNativeContext
@end

// A single immutable display authorization is shared by the outer cache,
// renderer traits and display contents. It is never stored on UIKBTree.
@interface KeyboardGlowNativeTicket : NSObject
@property(nonatomic,strong) id keyboardglow_key;
@property(nonatomic,strong) id keyboardglow_plane;
@property(nonatomic,strong) id keyboardglow_factory;
@property(nonatomic,strong) id keyboardglow_display;
@property(nonatomic,strong) id keyboardglow_traits;
@property(nonatomic,weak) UIView *keyboardglow_view;
@property(nonatomic,copy) NSString *keyboardglow_title;
@property(nonatomic,copy) NSString *keyboardglow_suffix;
@property(nonatomic) NSUInteger keyboardglow_epoch;
@property(atomic) BOOL keyboardglow_revoked;
@property(atomic) BOOL keyboardglow_outerIssued;
@property(atomic) BOOL keyboardglow_innerIssued;
@end
@implementation KeyboardGlowNativeTicket
@end
static NSString * const keyboardglow_scopeName=@"com.minis.keyboardglow.native-render-scope";
static _Thread_local NSUInteger keyboardglow_displayDepth, keyboardglow_traitsDepth;

static char keyboardglow_nativeContextKey, keyboardglow_nativeGenerationKey;
static char keyboardglow_nativeDisplayHookKey, keyboardglow_nativeTraitsHookKey;
static NSHashTable<UIView *> *keyboardglow_nativeLayouts;
static KeyboardGlowNativeSafetyCheck keyboardglow_nativeSafeNow;
static KeyboardGlowNativeDiagnostic keyboardglow_nativeDiagnostic;
static BOOL keyboardglow_nativeEnabled, keyboardglow_nativeDisplayReady, keyboardglow_nativeHashReady;
static NSString *keyboardglow_nativeTitle;
static NSHashTable<UIView *> *keyboardglow_nativeViews;
static NSUInteger keyboardglow_nativeEpoch;
static char keyboardglow_nativePendingKey;

static id keyboardglow_nativeObject(id obj, NSString *name) {
    SEL sel=NSSelectorFromString(name);
    if (!obj || !keyboardglow_signature(class_getInstanceMethod(object_getClass(obj),sel),"@",NULL,0)) return nil;
    return ((id(*)(id,SEL))objc_msgSend)(obj,sel);
}
static BOOL keyboardglow_nativeSpace(id key) {
    id name=keyboardglow_nativeObject(key,@"name");
    return [name isKindOfClass:NSString.class] && [name isEqualToString:@"Space-Key"];
}
static void keyboardglow_nativeReport(UIView *view,const char *stage) {
    if (keyboardglow_nativeDiagnostic && keyboardglow_nativeEnabled && keyboardglow_nativeTitle.length)
        keyboardglow_nativeDiagnostic(view,stage);
}
static BOOL keyboardglow_nativeLayoutValid(UIView *layout) {
    return NSThread.isMainThread && keyboardglow_nativeEnabled && layout.window && !layout.hidden &&
        layout.alpha>0.01 && keyboardglow_nativeSafeNow && keyboardglow_nativeSafeNow(layout);
}
static BOOL keyboardglow_nativeContextValid(KeyboardGlowNativeContext *ctx) {
    UIView *layout=ctx.keyboardglow_layout;
    return ctx && keyboardglow_nativeLayoutValid(layout) && ctx.keyboardglow_window==layout.window &&
        ctx.keyboardglow_plane && keyboardglow_nativeObject(layout,@"keyplane")==ctx.keyboardglow_plane &&
        ctx.keyboardglow_generation==[objc_getAssociatedObject(layout,&keyboardglow_nativeGenerationKey) unsignedIntegerValue];
}
void keyboardglow_nativeConfigure(BOOL enabled, NSString *title) {
    if (!NSThread.isMainThread) return;
    NSString *next=[title isKindOfClass:NSString.class] && title.length<=128 ? [title copy] : nil;
    BOOL changed=keyboardglow_nativeEnabled!=enabled || !((!next && !keyboardglow_nativeTitle) || [next isEqualToString:keyboardglow_nativeTitle]);
    keyboardglow_nativeEnabled=enabled; keyboardglow_nativeTitle=next;
    if (changed) {
        keyboardglow_nativeEpoch++;
        for (UIView *view in keyboardglow_nativeViews.allObjects) {
            KeyboardGlowNativeTicket *ticket=objc_getAssociatedObject(view,&keyboardglow_nativePendingKey);
            ticket.keyboardglow_revoked=YES;
            objc_setAssociatedObject(view,&keyboardglow_nativePendingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            id key=keyboardglow_nativeObject(view,@"key");
            KeyboardGlowNativeContext *ctx=objc_getAssociatedObject(key,&keyboardglow_nativeContextKey);
            ctx.keyboardglow_appliedTitle=nil;
            keyboardglow_restoreKey(view);
            [view.layer setNeedsDisplay];
            [view setNeedsDisplay];
        }
    }
}
void keyboardglow_nativeLayout(UIView *layout, BOOL newPresentation) {
    if (!NSThread.isMainThread || !layout) return;
    if (!keyboardglow_nativeLayouts) keyboardglow_nativeLayouts=[NSHashTable weakObjectsHashTable];
    [keyboardglow_nativeLayouts addObject:layout];
    if (newPresentation || !objc_getAssociatedObject(layout,&keyboardglow_nativeGenerationKey)) {
        NSUInteger n=[objc_getAssociatedObject(layout,&keyboardglow_nativeGenerationKey) unsignedIntegerValue]+1;
        objc_setAssociatedObject(layout,&keyboardglow_nativeGenerationKey,@(n),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        for (UIView *view in keyboardglow_nativeViews.allObjects) {
            id key=keyboardglow_nativeObject(view,@"key");
            KeyboardGlowNativeContext *ctx=objc_getAssociatedObject(key,&keyboardglow_nativeContextKey);
            if (![view isDescendantOfView:layout] && ctx.keyboardglow_layout!=layout) continue;
            ctx.keyboardglow_appliedTitle=nil;
            KeyboardGlowNativeTicket *ticket=objc_getAssociatedObject(view,&keyboardglow_nativePendingKey);
            ticket.keyboardglow_revoked=YES;
            objc_setAssociatedObject(view,&keyboardglow_nativePendingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [view.layer setNeedsDisplay];
        }
    }
}
static UIView *keyboardglow_nativePlaneView(UIView *layout, id factory, id plane) {
    Class cls=objc_getClass("UIKBKeyplaneView");
    if (!cls) return nil;
    NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithObject:layout];
    for (NSUInteger i=0;i<queue.count && i<128;i++) {
        UIView *v=queue[i];
        if ([v isKindOfClass:cls] && keyboardglow_nativeObject(v,@"factory")==factory &&
            keyboardglow_nativeObject(v,@"keyplane")==plane) return v;
        if (queue.count+v.subviews.count>128) return nil;
        [queue addObjectsFromArray:v.subviews];
    }
    return nil;
}
// Active keycaps may be hosted by UIWindow/rootView instead of the keyboard layout.
// UIKBKeyplaneView owns their authoritative activeKeyViews collection.
static UIView *keyboardglow_nativeActiveView(UIView *layout,id key,UIView *expected) {
    Class planeClass=objc_getClass("UIKBKeyplaneView"),keyClass=objc_getClass("UIKBKeyView");
    id plane=keyboardglow_nativeObject(layout,@"keyplane");
    if (!planeClass || !keyClass || !key || !plane || !keyboardglow_nativeLayoutValid(layout)) return nil;
    NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithObject:layout];
    UIView *found=nil;
    for (NSUInteger i=0;i<queue.count;i++) {
        if (i>=128) return nil;
        UIView *source=queue[i];
        if ([source isKindOfClass:planeClass] && source.window==layout.window && !source.hidden && source.alpha>0.01 &&
            keyboardglow_nativeObject(source,@"keyplane")==plane) {
            id active=keyboardglow_nativeObject(source,@"activeKeyViews");
            if (active && (![active isKindOfClass:NSArray.class] || [active count]>64)) return nil;
            for (id item in active) {
                if (![item isKindOfClass:keyClass] || (expected && item!=expected)) continue;
                UIView *view=item;
                if (view.window!=layout.window || view.hidden || view.alpha<=0.01 ||
                    keyboardglow_nativeObject(view,@"key")!=key || keyboardglow_nativeObject(view,@"keyplane")!=plane) continue;
                if (found) return nil; // Duplicate registry entries are ambiguous, too.
                found=view;
            }
        }
        // The registry is authoritative; do not walk every keycap/glyph subtree.
        if ([source isKindOfClass:planeClass]) continue;
        if (queue.count+source.subviews.count>128) return nil;
        [queue addObjectsFromArray:source.subviews];
    }
    return found;
}
UIView *keyboardglow_nativeLayoutForKeyView(UIView *view) {
    if (!NSThread.isMainThread || !view.window || view.hidden || view.alpha<=0.01 ||
        ![view isKindOfClass:objc_getClass("UIKBKeyView")]) return nil;
    id key=keyboardglow_nativeObject(view,@"key"),plane=keyboardglow_nativeObject(view,@"keyplane");
    if (!key || !plane) return nil;
    UIView *match=nil;
    for (UIView *layout in keyboardglow_nativeLayouts.allObjects) {
        if (layout.window!=view.window || !keyboardglow_nativeLayoutValid(layout) ||
            keyboardglow_nativeObject(layout,@"keyplane")!=plane) continue;
        if (![view isDescendantOfView:layout] && keyboardglow_nativeActiveView(layout,key,view)!=view) continue;
        if (match && match!=layout) return nil;
        match=layout;
    }
    return match;
}
UIView *keyboardglow_nativeKeyViewForTouch(UIView *layout,id key,CGPoint point) {
    if (!NSThread.isMainThread || !isfinite(point.x) || !isfinite(point.y) ||
        !CGRectContainsPoint(layout.bounds,point)) return nil;
    UIView *view=keyboardglow_nativeActiveView(layout,key,nil);
    if (!view || keyboardglow_nativeLayoutForKeyView(view)!=layout) return nil;
    CGPoint local=[view convertPoint:point fromView:layout];
    if (!isfinite(local.x) || !isfinite(local.y) || !CGRectContainsPoint(view.bounds,local)) return nil;
    return view;
}
void keyboardglow_nativeBindKey(UIView *keyView, id key, id plane, UIView *layout) {
    if (!key || !plane || !keyboardglow_nativeLayoutValid(layout) ||
        keyboardglow_nativeObject(layout,@"keyplane")!=plane) return;
    KeyboardGlowNativeContext *ctx=objc_getAssociatedObject(key,&keyboardglow_nativeContextKey);
    if (!keyboardglow_nativeContextValid(ctx) || ctx.keyboardglow_layout!=layout) {
        ctx=[KeyboardGlowNativeContext new];
        ctx.keyboardglow_layout=layout; ctx.keyboardglow_window=layout.window; ctx.keyboardglow_plane=plane;
        ctx.keyboardglow_generation=[objc_getAssociatedObject(layout,&keyboardglow_nativeGenerationKey) unsignedIntegerValue];
        objc_setAssociatedObject(key,&keyboardglow_nativeContextKey,ctx,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (keyView) ctx.keyboardglow_keyView=keyView;
}
static void keyboardglow_captureNativeTraits(id factory, id key, id plane, id traits) {
    if (!NSThread.isMainThread || !key || !traits || !keyboardglow_nativeEnabled) return;
    UIView *match=nil,*source=nil;
    for (UIView *layout in keyboardglow_nativeLayouts.allObjects) {
        if (!keyboardglow_nativeLayoutValid(layout) || keyboardglow_nativeObject(layout,@"keyplane")!=plane) continue;
        UIView *planeView=keyboardglow_nativePlaneView(layout,factory,plane);
        if (!planeView || (match && match!=layout)) { if (planeView) return; continue; }
        match=layout; source=planeView;
    }
    if (!match) return;
    keyboardglow_nativeBindKey(nil,key,plane,match);
    KeyboardGlowNativeContext *ctx=objc_getAssociatedObject(key,&keyboardglow_nativeContextKey);
    ctx.keyboardglow_hasGeometry=NO; ctx.keyboardglow_planeView=source;
    id geometry=keyboardglow_nativeObject(traits,@"geometry");
    Class gc=object_getClass(geometry);
    if (!geometry || !keyboardglow_signature(class_getInstanceMethod(gc,@selector(paddedFrame)),@encode(CGRect),NULL,0) ||
        !keyboardglow_signature(class_getInstanceMethod(gc,@selector(roundRectRadius)),@encode(double),NULL,0) ||
        !keyboardglow_signature(class_getInstanceMethod(gc,@selector(roundRectCorners)),@encode(unsigned long long),NULL,0) ||
        !keyboardglow_signature(class_getInstanceMethod(gc,@selector(concaveCorner)),@encode(unsigned long long),NULL,0)) return;
    if (((unsigned long long(*)(id,SEL))objc_msgSend)(geometry,@selector(concaveCorner))!=0) return;
    CGRect frame=((CGRect(*)(id,SEL))objc_msgSend)(geometry,@selector(paddedFrame));
    double radius=((double(*)(id,SEL))objc_msgSend)(geometry,@selector(roundRectRadius));
    unsigned long long c=((unsigned long long(*)(id,SEL))objc_msgSend)(geometry,@selector(roundRectCorners));
    if (c==ULLONG_MAX) c=UIRectCornerAllCorners;
    if (!keyboardglow_canPlaceCap(frame,source.bounds) || !CGAffineTransformIsIdentity(source.transform) ||
        !isfinite(radius) || radius<0 || radius>MIN(frame.size.width,frame.size.height)/2 ||
        (c & ~(unsigned long long)UIRectCornerAllCorners)) return;
    ctx.keyboardglow_frame=frame; ctx.keyboardglow_radius=radius; ctx.keyboardglow_corners=(UIRectCorner)c;
    ctx.keyboardglow_hasGeometry=YES;
}
BOOL keyboardglow_nativeGeometry(id key, UIView *layout, CGPoint point, CGRect *frame, CGFloat *radius, UIRectCorner *corners) {
    KeyboardGlowNativeContext *ctx=objc_getAssociatedObject(key,&keyboardglow_nativeContextKey);
    UIView *source=ctx.keyboardglow_planeView;
    if (!keyboardglow_nativeContextValid(ctx) || ctx.keyboardglow_layout!=layout || !ctx.keyboardglow_hasGeometry ||
        !source || source.window!=layout.window || ![source isDescendantOfView:layout] || source.hidden ||
        !CGAffineTransformIsIdentity(source.transform)) return NO;
    CGRect r=[layout convertRect:ctx.keyboardglow_frame fromView:source];
    // Input hit regions can include key gaps. A tap must be inside the actual painted cap.
    if (!keyboardglow_canPlaceCap(r,layout.bounds) || !CGRectContainsPoint(r,point)) return NO;
    if (frame) *frame=r; if (radius) *radius=ctx.keyboardglow_radius; if (corners) *corners=ctx.keyboardglow_corners;
    return YES;
}
BOOL keyboardglow_nativeSpaceActive(id key) {
    KeyboardGlowNativeContext *ctx=objc_getAssociatedObject(key,&keyboardglow_nativeContextKey);
    return keyboardglow_nativeDisplayReady && keyboardglow_nativeHashReady && keyboardglow_nativeSpace(key) &&
        keyboardglow_nativeContextValid(ctx) && keyboardglow_nativeTitle.length &&
        [ctx.keyboardglow_appliedTitle isEqualToString:keyboardglow_nativeTitle];
}

static BOOL keyboardglow_nativeSubclass(Class cls, Class base) {
    for (Class c=cls;c;c=class_getSuperclass(c)) if (c==base) return YES;
    return NO;
}
static id keyboardglow_nativeTraitsCopy(id traits, NSString *suffix) {
    Class cls=object_getClass(traits);
    Method copy=class_getInstanceMethod(cls,@selector(copyWithZone:));
    char *arg=copy && method_getNumberOfArguments(copy)==3 ? method_copyArgumentType(copy,2) : NULL;
    char *result=copy ? method_copyReturnType(copy) : NULL;
    BOOL canCopy=arg && keyboardglow_unqualified(arg)[0]=='^' && keyboardglow_typeEquals(result,"@");
    free(arg); free(result);
    const char *one[]={"@"};
    if (!canCopy || !keyboardglow_signature(class_getInstanceMethod(cls,@selector(setHashString:)),"v",one,1)) return nil;
    id hash=keyboardglow_nativeObject(traits,@"hashString");
    if (![hash isKindOfClass:NSString.class] || ![hash length]) return nil;
    id fresh=[(id<NSCopying>)traits copyWithZone:NULL];
    if (!fresh || fresh==traits || object_getClass(fresh)!=cls) return nil;
    ((void(*)(id,SEL,id))objc_msgSend)(fresh,@selector(setHashString:),[hash stringByAppendingString:suffix]);
    return fresh;
}
static KeyboardGlowNativeTicket *keyboardglow_nativeScope(void) {
    return NSThread.currentThread.threadDictionary[keyboardglow_scopeName];
}
static BOOL keyboardglow_nativeTicketMatches(KeyboardGlowNativeTicket *ticket,id factory,id key) {
    return ticket && ticket.keyboardglow_factory==factory && ticket.keyboardglow_key==key;
}
static BOOL keyboardglow_nativeFactoryControlled(id factory,SEL selector,const void *hookKey) {
    Class cls=object_getClass(factory);
    Method effective=class_getInstanceMethod(cls,selector);
    if (!effective) return NO;
    IMP implementation=method_getImplementation(effective);
    for (Class c=cls;c;c=class_getSuperclass(c)) {
        id recorded=objc_getAssociatedObject(c,hookKey);
        if ([recorded isKindOfClass:NSValue.class] && [recorded pointerValue]==(void *)implementation) return YES;
    }
    return NO;
}
static BOOL keyboardglow_nativeInstallFactoryHooks(id factory) {
    if (!NSThread.isMainThread || !factory) return NO;
    Class base=objc_getClass("UIKBRenderFactory"),cls=object_getClass(factory);
    if (!base || !cls || !keyboardglow_nativeSubclass(cls,base)) return NO;
    SEL display=NSSelectorFromString(@"displayContentsForKey:");
    SEL traits=NSSelectorFromString(@"traitsForKey:onKeyplane:");
    const char *one[]={"@"},*two[]={"@","@"};
    Method dm=class_getInstanceMethod(cls,display),tm=class_getInstanceMethod(cls,traits);
    if (!keyboardglow_signature(dm,"@",one,1) || !keyboardglow_signature(tm,"@",two,2)) return NO;
    if (!keyboardglow_nativeFactoryControlled(factory,display,&keyboardglow_nativeDisplayHookKey)) {
        if (objc_getAssociatedObject(cls,&keyboardglow_nativeDisplayHookKey)) return NO;
        IMP original=method_getImplementation(dm);
        IMP wrapper=imp_implementationWithBlock(^id(id target,id key) {
            keyboardglow_displayDepth++;
            id native=nil;
            @try { native=((id(*)(id,SEL,id))original)(target,display,key); }
            @finally { keyboardglow_displayDepth--; }
            KeyboardGlowNativeTicket *ticket=keyboardglow_nativeScope();
            if (keyboardglow_displayDepth || !keyboardglow_nativeTicketMatches(ticket,target,key)) return native;
            ticket.keyboardglow_innerIssued=YES;
            return ticket.keyboardglow_display;
        });
        class_replaceMethod(cls,display,wrapper,method_getTypeEncoding(dm));
        Method installed=class_getInstanceMethod(cls,display);
        if (!installed || method_getImplementation(installed)!=wrapper) return NO;
        objc_setAssociatedObject(cls,&keyboardglow_nativeDisplayHookKey,[NSValue valueWithPointer:(void *)wrapper],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!keyboardglow_nativeFactoryControlled(factory,traits,&keyboardglow_nativeTraitsHookKey)) {
        if (objc_getAssociatedObject(cls,&keyboardglow_nativeTraitsHookKey)) return NO;
        IMP original=method_getImplementation(tm);
        IMP wrapper=imp_implementationWithBlock(^id(id target,id key,id plane) {
            keyboardglow_traitsDepth++;
            id value=nil;
            @try { value=((id(*)(id,SEL,id,id))original)(target,traits,key,plane); }
            @finally { keyboardglow_traitsDepth--; }
            if (keyboardglow_traitsDepth) return value;
            keyboardglow_captureNativeTraits(target,key,plane,value);
            KeyboardGlowNativeTicket *ticket=keyboardglow_nativeScope();
            if (!keyboardglow_nativeTicketMatches(ticket,target,key) || ticket.keyboardglow_plane!=plane) return value;
            return ticket.keyboardglow_traits;
        });
        class_replaceMethod(cls,traits,wrapper,method_getTypeEncoding(tm));
        Method installed=class_getInstanceMethod(cls,traits);
        if (!installed || method_getImplementation(installed)!=wrapper) return NO;
        objc_setAssociatedObject(cls,&keyboardglow_nativeTraitsHookKey,[NSValue valueWithPointer:(void *)wrapper],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    keyboardglow_nativeDisplayReady=YES;
    return keyboardglow_nativeFactoryControlled(factory,display,&keyboardglow_nativeDisplayHookKey) &&
        keyboardglow_nativeFactoryControlled(factory,traits,&keyboardglow_nativeTraitsHookKey);
}
static void keyboardglow_nativeFinishTicket(KeyboardGlowNativeTicket *ticket) {
    // Once custom keys are issued, finish with the same snapshot. Never mix a
    // native glyph into a custom cache. A late revoked transaction redraws last.
    if (!ticket.keyboardglow_revoked) return;
    dispatch_async(dispatch_get_main_queue(),^{
        UIView *view=ticket.keyboardglow_view;
        [view.layer setNeedsDisplay]; [view setNeedsDisplay];
    });
}
static KeyboardGlowNativeTicket *keyboardglow_nativePrepare(UIView *view) {
    if (!NSThread.isMainThread || !keyboardglow_nativeHashReady || !keyboardglow_nativeTitle.length) return nil;
    id key=keyboardglow_nativeObject(view,@"key"),plane=keyboardglow_nativeObject(view,@"keyplane");
    if (!keyboardglow_nativeSpace(key)) return nil;
    UIView *layout=keyboardglow_nativeLayoutForKeyView(view);
    if (!layout) { keyboardglow_nativeReport(view,"native-space-layout-or-safety-rejected"); return nil; }
    keyboardglow_nativeBindKey(view,key,plane,layout);
    id factory=keyboardglow_nativeObject(view,@"factory");
    if (!keyboardglow_nativeInstallFactoryHooks(factory)) { keyboardglow_nativeReport(view,"native-space-factory-hook-rejected"); return nil; }
    const char *one[]={"@"},*two[]={"@","@"};
    if (!keyboardglow_nativeFactoryControlled(factory,@selector(displayContentsForKey:),&keyboardglow_nativeDisplayHookKey) ||
        !keyboardglow_nativeFactoryControlled(factory,@selector(traitsForKey:onKeyplane:),&keyboardglow_nativeTraitsHookKey) ||
        !keyboardglow_signature(class_getInstanceMethod(object_getClass(factory),@selector(displayContentsForKey:)),"@",one,1) ||
        !keyboardglow_signature(class_getInstanceMethod(object_getClass(factory),@selector(traitsForKey:onKeyplane:)),"@",two,2)) {
        keyboardglow_nativeReport(view,"native-space-factory-abi-or-hook-rejected"); return nil;
    }
    id native=((id(*)(id,SEL,id))objc_msgSend)(factory,@selector(displayContentsForKey:),key);
    NSString *title=[keyboardglow_nativeTitle copy];
    id display=keyboardglow_copyPlainDisplayContents(native,objc_getClass("UIKBKeyDisplayContents"),title);
    if (!display) { keyboardglow_nativeReport(view,"native-space-display-contents-not-plain"); return nil; }
    NSString *suffix=[NSString stringWithFormat:@"|com.minis.keyboardglow.space:%lu:%lu:%@",
        (unsigned long)keyboardglow_nativeEpoch,(unsigned long)title.length,title];
    id traits=((id(*)(id,SEL,id,id))objc_msgSend)(factory,@selector(traitsForKey:onKeyplane:),key,plane);
    id isolated=keyboardglow_nativeTraitsCopy(traits,suffix);
    if (!isolated) { keyboardglow_nativeReport(view,"native-space-traits-copy-rejected"); return nil; }
    KeyboardGlowNativeTicket *ticket=[KeyboardGlowNativeTicket new];
    ticket.keyboardglow_key=key; ticket.keyboardglow_plane=plane; ticket.keyboardglow_factory=factory;
    ticket.keyboardglow_view=view; ticket.keyboardglow_display=display; ticket.keyboardglow_traits=isolated;
    ticket.keyboardglow_title=title; ticket.keyboardglow_suffix=suffix; ticket.keyboardglow_epoch=keyboardglow_nativeEpoch;
    if (!keyboardglow_nativeViews) keyboardglow_nativeViews=[NSHashTable weakObjectsHashTable];
    [keyboardglow_nativeViews addObject:view];
    keyboardglow_nativeReport(view,"native-space-ticket-ready");
    return ticket;
}

BOOL keyboardglow_installNativeRendering(KeyboardGlowNativeSafetyCheck safeNow,KeyboardGlowNativeDiagnostic diagnostic) {
    if (!NSThread.isMainThread) return NO;
    keyboardglow_nativeSafeNow=safeNow;
    keyboardglow_nativeDiagnostic=diagnostic;
    Class keyClass=objc_getClass("UIKBKeyView");
    const char *viewArg[]={"@"};
    SEL outer=@selector(cacheKeysForRenderFlags:),draw=@selector(drawContentsOfRenderers:),show=@selector(displayLayer:);
    if (!keyboardglow_nativeHashReady && keyboardglow_ownSignature(keyClass,outer,"@",viewArg,1) &&
        keyboardglow_ownSignature(keyClass,draw,"v",viewArg,1) && keyboardglow_ownSignature(keyClass,show,"v",viewArg,1)) {
        Method om=class_getInstanceMethod(keyClass,outer),dm=class_getInstanceMethod(keyClass,draw),sm=class_getInstanceMethod(keyClass,show);
        IMP oo=method_getImplementation(om),od=method_getImplementation(dm),os=method_getImplementation(sm);
        IMP ow=imp_implementationWithBlock(^id(id view,id flags) {
            id result=((id(*)(id,SEL,id))oo)(view,outer,flags);
            KeyboardGlowNativeTicket *ticket=keyboardglow_nativeScope();
            if (ticket.keyboardglow_view!=view || ![result isKindOfClass:NSDictionary.class]) return result;
            NSMutableDictionary *namespaced=[result mutableCopy];
            for (id key in namespaced.allKeys) {
                id value=namespaced[key];
                if (![value isKindOfClass:NSString.class]) return result;
                namespaced[key]=[value stringByAppendingString:ticket.keyboardglow_suffix];
            }
            ticket.keyboardglow_outerIssued=namespaced.count>0;
            return [namespaced copy]; // Includes token-based glyph caches, not only background hashes.
        });
        IMP dw=imp_implementationWithBlock(^(id view,id renderers) {
            NSMutableDictionary *thread=NSThread.currentThread.threadDictionary;
            id previous=thread[keyboardglow_scopeName];
            KeyboardGlowNativeTicket *ticket=previous;
            if (ticket.keyboardglow_view!=view) {
                ticket=objc_getAssociatedObject(view,&keyboardglow_nativePendingKey);
                if (ticket.keyboardglow_revoked) ticket=nil;
            }
            if (ticket) thread[keyboardglow_scopeName]=ticket; else [thread removeObjectForKey:keyboardglow_scopeName];
            @try { ((void(*)(id,SEL,id))od)(view,draw,renderers); }
            @finally {
                keyboardglow_nativeFinishTicket(ticket);
                if (previous) thread[keyboardglow_scopeName]=previous; else [thread removeObjectForKey:keyboardglow_scopeName];
            }
        });
        IMP sw=imp_implementationWithBlock(^(id view,id layer) {
            NSMutableDictionary *thread=NSThread.currentThread.threadDictionary;
            id previous=thread[keyboardglow_scopeName];
            [thread removeObjectForKey:keyboardglow_scopeName];
            if (NSThread.isMainThread) {
                id currentKey=keyboardglow_nativeObject(view,@"key");
                KeyboardGlowNativeContext *current=objc_getAssociatedObject(currentKey,&keyboardglow_nativeContextKey);
                current.keyboardglow_appliedTitle=nil;
            }
            KeyboardGlowNativeTicket *ticket=keyboardglow_nativePrepare(view);
            KeyboardGlowNativeTicket *old=objc_getAssociatedObject(view,&keyboardglow_nativePendingKey);
            old.keyboardglow_revoked=YES;
            objc_setAssociatedObject(view,&keyboardglow_nativePendingKey,ticket,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (ticket) thread[keyboardglow_scopeName]=ticket;
            else [thread removeObjectForKey:keyboardglow_scopeName];
            @try { ((void(*)(id,SEL,id))os)(view,show,layer); }
            @finally {
                if (NSThread.isMainThread && ticket && !ticket.keyboardglow_revoked && ticket.keyboardglow_epoch==keyboardglow_nativeEpoch &&
                    (ticket.keyboardglow_outerIssued || ticket.keyboardglow_innerIssued)) {
                    KeyboardGlowNativeContext *ctx=objc_getAssociatedObject(ticket.keyboardglow_key,&keyboardglow_nativeContextKey);
                    ctx.keyboardglow_appliedTitle=ticket.keyboardglow_title;
                    keyboardglow_restoreKey(view);
                    keyboardglow_nativeReport(view,"native-space-ticket-rendered");
                } else if (ticket && NSThread.isMainThread && !ticket.keyboardglow_revoked) {
                    keyboardglow_nativeReport(view,"native-space-ticket-not-consumed");
                }
                keyboardglow_nativeFinishTicket(ticket);
                if (previous) thread[keyboardglow_scopeName]=previous; else [thread removeObjectForKey:keyboardglow_scopeName];
            }
        });
        class_replaceMethod(keyClass,outer,ow,method_getTypeEncoding(om));
        class_replaceMethod(keyClass,draw,dw,method_getTypeEncoding(dm));
        class_replaceMethod(keyClass,show,sw,method_getTypeEncoding(sm));
        keyboardglow_nativeHashReady=YES;
    }
    return keyboardglow_nativeHashReady;
}
