#import <UIKit/UIKit.h>
#import "KeyboardGlowConfig.h"
#import "KeyboardGlowPreferences.h"
#import "KeyboardGlowPrivate.h"
#import "KeyboardGlowEffects.h"
#import "KeyboardGlowNative.h"
#import "KeyboardGlowStyle.h"
#import "KeyboardGlowPolicy.h"
#import "KeyboardGlowLogging.h"
#import <os/log.h>
#import <stdio.h>
#import <unistd.h>
#import <stdlib.h>
#import <fcntl.h>
#import <sys/file.h>
#import <sys/stat.h>
#import <time.h>

@interface KeyboardGlowLayoutState : NSObject
@property(nonatomic) BOOL keyboardglow_safe;
@property(nonatomic) BOOL keyboardglow_transientSafe;
@property(nonatomic) NSUInteger keyboardglow_presentationGeneration;
@property(nonatomic) NSUInteger keyboardglow_pendingTouchID;
@property(nonatomic, copy) NSString *keyboardglow_pendingRole;
@property(nonatomic, strong) id keyboardglow_spaceRepairKey;
@property(nonatomic) NSUInteger keyboardglow_spaceRepairGeneration;
@property(nonatomic) BOOL keyboardglow_spaceRepairScheduled;
@property(nonatomic) NSUInteger keyboardglow_spaceRepairConfigEpoch;
@property(nonatomic) BOOL keyboardglow_returnEnabled;
@property(nonatomic) int keyboardglow_returnType;
@property(nonatomic, weak) UIView *keyboardglow_lastSafeSpaceView;
@property(nonatomic, weak) UIWindow *keyboardglow_lastSafeSpaceWindow;
@property(nonatomic) CFTimeInterval keyboardglow_lastSafeSpaceTime;
@property(nonatomic) NSUInteger keyboardglow_lastSafeSpaceGeneration;
@property(nonatomic) NSInteger keyboardglow_lastSafeKeyboardType;
@property(nonatomic) BOOL keyboardglow_hasLastSafeKeyboardType;
@property(nonatomic) BOOL keyboardglow_spaceTouchActive;
@property(nonatomic, weak) UIWindow *keyboardglow_spaceTouchWindow;
@property(nonatomic) NSUInteger keyboardglow_spaceTouchGeneration;
@end
@implementation KeyboardGlowLayoutState
@end

@interface KeyboardGlowWeakViewBox : NSObject
@property(nonatomic, weak) UIView *keyboardglow_view;
@property(nonatomic, weak) UIView *keyboardglow_releaseSource;
@property(nonatomic, strong) id keyboardglow_key;
@property(nonatomic, weak) id keyboardglow_plane;
@property(nonatomic, strong) UIColor *keyboardglow_color;
@property(nonatomic, copy) NSString *keyboardglow_role;
@property(nonatomic) CGRect keyboardglow_frameInLayout;
@property(nonatomic) BOOL keyboardglow_hasFrame;
@property(nonatomic, weak) UIWindow *keyboardglow_window;
@property(nonatomic) CFTimeInterval keyboardglow_safeTime;
@property(nonatomic) NSUInteger keyboardglow_spacePresentationGeneration;
@property(nonatomic) BOOL keyboardglow_touchEnded;
@property(nonatomic) NSUInteger keyboardglow_retryCount;
@property(nonatomic) BOOL keyboardglow_retryScheduled;
@property(nonatomic) CGPoint keyboardglow_touchPoint;
@property(nonatomic) NSUInteger keyboardglow_touchID;
@property(nonatomic) CFTimeInterval keyboardglow_releaseDeadline;
@property(nonatomic) CFTimeInterval keyboardglow_touchEndedAt;
@end
@implementation KeyboardGlowWeakViewBox
@end

static Class keyboardglow_layoutClass;
static Class keyboardglow_treeClass;
static Class keyboardglow_keyViewClass;
static NSHashTable<UIView *> *keyboardglow_keyViews;
static NSHashTable<UIView *> *keyboardglow_layouts;
static BOOL keyboardglow_enabled, keyboardglow_glowEnabled, keyboardglow_randomKeysEnabled, keyboardglow_diagnosticsEnabled;
static NSString *keyboardglow_spaceTitle;
static UIColor *keyboardglow_returnColor;
static char keyboardglow_stateKey, keyboardglow_layersKey, keyboardglow_randomColorKey, keyboardglow_effectiveColorKey;
static os_log_t keyboardglow_diagnosticLog;
static BOOL keyboardglow_diagLoadOnce, keyboardglow_diagLayoutOnce, keyboardglow_diagRenderOnce;
static BOOL keyboardglow_diagTouchOnce, keyboardglow_diagWaveOnce, keyboardglow_diagWaveSkipOnce;
static BOOL keyboardglow_diagNoSafeLayout, keyboardglow_diagNoKeyModel, keyboardglow_diagRenderSkipped;
static BOOL keyboardglow_diagKeyboardShown, keyboardglow_diagProcessOnce;
static BOOL keyboardglow_diagReleaseOnce, keyboardglow_diagCancelOnce;
static BOOL keyboardglow_currentLayoutInstallLogged, keyboardglow_currentRenderInstallLogged;
static BOOL keyboardglow_currentTouchInstallLogged;
static BOOL keyboardglow_layoutInstalled, keyboardglow_renderInstalled, keyboardglow_touchInstalled;
static char keyboardglow_restylePendingKey;
static unsigned keyboardglow_diagRoleMask, keyboardglow_diagAppliedRoleMask;
static unsigned keyboardglow_diagTouchRoleMask, keyboardglow_diagReturnMask;
static unsigned keyboardglow_diagSpaceEvents;
static char keyboardglow_pressedSpaceBoxKey, keyboardglow_lastSafeLayoutKey, keyboardglow_cleanupOwnerKey;
static void keyboardglow_tryInstallKeyboardHooks(void);
static void keyboardglow_scheduleInstallRetries(void);
static void keyboardglow_refreshPressedCap(UIView *view);
static void keyboardglow_schedulePressedTintRetry(UIView *layout, KeyboardGlowWeakViewBox *box, NSUInteger attempt);
static void keyboardglow_afterNativeRelease(UIView *layout);
static UIView *keyboardglow_layoutOf(UIView *view);
static KeyboardGlowLayoutState *keyboardglow_state(UIView *view);
static id keyboardglow_object(id object,SEL selector);
static const char *keyboardglow_restKeyRole(id key,KeyboardGlowLayoutState *state);
static UIView *keyboardglow_normalKeyViewAfterRelease(UIView *layout,KeyboardGlowWeakViewBox *box);
static BOOL keyboardglow_currentTouchValid(UIView *layout,KeyboardGlowWeakViewBox *box);
static BOOL keyboardglow_nativeLayoutSafeNow(UIView *layout);
static void keyboardglow_scheduleSpaceRepair(UIView *layout,id key,UIView *preferredView,id plane,NSUInteger attempt);
static NSUInteger keyboardglow_touchSerial,keyboardglow_viewSerial,keyboardglow_traceEvents;
static NSUInteger keyboardglow_diagnosticEpoch;
static NSUInteger keyboardglow_spaceRepairEpoch;
static char keyboardglow_viewTraceKey;

static void keyboardglow_appendDiagnosticFile(const char *event, const char *host, const char *detail) {
    NSString *path = keyboardglow_diagnosticLogPath();
    if (!path.length) return;
    int fd = open(path.fileSystemRepresentation, O_WRONLY | O_CREAT | O_APPEND, 0666);
    if (fd < 0) return;
    if (flock(fd, LOCK_EX) != 0) { close(fd); return; }
    struct stat st;
    if (fstat(fd, &st) == 0 && st.st_size > 512 * 1024) ftruncate(fd, 0);
    char line[512];
    struct timespec ts = {0};
    clock_gettime(CLOCK_REALTIME, &ts);
    int length = snprintf(line, sizeof(line), "%lld.%03ld %s host=%s %s\n",
        (long long)ts.tv_sec, ts.tv_nsec / 1000000, event ?: "event", host ?: "unknown", detail ?: "");
    if (length > 0) {
        size_t remaining = MIN((size_t)length, sizeof(line) - 1), offset = 0;
        while (offset < remaining) {
            ssize_t written = write(fd, line + offset, remaining - offset);
            if (written <= 0) break;
            offset += (size_t)written;
        }
    }
    flock(fd, LOCK_UN);
    close(fd);
    chmod(path.fileSystemRepresentation, 0666);
}

static void keyboardglow_diag(const char *event, const char *detail) {
    if (!keyboardglow_diagnosticsEnabled) return;
    if (!keyboardglow_diagnosticLog) {
        keyboardglow_diagnosticLog = os_log_create("com.minis.keyboardglow", "diagnostic");
    }
    const char *bundleID = NSBundle.mainBundle.bundleIdentifier.UTF8String;
    os_log_with_type(keyboardglow_diagnosticLog, OS_LOG_TYPE_INFO,
                     "%{public}s host=%{public}s %{public}s",
                     event ?: "event", bundleID ?: "unknown", detail ?: "");
    keyboardglow_appendDiagnosticFile(event, bundleID, detail);
}

static void keyboardglow_diagOnce(BOOL *reported, const char *event, const char *detail) {
    if (!reported || *reported || !keyboardglow_diagnosticsEnabled) return;
    *reported = YES;
    keyboardglow_diag(event, detail);
}

static NSUInteger keyboardglow_diagViewID(UIView *view) {
    if (!view || !keyboardglow_diagnosticsEnabled || !NSThread.isMainThread) return 0;
    NSNumber *identity=objc_getAssociatedObject(view,&keyboardglow_viewTraceKey);
    if (!identity) { identity=@(++keyboardglow_viewSerial);
        objc_setAssociatedObject(view,&keyboardglow_viewTraceKey,identity,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    return identity.unsignedIntegerValue;
}
static void keyboardglow_traceRender(const char *event,UIView *view,KeyboardGlowWeakViewBox *box,const char *reason) {
    if (!keyboardglow_diagnosticsEnabled || !NSThread.isMainThread || keyboardglow_traceEvents>=1024) return;
    keyboardglow_traceEvents++;
    UIView *layout=keyboardglow_layoutOf(view);
    if (!layout && box) layout=keyboardglow_layoutOf(box.keyboardglow_view);
    KeyboardGlowLayoutState *layoutState=keyboardglow_state(layout);
    if (layoutState.keyboardglow_pendingTouchID) box=nil; // Prior release can still own the association during %orig.
    NSUInteger touch=layoutState.keyboardglow_pendingTouchID ?: box.keyboardglow_touchID;
    NSString *touchRole=box ? box.keyboardglow_role : layoutState.keyboardglow_pendingRole;
    const char *role=touchRole.UTF8String ?: "other";
    BOOL ended=box ? box.keyboardglow_touchEnded : NO;
    NSUInteger retry=box ? box.keyboardglow_retryCount : 0;
    BOOL owned=layout && view && (view==layout || [view isDescendantOfView:layout] || keyboardglow_nativeLayoutForKeyView(view)==layout);
    const char *geometry="unknown";
    if (layout && view && box && box.keyboardglow_hasFrame && box.keyboardglow_frameInLayout.size.width>1 && box.keyboardglow_frameInLayout.size.height>1) {
        CGRect rect=[view convertRect:view.bounds toView:layout];
        CGFloat sx=rect.size.width/box.keyboardglow_frameInLayout.size.width;
        CGFloat sy=rect.size.height/box.keyboardglow_frameInLayout.size.height;
        if (isfinite(sx) && isfinite(sy)) geometry=(sx>1.12 || sy>1.12)?"expanded":((fabs(sx-1)<0.12 && fabs(sy-1)<0.12)?"normal":"other");
    }
    KeyboardGlowPressedEffectMetrics metrics;
    keyboardglow_pressedEffectMetrics(view,layout,&metrics);
    char detail[400];
    snprintf(detail,sizeof(detail),"touch=%lu role=%s view=%lu target=%s owner=%d ended=%d retry=%lu appearance=0x%02x effect=0x%02x key=%d/%.2f/%.2f fade=%d fallback=%d/%.2f/%.2f fbFade=%d window=%d reason=%s",
        (unsigned long)touch,role,(unsigned long)keyboardglow_diagViewID(view),geometry,owned,ended,
        (unsigned long)retry,keyboardglow_spaceAppearanceState(view),
        keyboardglow_pressedEffectState(view,layout),metrics.keyTintAttached,metrics.keyModelOpacity,
        metrics.keyPresentationOpacity,metrics.keyFadeAttached,metrics.fallbackAttached,
        metrics.fallbackModelOpacity,metrics.fallbackPresentationOpacity,metrics.fallbackFadeAttached,
        view.window!=nil,reason? :"none");
    keyboardglow_diag(event,detail);
}

static BOOL keyboardglow_takeSpaceDiagnosticBudget(void) {
    @synchronized([KeyboardGlowLayoutState class]) {
        if (keyboardglow_diagSpaceEvents >= 1024) return NO;
        ++keyboardglow_diagSpaceEvents;
        return YES;
    }
}

static void keyboardglow_diagSpaceView(UIView *view, const char *stage) {
    if (!keyboardglow_diagnosticsEnabled || !NSThread.isMainThread || !keyboardglow_takeSpaceDiagnosticBudget()) return;
    UIView *layout=keyboardglow_layoutOf(view);
    KeyboardGlowLayoutState *state=keyboardglow_state(layout);
    KeyboardGlowWeakViewBox *box=objc_getAssociatedObject(layout,&keyboardglow_pressedSpaceBoxKey);
    NSUInteger touch=state.keyboardglow_pendingTouchID ?: box.keyboardglow_touchID;
    BOOL owned=layout && view && (view==layout || [view isDescendantOfView:layout] || keyboardglow_nativeLayoutForKeyView(view)==layout);
    char detail[220];
    snprintf(detail,sizeof(detail),"touch=%lu stage=%s state=0x%02x view=%lu layout=%lu owner=%d window=%d",
        (unsigned long)touch,stage?:"unknown",keyboardglow_spaceAppearanceState(view),
        (unsigned long)keyboardglow_diagViewID(view),(unsigned long)keyboardglow_diagViewID(layout),owned,view.window!=nil);
    keyboardglow_diag("space-render",detail);
}

static void keyboardglow_diagRole(const char *event, const char *role, unsigned *mask,
                                   const char * const roles[], unsigned count) {
    if (!keyboardglow_diagnosticsEnabled || !role || !mask) return;
    for (unsigned i = 0; i < count; ++i) {
        if (!strcmp(role, roles[i])) {
            unsigned bit = 1u << i;
            if (*mask & bit) return;
            *mask |= bit;
            keyboardglow_diag(event, role);
            return;
        }
    }
}

static void keyboardglow_diagReturnKey(int type, BOOL enabled) {
    if (!keyboardglow_diagnosticsEnabled) return;
    const char *role = NULL; unsigned bit = 0;
    if (type == UIReturnKeySearch) { role = "search"; bit = 1u << 0; }
    else if (type == UIReturnKeySend) { role = "send"; bit = 1u << 1; }
    else if (type == UIReturnKeyDone) { role = "done"; bit = 1u << 2; }
    if (!role || (keyboardglow_diagReturnMask & bit)) return;
    keyboardglow_diagReturnMask |= bit;
    char detail[48];
    snprintf(detail, sizeof(detail), "action=%s enabled=%s", role, enabled ? "yes" : "no");
    keyboardglow_diag("return-key-type", detail);
}

static BOOL keyboardglow_matches(id obj, SEL sel, const char *type) {
    return obj && keyboardglow_signature(class_getInstanceMethod(object_getClass(obj), sel), type, NULL, 0);
}

static id keyboardglow_object(id obj, SEL sel) {
    return keyboardglow_matches(obj, sel, "@") ? ((id (*)(id, SEL))objc_msgSend)(obj, sel) : nil;
}

static int keyboardglow_int(id obj, SEL sel) {
    return keyboardglow_matches(obj, sel, "i") ? ((int (*)(id, SEL))objc_msgSend)(obj, sel) : -1;
}

static UIView *keyboardglow_layoutOf(UIView *view);

static UIColor *keyboardglow_randomKeyColor(void) {
    CGFloat hue = (CGFloat)arc4random_uniform(36000) / 36000.0;
    CGFloat saturation = 0.42 + (CGFloat)arc4random_uniform(1600) / 10000.0;
    CGFloat brightness = 0.88 + (CGFloat)arc4random_uniform(700) / 10000.0;
    return [UIColor colorWithHue:hue saturation:saturation brightness:brightness alpha:1.0];
}

static NSCache<NSString *, UIColor *> *keyboardglow_randomColorCache(void) {
    static NSCache<NSString *, UIColor *> *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [NSCache new];
        cache.countLimit = 512;
    });
    return cache;
}

static UIColor *keyboardglow_colorForKey(id key, UIView *keyView) {
    NSString *identity = nil;
    id rawName = keyboardglow_object(key, @selector(name));
    NSString *keyName = [rawName isKindOfClass:NSString.class] ? rawName : nil;
    if (keyName.length && keyName.length <= 96) {
        identity = [@"name:" stringByAppendingString:keyName];
    } else if (keyView) {
        CGRect rect = keyView.frame;
        identity = [NSString stringWithFormat:@"slot:%p:%.0f:%.0f", (__bridge void *)keyboardglow_layoutOf(keyView),
            round(rect.origin.x / 8.0), round(rect.origin.y / 8.0)];
    } else if (key) {
        identity = [NSString stringWithFormat:@"type:%d:%d:%d", keyboardglow_int(key, @selector(interactionType)),
            keyboardglow_int(key, @selector(displayType)), keyboardglow_int(key, @selector(displayTypeHint))];
    }
    NSCache *cache = keyboardglow_randomColorCache();
    UIColor *color = identity ? [cache objectForKey:identity] : nil;
    if (!color && keyView) color = objc_getAssociatedObject(keyView, &keyboardglow_randomColorKey);
    if (!color && key) color = objc_getAssociatedObject(key, &keyboardglow_randomColorKey);
    if (!color) color = keyboardglow_randomKeyColor();
    if (identity) [cache setObject:color forKey:identity];
    if (keyView) objc_setAssociatedObject(keyView, &keyboardglow_randomColorKey, color, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (key) objc_setAssociatedObject(key, &keyboardglow_randomColorKey, color, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return color;
}

static BOOL keyboardglow_knownOrdinaryTraits(id traits) {
    SEL secure = @selector(isSecureTextEntry);
    SEL kind = @selector(keyboardType);
    if (!keyboardglow_matches(traits, secure, @encode(BOOL)) ||
        !keyboardglow_matches(traits, kind, @encode(NSInteger)) ||
        ((BOOL (*)(id, SEL))objc_msgSend)(traits, secure)) return NO;
    switch (((NSInteger (*)(id, SEL))objc_msgSend)(traits, kind)) {
        case UIKeyboardTypeDefault: case UIKeyboardTypeASCIICapable: case UIKeyboardTypeNumbersAndPunctuation:
        case UIKeyboardTypeURL: case UIKeyboardTypeEmailAddress: case UIKeyboardTypeWebSearch:
        case UIKeyboardTypeTwitter: case UIKeyboardTypeNamePhonePad: return YES;
        default: return NO;
    }
}

static BOOL keyboardglow_transientOrdinaryTraits(id traits, UIView *layout, KeyboardGlowLayoutState *state) {
    SEL secure=@selector(isSecureTextEntry),kind=@selector(keyboardType);
    if (!state || !layout.window || state.keyboardglow_lastSafeSpaceView!=layout ||
        state.keyboardglow_lastSafeSpaceGeneration!=state.keyboardglow_presentationGeneration ||
        !state.keyboardglow_hasLastSafeKeyboardType || !state.keyboardglow_lastSafeSpaceWindow ||
        layout.window!=state.keyboardglow_lastSafeSpaceWindow ||
        (CACurrentMediaTime()-state.keyboardglow_lastSafeSpaceTime)>3.0 ||
        !keyboardglow_matches(traits,secure,@encode(BOOL)) || !keyboardglow_matches(traits,kind,@encode(NSInteger))) return NO;
    if (((BOOL(*)(id,SEL))objc_msgSend)(traits,secure)) return NO;
    return ((NSInteger(*)(id,SEL))objc_msgSend)(traits,kind)==state.keyboardglow_lastSafeKeyboardType;
}

static KeyboardGlowLayoutState *keyboardglow_state(UIView *view) {
    return objc_getAssociatedObject(view, &keyboardglow_stateKey);
}

static BOOL keyboardglow_stateSafeNow(KeyboardGlowLayoutState *state) {
    if (!state.keyboardglow_safe) return NO;
    if (!state.keyboardglow_transientSafe) return YES;
    return state.keyboardglow_lastSafeSpaceWindow &&
        state.keyboardglow_lastSafeSpaceGeneration==state.keyboardglow_presentationGeneration &&
        (CACurrentMediaTime()-state.keyboardglow_lastSafeSpaceTime)<=3.0;
}

static BOOL keyboardglow_isSpaceKeyModel(id key) {
    if (!key || !keyboardglow_treeClass || ![key isKindOfClass:keyboardglow_treeClass]) return NO;
    id name=keyboardglow_object(key,@selector(name));
    return [name isKindOfClass:NSString.class] && [name isEqualToString:@"Space-Key"];
}

static BOOL keyboardglow_spaceTouchActive(UIView *layout,id key) {
    if (!keyboardglow_enabled || !keyboardglow_spaceTitle.length || !layout || !layout.window ||
        !keyboardglow_isSpaceKeyModel(key)) return NO;
    KeyboardGlowLayoutState *state=keyboardglow_state(layout);
    return state.keyboardglow_spaceTouchActive && state.keyboardglow_spaceTouchWindow==layout.window &&
        state.keyboardglow_spaceTouchGeneration==state.keyboardglow_presentationGeneration;
}

static BOOL keyboardglow_beginSpaceTouch(UIView *layout,id key) {
    if (!keyboardglow_stateSafeNow(keyboardglow_state(layout)) || !keyboardglow_spaceTitle.length ||
        !layout.window || !keyboardglow_isSpaceKeyModel(key)) return NO;
    KeyboardGlowLayoutState *state=keyboardglow_state(layout);
    state.keyboardglow_spaceTouchActive=YES;
    state.keyboardglow_spaceTouchWindow=layout.window;
    state.keyboardglow_spaceTouchGeneration=state.keyboardglow_presentationGeneration;
    for (UIView *view in keyboardglow_keyViews.allObjects) {
        if (view.window!=layout.window || ![view isDescendantOfView:layout] || view.hidden || view.alpha<=0.01 ||
            !keyboardglow_isSpaceKeyModel(keyboardglow_object(view,@selector(key)))) continue;
        keyboardglow_preserveSpaceLabelForRedraw(view);
    }
    keyboardglow_diag("space-touch-latch","custom space title retained before original touch callback");
    return YES;
}

static void keyboardglow_endSpaceTouch(UIView *layout) {
    KeyboardGlowLayoutState *state=keyboardglow_state(layout);
    if (!state || !state.keyboardglow_spaceTouchActive) return;
    state.keyboardglow_spaceTouchActive=NO;
    state.keyboardglow_spaceTouchWindow=nil;
    state.keyboardglow_spaceTouchGeneration=0;
    keyboardglow_diag("space-touch-release","custom space title latch cleared after original release callback");
}

static UIView *keyboardglow_layoutOf(UIView *view) {
    for (UIView *v = view.superview; v; v = v.superview) {
        if ([v isKindOfClass:keyboardglow_layoutClass]) return v;
    }
    return keyboardglow_nativeLayoutForKeyView(view);
}

static UIView *keyboardglow_keyViewFrom(UIView *view, UIView *layout) {
    if (!view || !layout || view.window!=layout.window) return nil;
    NSUInteger depth=0;
    for (UIView *candidate = view; candidate && candidate != layout && depth++<64; candidate = candidate.superview) {
        if (!keyboardglow_keyViewClass || ![candidate isKindOfClass:keyboardglow_keyViewClass]) continue;
        if ([candidate isDescendantOfView:layout] || keyboardglow_nativeLayoutForKeyView(candidate)==layout) return candidate;
        return nil;
    }
    return nil;
}

static UIView *keyboardglow_keyViewForTouch(UIView *candidate, UIView *layout, id key, CGPoint point) {
    UIView *keyView=keyboardglow_keyViewFrom(candidate,layout);
    if (!keyView || keyView.window!=layout.window) return nil;
    id currentKey=keyboardglow_object(keyView,@selector(key));
    if (currentKey==key) return keyView;
    id wantedName=keyboardglow_object(key,@selector(name));
    id currentName=keyboardglow_object(currentKey,@selector(name));
    if (![wantedName isKindOfClass:NSString.class] || ![currentName isKindOfClass:NSString.class] ||
        ![(NSString *)wantedName isEqualToString:currentName]) return nil;
    CGRect frame=[keyView convertRect:keyView.bounds toView:layout];
    if (!keyboardglow_canPlaceCap(frame,layout.bounds) ||
        !CGRectContainsPoint(CGRectInset(frame,-1.0,-1.0),point)) return nil;
    return keyView;
}

static CALayer *keyboardglow_layerForFlag(id obj, long long flag) {
    SEL sel = @selector(layerForRenderFlags:);
    const char *args[] = {@encode(long long)};
    if (!keyboardglow_signature(class_getInstanceMethod(object_getClass(obj), sel), "@", args, 1)) return nil;
    id layer = ((id (*)(id, SEL, long long))objc_msgSend)(obj, sel, flag);
    return [layer isKindOfClass:CALayer.class] ? layer : nil;
}

static KeyboardGlowLayers *keyboardglow_pressedLayers(UIView *keyView, const char **reason) {
    if (reason) *reason = "key-view-unavailable";
    if (!keyView || !NSThread.isMainThread || !keyView.window || keyView.hidden || keyView.alpha <= 0.01) return nil;
    CALayer *root=keyView.layer;
    CALayer *background=keyboardglow_layerForFlag(keyView,1);
    CALayer *glyph=keyboardglow_layerForFlag(keyView,4);
    if (!background || !glyph) {
        if (reason) *reason = !background ? "background-layer-unavailable" : "glyph-layer-unavailable";
        return nil;
    }
    const char *failure=NULL;
    if (background==glyph) failure="cap-combined-layer";
    else if (background.superlayer!=root) failure="cap-background-parent";
    else if (glyph.superlayer!=root) failure="cap-glyph-parent";
    else if (!background.contents) failure="cap-background-empty";
    else if (!keyboardglow_canPlaceCap(background.frame,root.bounds)) failure="cap-background-frame";
    if (failure) { if (reason) *reason=failure; return nil; }
    NSUInteger bi=[root.sublayers indexOfObjectIdenticalTo:background];
    NSUInteger gi=[root.sublayers indexOfObjectIdenticalTo:glyph];
    if (bi==NSNotFound || gi==NSNotFound || bi>=gi) {
        if (reason) *reason = "render-layer-order-invalid";
        return nil;
    }
    KeyboardGlowLayers *layers=[KeyboardGlowLayers new];
    layers.keyboardglow_background=background;
    layers.keyboardglow_glyph=glyph;
    // These two independently verified, distinct system render layers are precisely
    // the proven isolated background and glyph bits. Don't reuse the transient cache.
    layers.keyboardglow_separate=5;
    layers.keyboardglow_combined=0;
    if (reason) *reason = "pressed-layers-ready";
    return layers;
}

static BOOL keyboardglow_recentSafeSpaceContext(UIView *view, UIView *layout) {
    if (!view || !layout || !keyboardglow_spaceTitle.length) return NO;
    id key=keyboardglow_object(view,@selector(key));
    if (![key isKindOfClass:keyboardglow_treeClass]) return NO;
    id rawKeyName=keyboardglow_object(key,@selector(name));
    if (![rawKeyName isKindOfClass:NSString.class] || ![rawKeyName isEqualToString:@"Space-Key"]) return NO;
    KeyboardGlowLayoutState *layoutState=keyboardglow_state(layout);
    KeyboardGlowWeakViewBox *lastSafe=objc_getAssociatedObject(view,&keyboardglow_lastSafeLayoutKey);
    BOOL sameView=lastSafe.keyboardglow_view==layout && lastSafe.keyboardglow_window==view.window &&
        lastSafe.keyboardglow_key==key && lastSafe.keyboardglow_spacePresentationGeneration==layoutState.keyboardglow_presentationGeneration &&
        (CACurrentMediaTime()-lastSafe.keyboardglow_safeTime)<=3.0;
    BOOL sameLayout=layoutState.keyboardglow_lastSafeSpaceView==layout &&
        layoutState.keyboardglow_lastSafeSpaceGeneration==layoutState.keyboardglow_presentationGeneration &&
        layoutState.keyboardglow_lastSafeSpaceWindow==view.window &&
        (CACurrentMediaTime()-layoutState.keyboardglow_lastSafeSpaceTime)<=3.0;
    return view.window==layout.window && (sameView || sameLayout);
}

static BOOL keyboardglow_preserveDetachedTransientSpace(UIView *view,id key,UIView *currentLayout) {
    id name=keyboardglow_object(key,@selector(name));
    if (!NSThread.isMainThread || !view.window || !keyboardglow_spaceTitle.length || !key ||
        ![name isKindOfClass:NSString.class] || ![name isEqualToString:@"Space-Key"]) return NO;
    KeyboardGlowWeakViewBox *last=objc_getAssociatedObject(view,&keyboardglow_lastSafeLayoutKey);
    UIView *lastLayout=last.keyboardglow_view;
    KeyboardGlowLayoutState *lastState=keyboardglow_state(lastLayout);
    if (!last || !lastLayout || !lastState || lastLayout.window!=view.window || last.keyboardglow_window!=view.window ||
        last.keyboardglow_key!=key || last.keyboardglow_spacePresentationGeneration!=lastState.keyboardglow_presentationGeneration ||
        (CACurrentMediaTime()-last.keyboardglow_safeTime)>3.0 || (currentLayout && currentLayout!=lastLayout)) return NO;
    if (!currentLayout) {
        for (UIView *candidate in keyboardglow_layouts.allObjects)
            if (candidate!=lastLayout && candidate.window==view.window && !candidate.hidden && candidate.alpha>0.01) return NO;
    }
    return keyboardglow_preserveSpaceLabelForRedraw(view);
}

static void keyboardglow_clearRecentSafeSpaceContexts(UIView *layout) {
    UIWindow *window=layout.window;
    BOOL clearAll=window==nil;
    for (UIView *view in keyboardglow_keyViews.allObjects) {
        KeyboardGlowWeakViewBox *last=objc_getAssociatedObject(view,&keyboardglow_lastSafeLayoutKey);
        if (clearAll || last.keyboardglow_view==layout || (window && last.keyboardglow_window==window))
            objc_setAssociatedObject(view,&keyboardglow_lastSafeLayoutKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static BOOL keyboardglow_actionKey(id key, KeyboardGlowLayoutState *state) {
    int returnType = keyboardglow_int(key, @selector(displayType));
    int hint = keyboardglow_int(key, @selector(displayTypeHint));
    // A disabled Return key still keeps its role and random resting color.
    return keyboardglow_actionMatch(returnType, hint, state.keyboardglow_returnType,
        true, UIReturnKeySearch, UIReturnKeySend, UIReturnKeyDone) != 0;
}

static BOOL keyboardglow_keyHasName(id key, NSArray<NSString *> *names) {
    id raw = keyboardglow_object(key, @selector(name));
    return [raw isKindOfClass:NSString.class] && [names containsObject:raw];
}

static const char *keyboardglow_restKeyRole(id key, KeyboardGlowLayoutState *state) {
    BOOL isSpace = keyboardglow_keyHasName(key, @[@"Space-Key"]);
    BOOL isShift = keyboardglow_keyHasName(key, @[@"Shift-Key", @"Shift"]);
    BOOL isDelete = keyboardglow_keyHasName(key, @[@"Delete-Key", @"Backspace-Key", @"Delete", @"Backspace"]);
    id title = keyboardglow_object(key, @selector(overrideDisplayString));
    if (![title isKindOfClass:NSString.class] || ![(NSString *)title length])
        title = keyboardglow_object(key, @selector(displayString));
    BOOL isNumber = [title isKindOfClass:NSString.class] &&
        ([(NSString *)title isEqualToString:@"123"] || [(NSString *)title isEqualToString:@"ABC"]);
    int role = keyboardglow_restingRole(isShift, isSpace, isNumber, isDelete, keyboardglow_actionKey(key, state));
    switch (role) {
        case KEYBOARDGLOW_REST_SHIFT: return "shift";
        case KEYBOARDGLOW_REST_NUMBER: return "number-plane";
        case KEYBOARDGLOW_REST_SPACE: return "space";
        case KEYBOARDGLOW_REST_DELETE: return "delete";
        case KEYBOARDGLOW_REST_RETURN: return "return";
        default: return NULL;
    }
}

static void keyboardglow_styleCap(UIView *view) {
    if (!NSThread.isMainThread) return;
    if (!keyboardglow_enabled) { keyboardglow_restoreKey(view); return; }
    UIView *layout = view.window ? keyboardglow_layoutOf(view) : nil;
    if (layout) {
        KeyboardGlowWeakViewBox *owner=objc_getAssociatedObject(view,&keyboardglow_cleanupOwnerKey);
        if (!owner || owner.keyboardglow_view!=layout) {
            owner=[KeyboardGlowWeakViewBox new]; owner.keyboardglow_view=layout;
            objc_setAssociatedObject(view,&keyboardglow_cleanupOwnerKey,owner,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (![view isDescendantOfView:layout]) keyboardglow_diagSpaceView(view,"active-key-layout-resolved");
        }
    }
    KeyboardGlowLayoutState *state = keyboardglow_state(layout);
    id key = keyboardglow_object(view, @selector(key));
    keyboardglow_nativeBindKey(view,key,keyboardglow_object(view,@selector(keyplane)),layout);
    BOOL namedSpace = [key isKindOfClass:keyboardglow_treeClass] &&
        keyboardglow_keyHasName(key, @[@"Space-Key"]);
    BOOL transientSpaceLayout=NO;
    if (!keyboardglow_stateSafeNow(state)) {
        BOOL touchLatched=namedSpace && keyboardglow_spaceTouchActive(layout,key);
        BOOL sameSafeContext=namedSpace && keyboardglow_recentSafeSpaceContext(view,layout);
        if (!touchLatched && !sameSafeContext) {
            BOOL transientDetach=layout==nil || (state && state.keyboardglow_transientSafe);
            if (namedSpace && transientDetach && keyboardglow_preserveDetachedTransientSpace(view,key,layout)) {
                keyboardglow_diagSpaceView(view,"retain-space-during-transient-detach");
                return;
            }
            keyboardglow_diagOnce(&keyboardglow_diagNoSafeLayout,"keyboard-skip","input-traits-not-eligible");
            keyboardglow_restoreKey(view);
            if (namedSpace) keyboardglow_diagSpaceView(view,"skip-unsafe-traits");
            return;
        }
        if (touchLatched) {
            const char *reason="active-touch-layers-unavailable";
            KeyboardGlowLayers *fresh=keyboardglow_pressedLayers(view,&reason);
            if (fresh) {
                objc_setAssociatedObject(view,&keyboardglow_layersKey,fresh,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [keyboardglow_keyViews addObject:view];
                UIColor *effectiveColor=objc_getAssociatedObject(view,&keyboardglow_effectiveColorKey);
                keyboardglow_applyKeyAppearance(view,fresh,keyboardglow_spaceTitle,effectiveColor);
                keyboardglow_diagSpaceView(view,"rebind-custom-title-during-active-touch");
            } else {
                keyboardglow_preserveSpaceLabelForRedraw(view);
                keyboardglow_diagSpaceView(view,"retain-space-during-active-touch");
            }
            return;
        }
        if (keyboardglow_preserveSpaceLabelForRedraw(view)) {
            keyboardglow_diagSpaceView(view,"retain-space-during-transient-traits");
            return;
        }
        const char *reason="transient-space-layers-unavailable";
        KeyboardGlowLayers *fresh=keyboardglow_pressedLayers(view,&reason);
        if (!fresh) {
            keyboardglow_diagSpaceView(view,reason);
            return;
        }
        objc_setAssociatedObject(view,&keyboardglow_layersKey,fresh,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        transientSpaceLayout=YES;
    }
    if (namedSpace && keyboardglow_stateSafeNow(state) && !state.keyboardglow_transientSafe) {
        KeyboardGlowWeakViewBox *safe = [KeyboardGlowWeakViewBox new];
        safe.keyboardglow_view = layout;
        safe.keyboardglow_key = key;
        safe.keyboardglow_window = view.window;
        safe.keyboardglow_spacePresentationGeneration = state.keyboardglow_presentationGeneration;
        safe.keyboardglow_safeTime = CACurrentMediaTime();
        objc_setAssociatedObject(view, &keyboardglow_lastSafeLayoutKey, safe, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else {
        objc_setAssociatedObject(view, &keyboardglow_lastSafeLayoutKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![key isKindOfClass:keyboardglow_treeClass]) {
        keyboardglow_diagOnce(&keyboardglow_diagNoKeyModel, "render-skip", "key-model-unavailable");
        keyboardglow_restoreKey(view); return;
    }

    const char *role = keyboardglow_restKeyRole(key, state);
    if (!role) {
        keyboardglow_restoreKey(view);
        if (namedSpace) keyboardglow_diagSpaceView(view, "space-role-rejected");
        return;
    }
    BOOL isSpace = strcmp(role, "space") == 0;
    BOOL isReturn = strcmp(role, "return") == 0;
    NSString *title = nil;
    UIColor *keyTint = keyboardglow_randomKeysEnabled ? keyboardglow_colorForKey(key, view) : nil;
    UIColor *color = keyTint ? [keyTint colorWithAlphaComponent:0.20] : nil;
    if (isSpace && keyboardglow_spaceTitle.length) {
        BOOL nativeSpace=keyboardglow_nativeSpaceActive(key);
        title = nativeSpace ? nil : keyboardglow_spaceTitle;
        if (nativeSpace) keyboardglow_diagSpaceView(view,"native-space-renderer-active");
    } else if (isReturn && keyboardglow_returnColor) {
        color = keyboardglow_returnColor;
    }
    if (!title && !color) { keyboardglow_restoreKey(view); return; }
    static const char *restRoles[] = {"shift", "number-plane", "space", "delete", "return"};
    keyboardglow_diagRole("key-candidate", role, &keyboardglow_diagRoleMask,
                          restRoles, sizeof(restRoles)/sizeof(restRoles[0]));
    objc_setAssociatedObject(view, &keyboardglow_effectiveColorKey, color, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    KeyboardGlowLayers *layers = objc_getAssociatedObject(view, &keyboardglow_layersKey);
    if (isSpace && title.length && !keyboardglow_backgroundFlag(layers.keyboardglow_separate,layers.keyboardglow_combined)) {
        const char *reason="space-current-layers-unavailable";
        KeyboardGlowLayers *fresh=keyboardglow_pressedLayers(view,&reason);
        if (fresh) { layers=fresh; objc_setAssociatedObject(view,&keyboardglow_layersKey,fresh,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
        keyboardglow_traceRender("space-current-layers",view,objc_getAssociatedObject(layout,&keyboardglow_pressedSpaceBoxKey),reason);
    }
    if ((!title && !color) || !keyboardglow_backgroundFlag(layers.keyboardglow_separate, layers.keyboardglow_combined)) {
        keyboardglow_diagOnce(&keyboardglow_diagRenderSkipped, "key-style-skip", "isolated-background-glyph-flags-unavailable");
        keyboardglow_restoreKey(view);
        if (isSpace && title.length) keyboardglow_diagSpaceView(view, "style-restored-no-layer-flags");
        return;
    }
    layers.keyboardglow_background = keyboardglow_layerForFlag(view, 1);
    layers.keyboardglow_glyph = keyboardglow_layerForFlag(view, 4);
    [keyboardglow_keyViews addObject:view];
    const char *appearanceReason=NULL;
    BOOL applied=keyboardglow_applyKeyAppearanceWithReason(view,layers,title,color,&appearanceReason);
    if (isSpace && title.length) {
        KeyboardGlowWeakViewBox *box=objc_getAssociatedObject(layout,&keyboardglow_pressedSpaceBoxKey);
        keyboardglow_traceRender("appearance-result",view,box,appearanceReason);
        if (!applied && box && !box.keyboardglow_touchEnded && box.keyboardglow_key==key)
            keyboardglow_schedulePressedTintRetry(layout,box,0);
    }
    if (isSpace && title.length) keyboardglow_diagSpaceView(view, transientSpaceLayout
        ? "style-after-transient-traits-rebuild" : "style-after-call");
    keyboardglow_diagRole("key-style", role, &keyboardglow_diagAppliedRoleMask,
                          restRoles, sizeof(restRoles)/sizeof(restRoles[0]));
    layers.keyboardglow_background = nil;
    layers.keyboardglow_glyph = nil;
}

static void keyboardglow_scheduleKeyRestyle(UIView *view) {
    if (!view || [objc_getAssociatedObject(view, &keyboardglow_restylePendingKey) boolValue]) return;
    objc_setAssociatedObject(view, &keyboardglow_restylePendingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakView = view;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *strongView = weakView;
        if (!strongView) return;
        objc_setAssociatedObject(strongView, &keyboardglow_restylePendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!strongView.window || !keyboardglow_enabled) return;
        keyboardglow_styleCap(strongView);
        id key = keyboardglow_object(strongView, @selector(key));
        if ([key isKindOfClass:keyboardglow_treeClass] && keyboardglow_keyHasName(key, @[@"Space-Key"]))
            keyboardglow_diagSpaceView(strongView, "next-main-turn");
    });
}

static UIView *keyboardglow_resolveSpaceRepairView(UIView *layout,id key,UIView *preferred,id plane) {
    if (!layout || !layout.window || !key || !plane ||
        keyboardglow_object(layout,@selector(keyplane))!=plane) return nil;
    UIView *candidate=preferred;
    if (!candidate || candidate.window!=layout.window || candidate.hidden || candidate.alpha<=0.01 ||
        ![candidate isKindOfClass:keyboardglow_keyViewClass] ||
        keyboardglow_object(candidate,@selector(key))!=key || keyboardglow_object(candidate,@selector(keyplane))!=plane ||
        (![candidate isDescendantOfView:layout] && keyboardglow_nativeLayoutForKeyView(candidate)!=layout)) {
        candidate=nil;
        SEL selector=@selector(viewForKey:); const char *one[]={"@"};
        if (keyboardglow_signature(class_getInstanceMethod(object_getClass(layout),selector),"@",one,1))
            candidate=((id(*)(id,SEL,id))objc_msgSend)(layout,selector,key);
    }
    if (![candidate isKindOfClass:keyboardglow_keyViewClass] || candidate.window!=layout.window ||
        candidate.hidden || candidate.alpha<=0.01 || keyboardglow_object(candidate,@selector(key))!=key ||
        keyboardglow_object(candidate,@selector(keyplane))!=plane ||
        (![candidate isDescendantOfView:layout] && keyboardglow_nativeLayoutForKeyView(candidate)!=layout)) return nil;
    return candidate;
}
static void keyboardglow_scheduleSpaceRepair(UIView *layout,id key,UIView *preferredView,id plane,NSUInteger attempt) {
    static const NSTimeInterval delays[]={0.02,0.06,0.12,0.24,0.42};
    if (!NSThread.isMainThread || attempt>=sizeof(delays)/sizeof(delays[0]) || !layout || !key ||
        ![key isKindOfClass:keyboardglow_treeClass] || !keyboardglow_isSpaceKeyModel(key) ||
        !keyboardglow_enabled || !keyboardglow_spaceTitle.length) return;
    KeyboardGlowLayoutState *state=keyboardglow_state(layout);
    if (!state || (!keyboardglow_stateSafeNow(state) && !keyboardglow_nativeLayoutSafeNow(layout))) return;
    NSUInteger generation=state.keyboardglow_presentationGeneration;
    NSUInteger configEpoch=keyboardglow_spaceRepairEpoch;
    if (attempt==0) {
        if (state.keyboardglow_spaceRepairScheduled && state.keyboardglow_spaceRepairKey==key &&
            state.keyboardglow_spaceRepairGeneration==generation) return;
        state.keyboardglow_spaceRepairKey=key;
        state.keyboardglow_spaceRepairGeneration=generation;
        state.keyboardglow_spaceRepairConfigEpoch=configEpoch;
        state.keyboardglow_spaceRepairScheduled=YES;
    }
    __weak UIView *weakLayout=layout;
    __weak UIView *weakPreferred=preferredView;
    __strong id strongKey=key, strongPlane=plane;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delays[attempt]*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        UIView *owner=weakLayout;
        KeyboardGlowLayoutState *current=keyboardglow_state(owner);
        if (!owner || current.keyboardglow_spaceRepairKey!=strongKey ||
            current.keyboardglow_spaceRepairGeneration!=generation ||
            current.keyboardglow_spaceRepairConfigEpoch!=configEpoch || keyboardglow_spaceRepairEpoch!=configEpoch ||
            current.keyboardglow_presentationGeneration!=generation || !keyboardglow_enabled ||
            !keyboardglow_spaceTitle.length || (!keyboardglow_stateSafeNow(current) && !keyboardglow_nativeLayoutSafeNow(owner)) ||
            keyboardglow_object(owner,@selector(keyplane))!=strongPlane) {
            if (current.keyboardglow_spaceRepairKey==strongKey) {
                current.keyboardglow_spaceRepairScheduled=NO;
                current.keyboardglow_spaceRepairKey=nil;
            }
            return;
        }
        UIView *view=keyboardglow_resolveSpaceRepairView(owner,strongKey,weakPreferred,strongPlane);
        if (view) {
            keyboardglow_styleCap(view);
            if (keyboardglow_nativeSpaceActive(strongKey) || keyboardglow_spaceAppearanceState(view)==31u) {
                current.keyboardglow_spaceRepairScheduled=NO;
                current.keyboardglow_spaceRepairKey=nil;
                return;
            }
        }
        if (attempt+1<sizeof(delays)/sizeof(delays[0]))
            keyboardglow_scheduleSpaceRepair(owner,strongKey,view,strongPlane,attempt+1);
        else {
            current.keyboardglow_spaceRepairScheduled=NO;
            current.keyboardglow_spaceRepairKey=nil;
        }
    });
}

static void keyboardglow_refreshLayout(UIView *layout, BOOL remove) {
    for (UIView *view in keyboardglow_keyViews.allObjects) {
        KeyboardGlowWeakViewBox *owner=objc_getAssociatedObject(view,&keyboardglow_cleanupOwnerKey);
        if (keyboardglow_layoutOf(view) != layout && !(remove && owner.keyboardglow_view==layout)) continue;
        if (remove) {
            objc_setAssociatedObject(view,&keyboardglow_cleanupOwnerKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(view, &keyboardglow_lastSafeLayoutKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            keyboardglow_restoreKey(view);
        } else {
            keyboardglow_styleCap(view);
        }
        [view.layer setNeedsDisplay];
    }
}

static void keyboardglow_refreshConfiguration(void) {
    KeyboardGlowConfig *config = [KeyboardGlowConfig keyboardglow_shared];
    BOOL previousEnabled=keyboardglow_enabled;
    NSString *previousSpaceTitle=[keyboardglow_spaceTitle copy];
    keyboardglow_enabled = [config keyboardglow_isEnabled];
    id glow = [config keyboardglow_valueForKey:@"glowEnabled" defaultValue:@YES];
    keyboardglow_glowEnabled = [glow isKindOfClass:NSNumber.class] && [glow boolValue];
    id randomKeys = [config keyboardglow_valueForKey:@"randomRestKeysEnabled" defaultValue:@NO];
    keyboardglow_randomKeysEnabled = [randomKeys isKindOfClass:NSNumber.class] && [randomKeys boolValue];
    keyboardglow_spaceTitle = keyboardglow_validTitle([config keyboardglow_valueForKey:@"spaceTitle" defaultValue:nil]);
    BOOL spaceSettingsChanged=previousEnabled!=keyboardglow_enabled ||
        !((!previousSpaceTitle && !keyboardglow_spaceTitle) || [previousSpaceTitle isEqualToString:keyboardglow_spaceTitle]);
    if (spaceSettingsChanged) {
        keyboardglow_spaceRepairEpoch++;
        for (UIView *layout in keyboardglow_layouts.allObjects) {
            KeyboardGlowLayoutState *state=keyboardglow_state(layout);
            state.keyboardglow_spaceRepairScheduled=NO;
            state.keyboardglow_spaceRepairKey=nil;
            keyboardglow_endSpaceTouch(layout);
        }
    }
    keyboardglow_nativeConfigure(keyboardglow_enabled, keyboardglow_spaceTitle);
    id colorValue = [config keyboardglow_valueForKey:@"returnColor" defaultValue:nil];
    if (![config keyboardglow_hasValueForKey:@"returnColor"]) {
        id legacySearch = [config keyboardglow_valueForKey:@"searchColor" defaultValue:nil];
        id legacyDone = [config keyboardglow_valueForKey:@"doneColor" defaultValue:nil];
        colorValue = keyboardglow_colorFromHex(legacySearch) ? legacySearch : legacyDone;
    }
    keyboardglow_returnColor = keyboardglow_colorFromHex(colorValue);
    BOOL wasDiagnosticsEnabled = keyboardglow_diagnosticsEnabled;
    id diagnostic = [config keyboardglow_valueForKey:@"diagnosticsEnabled" defaultValue:@NO];
    keyboardglow_diagnosticsEnabled = [diagnostic isKindOfClass:NSNumber.class] && [diagnostic boolValue];
    keyboardglow_diagOnce(&keyboardglow_diagLoadOnce, "configuration", "preference-snapshot-read");
    if (keyboardglow_diagnosticsEnabled!=wasDiagnosticsEnabled) keyboardglow_diagnosticEpoch++;
    if (keyboardglow_diagnosticsEnabled && !wasDiagnosticsEnabled) {
        keyboardglow_traceEvents=0;
        keyboardglow_diagSpaceEvents=0;
        keyboardglow_diagWaveOnce=NO;
        keyboardglow_diagWaveSkipOnce=NO;
        keyboardglow_diagReleaseOnce=NO;
        keyboardglow_diagCancelOnce=NO;
        keyboardglow_diag("diagnostics-enabled", "sampling starts for next keyboard presentation; trace=v2");
        keyboardglow_scheduleInstallRetries();
    }
    for (UIView *view in keyboardglow_keyViews.allObjects) {
        keyboardglow_restoreKey(view);
        if (keyboardglow_enabled) keyboardglow_styleCap(view);
    }
    if (!keyboardglow_enabled || !keyboardglow_glowEnabled) {
        for (UIView *layout in keyboardglow_layouts.allObjects) {
            // Disabling is a permanent revocation of this touch, including OFF->ON.
            objc_setAssociatedObject(layout,&keyboardglow_pressedSpaceBoxKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            keyboardglow_endGlow(layout, YES);
        }
    }
}

%group KeyboardGlowLayout
%hook UIKeyboardLayoutStar
- (void)showKeyboardWithInputMode:(id)mode renderConfig:(id)render inputTraits:(id)traits
                    screenTraits:(id)screen splitTraits:(id)split reload:(BOOL)reload {
    UIView *layout = (UIView *)self;
    if (NSThread.isMainThread) {
        // Refresh the suite snapshot once on keyboard presentation. App and extension
        // sandboxes can observe preference writes at different times than Settings.
        [[KeyboardGlowConfig keyboardglow_shared] keyboardglow_reload];
        keyboardglow_nativeLayout(layout,YES);
        KeyboardGlowLayoutState *state = keyboardglow_state(layout);
        if (!state) {
            state = [KeyboardGlowLayoutState new];
            objc_setAssociatedObject(layout, &keyboardglow_stateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        keyboardglow_endGlow(layout, YES);
        state.keyboardglow_spaceRepairScheduled=NO;
        state.keyboardglow_spaceRepairKey=nil;
        [keyboardglow_layouts addObject:layout];
        BOOL knownSafe=keyboardglow_knownOrdinaryTraits(traits);
        BOOL transientSafe=!knownSafe && keyboardglow_transientOrdinaryTraits(traits,layout,state);
        if (!transientSafe) {
            keyboardglow_endSpaceTouch(layout);
            state.keyboardglow_presentationGeneration++;
            keyboardglow_clearRecentSafeSpaceContexts(layout);
        }
        state.keyboardglow_safe=knownSafe || transientSafe;
        state.keyboardglow_transientSafe=transientSafe;
        state.keyboardglow_returnEnabled=NO;
        if (knownSafe) {
            state.keyboardglow_lastSafeSpaceView=layout;
            state.keyboardglow_lastSafeSpaceWindow=layout.window;
            state.keyboardglow_lastSafeSpaceTime=CACurrentMediaTime();
            state.keyboardglow_lastSafeSpaceGeneration=state.keyboardglow_presentationGeneration;
            SEL kind=@selector(keyboardType);
            state.keyboardglow_hasLastSafeKeyboardType=keyboardglow_matches(traits,kind,@encode(NSInteger));
            if (state.keyboardglow_hasLastSafeKeyboardType)
                state.keyboardglow_lastSafeKeyboardType=((NSInteger(*)(id,SEL))objc_msgSend)(traits,kind);
        } else if (!transientSafe) {
            state.keyboardglow_lastSafeSpaceView=nil;
            state.keyboardglow_lastSafeSpaceWindow=nil;
            state.keyboardglow_lastSafeSpaceTime=0;
            state.keyboardglow_lastSafeSpaceGeneration=0;
            state.keyboardglow_hasLastSafeKeyboardType=NO;
            state.keyboardglow_transientSafe=NO;
        }
        keyboardglow_refreshLayout(layout,!transientSafe);
    }
    %orig;
    if (NSThread.isMainThread) {
        KeyboardGlowLayoutState *state = keyboardglow_state((UIView *)self);
        keyboardglow_diagOnce(&keyboardglow_diagKeyboardShown, "keyboard-layout", state.keyboardglow_safe
                              ? "visible; safe-traits=yes" : "visible; safe-traits=no");
    }
}

- (void)_setReturnKeyEnabled:(BOOL)enabled withDisplayName:(id)display withType:(int)type {
    if (NSThread.isMainThread) {
        KeyboardGlowLayoutState *state = keyboardglow_state((UIView *)self);
        state.keyboardglow_returnType = type;
        state.keyboardglow_returnEnabled = enabled;
    }
    %orig;
    if (NSThread.isMainThread) keyboardglow_diagReturnKey(type, enabled);
    if (NSThread.isMainThread && keyboardglow_enabled) keyboardglow_refreshLayout((UIView *)self, NO);
}

- (void)didMoveToWindow {
    %orig;
    if (!NSThread.isMainThread) return;
    UIView *layout = (UIView *)self;
    if (!layout.window) {
        keyboardglow_endSpaceTouch(layout);
        KeyboardGlowLayoutState *state=keyboardglow_state(layout);
        state.keyboardglow_presentationGeneration++;
        state.keyboardglow_safe=NO; state.keyboardglow_transientSafe=NO;
        state.keyboardglow_lastSafeSpaceView=nil; state.keyboardglow_lastSafeSpaceWindow=nil;
        state.keyboardglow_lastSafeSpaceTime=0; state.keyboardglow_lastSafeSpaceGeneration=0;
        state.keyboardglow_hasLastSafeKeyboardType=NO;
        keyboardglow_clearRecentSafeSpaceContexts(layout);
        keyboardglow_nativeLayout(layout,YES);
        keyboardglow_endGlow(layout, YES);
        keyboardglow_refreshLayout(layout, YES);
    }
}
%end
%end

%group KeyboardGlowRender
%hook UIKBKeyView
- (id)renderFlagsForTraits:(id)traits {
    id flags = %orig;
    if (!NSThread.isMainThread || !keyboardglow_enabled) return flags;
    KeyboardGlowLayers *layers = objc_getAssociatedObject(self, &keyboardglow_layersKey);
    if (!layers) {
        layers = [KeyboardGlowLayers new];
        objc_setAssociatedObject(self, &keyboardglow_layersKey, layers, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    layers.keyboardglow_separate = 0;
    layers.keyboardglow_combined = 0;
    SEL blend = @selector(blendForm);
    if (![flags isKindOfClass:NSArray.class] || [flags count] > 16 ||
        !keyboardglow_matches(traits, blend, @encode(long long)) ||
        ((long long (*)(id, SEL))objc_msgSend)(traits, blend) == 3) return flags;
    for (id item in flags) {
        if (![item isKindOfClass:NSNumber.class]) { layers.keyboardglow_separate = 0; break; }
        unsigned f = [item unsignedIntValue];
        if (f == 1 || f == 2 || f == 4) layers.keyboardglow_separate |= f;
        else layers.keyboardglow_combined |= f;
    }
    return flags;
}

- (void)displayLayer:(CALayer *)layer {
    %orig;
    keyboardglow_styleCap((UIView *)self);
    keyboardglow_refreshPressedCap((UIView *)self);
    keyboardglow_scheduleKeyRestyle((UIView *)self);
}

- (void)prepareForDisplay {
    %orig;
    keyboardglow_styleCap((UIView *)self);
    keyboardglow_refreshPressedCap((UIView *)self);
    keyboardglow_scheduleKeyRestyle((UIView *)self);
}

- (void)updateForKeyplane:(id)plane key:(id)key {
    BOOL isSpace = [key isKindOfClass:keyboardglow_treeClass] &&
        keyboardglow_keyHasName(key, @[@"Space-Key"]);
    if (isSpace) keyboardglow_diagSpaceView((UIView *)self, "keyplane-before-orig");
    if (NSThread.isMainThread) {
        BOOL spaceAppearance = keyboardglow_spaceAppearanceState((UIView *)self) != 0;
        BOOL keepSpaceTitle = keyboardglow_enabled && keyboardglow_spaceTitle.length && (isSpace || spaceAppearance);
        BOOL preserveLabel = keepSpaceTitle && keyboardglow_preserveSpaceLabelForRedraw((UIView *)self);
        if (!keepSpaceTitle) keyboardglow_restoreKey((UIView *)self);
        else keyboardglow_diagSpaceView((UIView *)self, preserveLabel
            ? "keyplane-label-preserved" : "keyplane-custom-title-pending");
        objc_setAssociatedObject(self, &keyboardglow_layersKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    %orig;
    if (isSpace) {
        keyboardglow_diagSpaceView((UIView *)self, "keyplane-after-orig");
        keyboardglow_scheduleSpaceRepair((UIView *)self,key,(UIView *)self,keyboardglow_object((UIView *)self,@selector(keyplane)),0);
    }
    keyboardglow_scheduleKeyRestyle((UIView *)self);
}
%end
%end

static void keyboardglow_sampleReleasedEffect(UIView *layout,KeyboardGlowWeakViewBox *box,const char *phase) {
    if (!keyboardglow_diagnosticsEnabled || !NSThread.isMainThread || !layout || !box) return;
    if (!keyboardglow_currentTouchValid(layout,box)) return;
    UIView *target=keyboardglow_normalKeyViewAfterRelease(layout,box);
    UIView *old=box.keyboardglow_releaseSource;
    KeyboardGlowPressedEffectMetrics metrics;
    keyboardglow_pressedEffectMetrics(target,layout,&metrics);
    KeyboardGlowPressedEffectMetrics oldMetrics=metrics;
    keyboardglow_pressedEffectMetrics(old,layout,&oldMetrics);
    char detail[512];
    snprintf(detail,sizeof(detail),"touch=%lu role=%s phase=%s target=%lu normal=%d old=%lu oldWin=%d oldTint=%d/%.2f/%.2f oldFade=%d newTint=%d/%.2f/%.2f newFade=%d fallback=%d/%.2f/%.2f fbFade=%d elapsed=%.3f remaining=%.3f",
        (unsigned long)box.keyboardglow_touchID,box.keyboardglow_role.UTF8String? :"other",phase?:"unknown",
        (unsigned long)keyboardglow_diagViewID(target),target!=nil,(unsigned long)keyboardglow_diagViewID(old),old.window==layout.window,
        oldMetrics.keyTintAttached,oldMetrics.keyModelOpacity,oldMetrics.keyPresentationOpacity,oldMetrics.keyFadeAttached,
        metrics.keyTintAttached,metrics.keyModelOpacity,metrics.keyPresentationOpacity,metrics.keyFadeAttached,
        metrics.fallbackAttached,metrics.fallbackModelOpacity,metrics.fallbackPresentationOpacity,metrics.fallbackFadeAttached,
        MAX(0,CACurrentMediaTime()-box.keyboardglow_touchEndedAt),MAX(0,box.keyboardglow_releaseDeadline-CACurrentMediaTime()));
    keyboardglow_diag("release-frame",detail);
}
static void keyboardglow_scheduleReleasedSamples(UIView *layout,KeyboardGlowWeakViewBox *box,unsigned index) {
    static const NSTimeInterval times[]={0.03,0.12,0.3,0.6,1.0,1.5,1.82};
    if (index>=sizeof(times)/sizeof(times[0]) || !keyboardglow_diagnosticsEnabled) return;
    __weak UIView *weakLayout=layout;
    NSUInteger epoch=keyboardglow_diagnosticEpoch;
    CFTimeInterval due=box.keyboardglow_touchEndedAt+times[index];
    NSTimeInterval delay=MAX(0.001,due-CACurrentMediaTime());
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        UIView *strongLayout=weakLayout;
        if (!strongLayout || objc_getAssociatedObject(strongLayout,&keyboardglow_pressedSpaceBoxKey)!=box) return;
        if (!keyboardglow_diagnosticsEnabled || epoch!=keyboardglow_diagnosticEpoch) return;
        keyboardglow_sampleReleasedEffect(strongLayout,box,"timeline");
        keyboardglow_scheduleReleasedSamples(strongLayout,box,index+1);
    });
}

static void keyboardglow_finishTouch(UIView *layout, BOOL fade) {
    if (!NSThread.isMainThread) {
        __weak UIView *weakLayout = layout;
        dispatch_async(dispatch_get_main_queue(), ^{
            UIView *strongLayout = weakLayout;
            if (strongLayout) keyboardglow_finishTouch(strongLayout, fade);
        });
        return;
    }
    KeyboardGlowWeakViewBox *box = objc_getAssociatedObject(layout, &keyboardglow_pressedSpaceBoxKey);
    UIView *pressedKey = box.keyboardglow_view;
    if (box) {
        if (!box.keyboardglow_touchEnded) {
            if (keyboardglow_diagnosticsEnabled) box.keyboardglow_releaseSource=pressedKey;
            box.keyboardglow_touchEndedAt=CACurrentMediaTime();
            box.keyboardglow_releaseDeadline=box.keyboardglow_touchEndedAt+1.8;
        }
        box.keyboardglow_touchEnded = YES;
        keyboardglow_traceRender("release-before-orig",pressedKey,box,"fade-begin");
        if (keyboardglow_diagnosticsEnabled) keyboardglow_sampleReleasedEffect(layout,box,"before-orig");
        if (pressedKey && keyboardglow_spaceAppearanceState(pressedKey))
            keyboardglow_diagSpaceView(pressedKey, fade ? "touch-up-before-restore" : "touch-cancel-before-restore");
        if (pressedKey) {
            keyboardglow_fadePressedKey(pressedKey);
            keyboardglow_fadePressedFallback(layout);
        } else keyboardglow_fadeLatestPressedKey(layout);
        __weak UIView *weakLayout = layout;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.85*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            UIView *strongLayout=weakLayout;
            if (strongLayout && objc_getAssociatedObject(strongLayout,&keyboardglow_pressedSpaceBoxKey)==box)
                objc_setAssociatedObject(strongLayout,&keyboardglow_pressedSpaceBoxKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        });
    } else {
        objc_setAssociatedObject(layout, &keyboardglow_pressedSpaceBoxKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (fade) keyboardglow_diagOnce(&keyboardglow_diagReleaseOnce, "touch-up", "pressed-key-background-fade-started");
    else keyboardglow_diagOnce(&keyboardglow_diagCancelOnce, "touch-cancel", "pressed-key-background-fade-started");
    keyboardglow_endGlow(layout, NO);
}

static BOOL keyboardglow_applyPressedTint(UIView *layout, KeyboardGlowWeakViewBox *box, const char **reason) {
    UIView *keyView=box.keyboardglow_view;
    if (!NSThread.isMainThread || !layout.window || !keyView || keyView.window!=layout.window ||
        keyboardglow_object(keyView,@selector(key))!=box.keyboardglow_key) {
        if (reason) *reason="pressed-key-view-missing-or-reused";
        return NO;
    }
    KeyboardGlowLayers *layers=keyboardglow_pressedLayers(keyView,reason);
    if (!layers) return NO;
    return keyboardglow_showPressedKey(layout,keyView,layers,box.keyboardglow_color,reason);
}

static BOOL keyboardglow_currentTouchValid(UIView *layout,KeyboardGlowWeakViewBox *box) {
    return NSThread.isMainThread && keyboardglow_enabled && layout.window && box &&
        objc_getAssociatedObject(layout,&keyboardglow_pressedSpaceBoxKey)==box &&
        box.keyboardglow_window==layout.window && box.keyboardglow_plane &&
        box.keyboardglow_plane==keyboardglow_object(layout,@selector(keyplane)) &&
        box.keyboardglow_spacePresentationGeneration==keyboardglow_state(layout).keyboardglow_presentationGeneration &&
        keyboardglow_stateSafeNow(keyboardglow_state(layout));
}
static BOOL keyboardglow_normalReleaseGeometryMatches(UIView *view,UIView *layout,KeyboardGlowWeakViewBox *box) {
    if (!view || !box.keyboardglow_hasFrame) return NO;
    CGRect actual=[view convertRect:view.bounds toView:layout],expected=box.keyboardglow_frameInLayout;
    if (!keyboardglow_canPlaceCap(actual,layout.bounds) || !keyboardglow_canPlaceCap(expected,layout.bounds)) return NO;
    CGFloat wt=MAX(4.0,expected.size.width*0.18),ht=MAX(4.0,expected.size.height*0.18);
    CGPoint ac=CGPointMake(CGRectGetMidX(actual),CGRectGetMidY(actual));
    CGPoint ec=CGPointMake(CGRectGetMidX(expected),CGRectGetMidY(expected));
    return fabs(actual.size.width-expected.size.width)<=wt && fabs(actual.size.height-expected.size.height)<=ht &&
        fabs(ac.x-ec.x)<=wt && fabs(ac.y-ec.y)<=ht;
}
static UIView *keyboardglow_normalKeyViewAfterRelease(UIView *layout,KeyboardGlowWeakViewBox *box) {
    if (!layout || !box || !box.keyboardglow_touchEnded || !box.keyboardglow_hasFrame || !keyboardglow_keyViewClass) return nil;
    id plane=keyboardglow_object(layout,@selector(keyplane));
    if (!plane || plane!=box.keyboardglow_plane) return nil;
    NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithObject:layout]; UIView *found=nil;
    for (NSUInteger i=0;i<queue.count;i++) {
        if (i>=128) return nil;
        UIView *parent=queue[i]; NSUInteger depth=0;
        for (UIView *v=parent;v && v!=layout;v=v.superview) if (++depth>32) return nil;
        for (UIView *candidate in parent.subviews) {
            if ([candidate isKindOfClass:keyboardglow_keyViewClass] &&
                candidate.window==layout.window && !candidate.hidden && candidate.alpha>0.01 &&
                keyboardglow_object(candidate,@selector(key))==box.keyboardglow_key &&
                keyboardglow_object(candidate,@selector(keyplane))==plane &&
                keyboardglow_normalReleaseGeometryMatches(candidate,layout,box)) {
                if (found && found!=candidate) return nil;
                found=candidate;
            }
            if (queue.count+parent.subviews.count>128) return nil;
        }
        [queue addObjectsFromArray:parent.subviews];
    }
    return found;
}
static UIView *keyboardglow_resolveCurrentCap(UIView *layout,KeyboardGlowWeakViewBox *box) {
    if (!keyboardglow_currentTouchValid(layout,box)) return nil;
    if (box.keyboardglow_touchEnded) return keyboardglow_normalKeyViewAfterRelease(layout,box);
    UIView *view=keyboardglow_nativeKeyViewForTouch(layout,box.keyboardglow_key,box.keyboardglow_touchPoint);
    if (!view) {
        const char *one[]={"@"}; SEL selector=@selector(viewForKey:);
        if (keyboardglow_signature(class_getInstanceMethod(object_getClass(layout),selector),"@",one,1)) {
            id candidate=((id(*)(id,SEL,id))objc_msgSend)(layout,selector,box.keyboardglow_key);
            if ([candidate isKindOfClass:UIView.class])
                view=keyboardglow_keyViewForTouch(candidate,layout,box.keyboardglow_key,box.keyboardglow_touchPoint);
        }
    }
    if (!view && !box.keyboardglow_touchEnded) view=box.keyboardglow_view;
    if (!view || view.window!=layout.window || view.hidden || view.alpha<=0.01 ||
        keyboardglow_object(view,@selector(key))!=box.keyboardglow_key || keyboardglow_layoutOf(view)!=layout) return nil;
    return view;
}
static BOOL keyboardglow_refreshReleasedCap(UIView *layout,KeyboardGlowWeakViewBox *box,UIView *view) {
    if (!keyboardglow_currentTouchValid(layout,box) || !keyboardglow_glowEnabled ||
        !box.keyboardglow_touchEnded || box.keyboardglow_releaseDeadline<=CACurrentMediaTime() ||
        keyboardglow_object(view,@selector(key))!=box.keyboardglow_key) return NO;
    const char *reason="fade-target-layers-unavailable";
    KeyboardGlowLayers *layers=keyboardglow_pressedLayers(view,&reason);
    BOOL ok=layers && keyboardglow_handoffPressedFade(layout,box.keyboardglow_view,view,layers,
        box.keyboardglow_color,box.keyboardglow_releaseDeadline,&reason);
    if (ok) box.keyboardglow_view=view;
    keyboardglow_traceRender("release-handoff",view,box,reason);
    return ok;
}
static void keyboardglow_refreshPressedCap(UIView *view) {
    if (!NSThread.isMainThread || !keyboardglow_enabled || !keyboardglow_glowEnabled || !view.window) return;
    UIView *layout=keyboardglow_layoutOf(view);
    KeyboardGlowWeakViewBox *box=objc_getAssociatedObject(layout,&keyboardglow_pressedSpaceBoxKey);
    if (!keyboardglow_currentTouchValid(layout,box) || keyboardglow_object(view,@selector(key))!=box.keyboardglow_key) return;
    if (box.keyboardglow_touchEnded) { (void)keyboardglow_refreshReleasedCap(layout,box,view); return; }
    if (box.keyboardglow_view!=view) {
        if (box.keyboardglow_view) keyboardglow_fadePressedKey(box.keyboardglow_view);
        else keyboardglow_fadeLatestPressedKey(layout);
        box.keyboardglow_view=view;
    }
    const char *reason=NULL;
    BOOL ok=keyboardglow_applyPressedTint(layout,box,&reason);
    keyboardglow_traceRender("pressed-redraw-result",view,box,reason);
    if (!ok) keyboardglow_schedulePressedTintRetry(layout,box,0);
}
static void keyboardglow_schedulePressedTintRetry(UIView *layout, KeyboardGlowWeakViewBox *box, NSUInteger attempt) {
    static const NSTimeInterval delays[]={0.04,0.10,0.18,0.32,0.50};
    if (attempt>=5 || !box || box.keyboardglow_retryScheduled || box.keyboardglow_retryCount>=5) return;
    NSUInteger index=box.keyboardglow_retryCount++;
    box.keyboardglow_retryScheduled=YES;
    __weak UIView *weakLayout=layout;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delays[index]*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        UIView *strongLayout=weakLayout;
        if (!keyboardglow_currentTouchValid(strongLayout,box)) {
            box.keyboardglow_retryScheduled=NO;
            keyboardglow_traceRender("pressed-retry-ended",box.keyboardglow_view,box,"stale-window-generation-or-disabled"); return;
        }
        UIView *view=keyboardglow_resolveCurrentCap(strongLayout,box);
        BOOL ok=NO; const char *reason="current-key-view-unavailable";
        if (view) {
            if (box.keyboardglow_touchEnded) ok=keyboardglow_refreshReleasedCap(strongLayout,box,view);
            else {
                box.keyboardglow_view=view;
                if (keyboardglow_isSpaceKeyModel(box.keyboardglow_key)) keyboardglow_styleCap(view);
                ok=!keyboardglow_glowEnabled || keyboardglow_applyPressedTint(strongLayout,box,&reason);
                if (keyboardglow_isSpaceKeyModel(box.keyboardglow_key) && keyboardglow_spaceTitle.length)
                    ok=ok && (keyboardglow_nativeSpaceActive(box.keyboardglow_key) || keyboardglow_spaceAppearanceState(view)==31u);
            }
        }
        box.keyboardglow_retryScheduled=NO;
        keyboardglow_traceRender(ok?"pressed-key-color-retry-succeeded":"pressed-key-color-retry-pending",view,box,reason);
        if (!ok && box.keyboardglow_retryCount<5) keyboardglow_schedulePressedTintRetry(strongLayout,box,attempt+1);
        else if (!ok) keyboardglow_traceRender("pressed-key-color-retry-exhausted",view,box,reason);
    });
}
static void keyboardglow_afterNativeRelease(UIView *layout) {
    if (!NSThread.isMainThread) return;
    KeyboardGlowWeakViewBox *box=objc_getAssociatedObject(layout,&keyboardglow_pressedSpaceBoxKey);
    if (!box || !box.keyboardglow_touchEnded) return;
    keyboardglow_traceRender("release-after-orig",box.keyboardglow_view,box,"native-release-returned");
    if (!keyboardglow_glowEnabled || !box.keyboardglow_color) return;
    UIView *current=keyboardglow_resolveCurrentCap(layout,box);
    if (keyboardglow_refreshReleasedCap(layout,box,current)) return;
    __weak UIView *weakLayout=layout;
    static const double delays[]={0.04,0.12,0.24,0.42,0.68,1.02,1.40};
    for (NSUInteger i=0;i<sizeof(delays)/sizeof(delays[0]);i++) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delays[i]*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        UIView *owner=weakLayout;
        if (!keyboardglow_currentTouchValid(owner,box) || !box.keyboardglow_touchEnded) return;
        (void)keyboardglow_refreshReleasedCap(owner,box,keyboardglow_resolveCurrentCap(owner,box));
    });
}

%group KeyboardGlowTouch
%hook UIKeyboardLayoutStar
- (void)touchDownWithKey:(id)key withTouchInfo:(id)touch atPoint:(CGPoint)point executionContext:(id)ctx {
    NSUInteger pendingTouchID=0;
    NSString *pendingRole=@"other";
    if (NSThread.isMainThread && keyboardglow_enabled && [key isKindOfClass:keyboardglow_treeClass]) {
        UIView *nativeLayout=(UIView *)self;
        KeyboardGlowLayoutState *nativeState=keyboardglow_state(nativeLayout);
        if (nativeState.keyboardglow_spaceTouchActive &&
            (!keyboardglow_isSpaceKeyModel(key) || !keyboardglow_spaceTouchActive(nativeLayout,key)))
            keyboardglow_endSpaceTouch(nativeLayout);
        if (keyboardglow_isSpaceKeyModel(key)) keyboardglow_beginSpaceTouch(nativeLayout,key);
        keyboardglow_nativeBindKey(nil,key,keyboardglow_object(nativeLayout,@selector(keyplane)),nativeLayout);
        if (keyboardglow_diagnosticsEnabled && nativeLayout.window && keyboardglow_stateSafeNow(nativeState)) {
            pendingTouchID=++keyboardglow_touchSerial;
            nativeState.keyboardglow_pendingTouchID=pendingTouchID;
            pendingRole=[NSString stringWithUTF8String:keyboardglow_restKeyRole(key,nativeState)?:"other"];
            nativeState.keyboardglow_pendingRole=pendingRole;
            char detail[96];
            snprintf(detail,sizeof(detail),"touch=%lu role=%s window=%d",(unsigned long)pendingTouchID,
                pendingRole.UTF8String?:"other",nativeLayout.window!=nil);
            keyboardglow_diag("touch-down-before-orig",detail);
        }
    }
    %orig;
    if (!NSThread.isMainThread) return;
    UIView *layout=(UIView *)self;
    KeyboardGlowLayoutState *touchState=keyboardglow_state(layout);
    if (pendingTouchID && touchState.keyboardglow_pendingTouchID==pendingTouchID) {
        touchState.keyboardglow_pendingTouchID=0;
        touchState.keyboardglow_pendingRole=nil;
    }
    KeyboardGlowWeakViewBox *previousBox=objc_getAssociatedObject(layout,&keyboardglow_pressedSpaceBoxKey);
    if (previousBox.keyboardglow_view) keyboardglow_fadePressedKey(previousBox.keyboardglow_view);
    else keyboardglow_fadeLatestPressedKey(layout);
    objc_setAssociatedObject(layout,&keyboardglow_pressedSpaceBoxKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!keyboardglow_enabled || !layout.window || !keyboardglow_stateSafeNow(keyboardglow_state(layout)) ||
        ![key isKindOfClass:keyboardglow_treeClass]) {
        keyboardglow_diagOnce(&keyboardglow_diagNoSafeLayout,"touch-skip","unsafe-or-disabled-layout");
        return;
    }
    if (!isfinite(point.x) || !isfinite(point.y) || !CGRectContainsPoint(layout.bounds,point)) {
        keyboardglow_diagOnce(&keyboardglow_diagWaveSkipOnce,"touch-skip","touch-point-outside-keyboard");
        return;
    }
    keyboardglow_diagOnce(&keyboardglow_diagTouchOnce,"touch-hook","keyboard-touch-callback-entered");
    KeyboardGlowLayoutState *state=keyboardglow_state(layout);
    const char *role=keyboardglow_restKeyRole(key,state);
    BOOL isSpace=role && strcmp(role,"space")==0;
    static const char *roles[]={"shift","number-plane","space","delete","return","other"};
    keyboardglow_diagRole("key-touch",role?:"other",&keyboardglow_diagTouchRoleMask,roles,sizeof(roles)/sizeof(roles[0]));

    UIView *cap=keyboardglow_nativeKeyViewForTouch(layout,key,point);
    if (cap) keyboardglow_diag("key-owner","active-registry-view-matched");
    SEL forKey=@selector(viewForKey:); const char *arg[]={"@"};
    if (!cap && keyboardglow_signature(class_getInstanceMethod(object_getClass(self),forKey),"@",arg,1)) {
        UIView *candidate=((id(*)(id,SEL,id))objc_msgSend)(self,forKey,key);
        cap=keyboardglow_keyViewForTouch(candidate,layout,key,point);
    }
    if (!cap) {
        UIView *hitView=[layout hitTest:point withEvent:nil];
        cap=keyboardglow_keyViewForTouch(hitView,layout,key,point);
    }
    CGRect keyFrame=CGRectNull;
    CGFloat nativeRadius=0; UIRectCorner nativeCorners=0;
    BOOL nativeGeometry=keyboardglow_nativeGeometry(key,layout,point,&keyFrame,&nativeRadius,&nativeCorners);
    if (!nativeGeometry && cap && cap.window==layout.window) {
        CGRect converted=[cap convertRect:cap.bounds toView:layout];
        if (keyboardglow_canPlaceCap(converted,layout.bounds)) keyFrame=converted;
    }
    if (CGRectIsNull(keyFrame)) {
        SEL padded=@selector(paddedFrame);
        if (keyboardglow_matches(key,padded,@encode(CGRect))) {
            CGRect rect=((CGRect(*)(id,SEL))objc_msgSend)(key,padded);
            if (keyboardglow_canPlaceCap(rect,layout.bounds) && CGRectContainsPoint(rect,point))
                keyFrame=rect;
        }
    }
    KeyboardGlowWeakViewBox *box=[KeyboardGlowWeakViewBox new];
    box.keyboardglow_view=cap;
    box.keyboardglow_touchPoint=point;
    box.keyboardglow_plane=keyboardglow_object(layout,@selector(keyplane));
    box.keyboardglow_touchID=pendingTouchID ?: ++keyboardglow_touchSerial;
    box.keyboardglow_role=pendingRole ?: @"other";
    box.keyboardglow_window=layout.window;
    box.keyboardglow_spacePresentationGeneration=state.keyboardglow_presentationGeneration;
    box.keyboardglow_key = key;
    box.keyboardglow_color = keyboardglow_randomKeyColor();
    box.keyboardglow_frameInLayout=keyFrame;
    box.keyboardglow_hasFrame=!CGRectIsNull(keyFrame);
    objc_setAssociatedObject(layout,&keyboardglow_pressedSpaceBoxKey,box,OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    if (isSpace) keyboardglow_diagSpaceView(cap,cap?"touch-down":"touch-down-no-key-view");
    if (!keyboardglow_glowEnabled) {
        if (isSpace && keyboardglow_spaceTitle.length) keyboardglow_schedulePressedTintRetry(layout,box,0);
        keyboardglow_diagOnce(&keyboardglow_diagWaveSkipOnce,"touch-skip","glow-disabled");
        return;
    }
    const char *capReason="key-view-unavailable";
    BOOL capShown=cap && keyboardglow_applyPressedTint(layout,box,&capReason);
    keyboardglow_traceRender("pressed-cap-result",cap,box,capReason);
    const char *layerReason=capReason;
    BOOL shown=capShown;
    if (!shown && box.keyboardglow_hasFrame) {
        BOOL frameTinted=nativeGeometry
            ? keyboardglow_showPressedGeometry(layout,box.keyboardglow_frameInLayout,nativeRadius,nativeCorners,box.keyboardglow_color,&layerReason)
            : keyboardglow_showPressedFrame(layout,box.keyboardglow_frameInLayout,box.keyboardglow_color,&layerReason);
        if (frameTinted) keyboardglow_diag(nativeGeometry?"pressed-key-native-geometry-applied":"pressed-key-frame-fallback-applied",layerReason);
        shown=frameTinted;
    }
    // A fallback only shows a rectangle; it must NOT cancel retries for the real cap.
    if (!capShown) keyboardglow_schedulePressedTintRetry(layout,box,0);
    else if (isSpace && keyboardglow_spaceTitle.length && !keyboardglow_nativeSpaceActive(key) &&
        keyboardglow_spaceAppearanceState(cap)!=31u) keyboardglow_schedulePressedTintRetry(layout,box,0);
    if (shown) {
        keyboardglow_diagOnce(&keyboardglow_diagWaveOnce,"touch-effect","pressed-key-background-changed; release-fade=1.8s");
    } else {
        BOOL willRetry = cap != nil;
        char detail[112];
        snprintf(detail,sizeof(detail),"pressed-key-color-skipped reason=%s; retry=%s",layerReason,
                 willRetry ? "bounded-main-queue" : "none-no-keyview");
        keyboardglow_diagOnce(&keyboardglow_diagWaveSkipOnce,"touch-skip",detail);
        (void)willRetry; // The bounded real-cap retry is scheduled independently above.
    }
}

- (void)touchUp:(id)touch executionContext:(id)ctx {
    UIView *layout=(UIView *)self;
    KeyboardGlowWeakViewBox *box=objc_getAssociatedObject(layout,&keyboardglow_pressedSpaceBoxKey);
    NSUInteger touchID=box.keyboardglow_touchID;
    keyboardglow_finishTouch(layout,YES);
    %orig;
    keyboardglow_endSpaceTouch(layout);
    keyboardglow_afterNativeRelease(layout);
    box=objc_getAssociatedObject(layout,&keyboardglow_pressedSpaceBoxKey);
    if (NSThread.isMainThread && keyboardglow_diagnosticsEnabled && box && box.keyboardglow_touchID==touchID) {
        keyboardglow_sampleReleasedEffect(layout,box,"after-orig");
        keyboardglow_scheduleReleasedSamples(layout,box,0);
    }
}

- (void)touchCancelled:(id)touch executionContext:(id)ctx {
    keyboardglow_finishTouch((UIView *)self, NO);
    %orig;
    keyboardglow_endSpaceTouch((UIView *)self);
    keyboardglow_afterNativeRelease((UIView *)self);
}
%end
%end

static BOOL keyboardglow_supportedHost(void) {
    NSOperatingSystemVersion os = NSProcessInfo.processInfo.operatingSystemVersion;
    if (os.majorVersion != 16 || os.minorVersion != 5 || geteuid() != 501) return NO;
    NSBundle *bundle = NSBundle.mainBundle;
    NSString *extension = bundle.bundlePath.pathExtension;
    // Apple keyboards can render in the host .app, InputUI, or a UIKit text-input .appex.
    // Keep the framework filter broad, but hook only processes that actually load the
    // independently signature-checked keyboard classes below.
    return [extension isEqualToString:@"app"] || [extension isEqualToString:@"appex"] ||
        [bundle.bundleIdentifier isEqualToString:@"com.apple.InputUI"];
}

static id keyboardglow_runtimeObserver, keyboardglow_activeObserver, keyboardglow_preferencesObserver;

static void keyboardglow_nativeSpaceDiagnostic(UIView *view,const char *stage) {
    keyboardglow_diagSpaceView(view,stage);
}

static BOOL keyboardglow_nativeLayoutSafeNow(UIView *layout) {
    if (!keyboardglow_enabled || !layout || !layout.window) return NO;
    KeyboardGlowLayoutState *state=keyboardglow_state(layout);
    if (keyboardglow_stateSafeNow(state)) return YES;
    // A press latch is issued only from a previously verified ordinary layout,
    // before UIKit processes Space touch-down; it authorizes that Space redraw only.
    return state.keyboardglow_spaceTouchActive && state.keyboardglow_spaceTouchWindow==layout.window &&
        state.keyboardglow_spaceTouchGeneration==state.keyboardglow_presentationGeneration &&
        keyboardglow_spaceTitle.length>0;
}

static void keyboardglow_tryInstallKeyboardHooks(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ keyboardglow_tryInstallKeyboardHooks(); });
        return;
    }
    if (!keyboardglow_supportedHost()) return;
    Class layout = objc_getClass("UIKeyboardLayoutStar");
    Class keyView = objc_getClass("UIKBKeyView");
    Class tree = objc_getClass("UIKBTree");
    if (!layout || !keyView || !tree || ![layout isSubclassOfClass:UIView.class]) {
        keyboardglow_diagOnce(&keyboardglow_diagLayoutOnce, "hook-class", "layout-or-tree-not-loaded");
        return;
    }
    // Install only after keyboard classes exist; Native factory IMPs are hooked lazily
    // from the concrete factory instance seen by a key view, never by global class scan.
    keyboardglow_installNativeRendering(keyboardglow_nativeLayoutSafeNow,keyboardglow_nativeSpaceDiagnostic);
    const char *show[] = {"@", "@", "@", "@", "@", @encode(BOOL)};
    const char *ret[] = {@encode(BOOL), "@", "i"};
    const char *one[] = {"@"};
    const char *two[] = {"@", "@"};
    const char *down[] = {"@", "@", @encode(CGPoint), "@"};
    BOOL layoutOK = keyboardglow_ownSignature(layout, @selector(showKeyboardWithInputMode:renderConfig:inputTraits:screenTraits:splitTraits:reload:), "v", show, 6) &&
        keyboardglow_ownSignature(layout, @selector(_setReturnKeyEnabled:withDisplayName:withType:), "v", ret, 3) &&
        keyboardglow_ownSignature(layout, @selector(didMoveToWindow), "v", NULL, 0);
    if (!layoutOK) keyboardglow_diagOnce(&keyboardglow_diagLayoutOnce, "hook-signature", "layout-method-encoding-mismatch");
    if (layoutOK && !keyboardglow_layoutInstalled) {
        keyboardglow_layoutClass = layout;
        keyboardglow_treeClass = tree;
        if (!keyboardglow_keyViews) keyboardglow_keyViews = [NSHashTable weakObjectsHashTable];
        if (!keyboardglow_layouts) keyboardglow_layouts = [NSHashTable weakObjectsHashTable];
        %init(KeyboardGlowLayout, UIKeyboardLayoutStar=layout);
        keyboardglow_layoutInstalled = YES;
    }
    if (keyboardglow_layoutInstalled)
        keyboardglow_diagOnce(&keyboardglow_currentLayoutInstallLogged, "hook-install", "layout=installed");

    BOOL renderClassOK = keyView && [keyView isSubclassOfClass:UIView.class];
    BOOL renderOK = renderClassOK &&
        keyboardglow_ownSignature(keyView, @selector(renderFlagsForTraits:), "@", one, 1) &&
        keyboardglow_ownSignature(keyView, @selector(displayLayer:), "v", one, 1) &&
        keyboardglow_ownSignature(keyView, @selector(prepareForDisplay), "v", NULL, 0) &&
        keyboardglow_ownSignature(keyView, @selector(updateForKeyplane:key:), "v", two, 2);
    if (!renderClassOK) keyboardglow_diagOnce(&keyboardglow_diagRenderOnce, "hook-class", "key-view-not-loaded");
    else if (!renderOK) keyboardglow_diagOnce(&keyboardglow_diagRenderOnce, "hook-signature", "key-view-method-encoding-mismatch");
    if (renderOK && !keyboardglow_renderInstalled) {
        keyboardglow_treeClass = tree;
        keyboardglow_keyViewClass = keyView;
        %init(KeyboardGlowRender, UIKBKeyView=keyView);
        keyboardglow_renderInstalled = YES;
    }
    if (keyboardglow_renderInstalled)
        keyboardglow_diagOnce(&keyboardglow_currentRenderInstallLogged, "hook-install", "key-render=installed");

    BOOL touchOK = layoutOK &&
        keyboardglow_ownSignature(layout, @selector(touchDownWithKey:withTouchInfo:atPoint:executionContext:), "v", down, 4) &&
        keyboardglow_ownSignature(layout, @selector(touchUp:executionContext:), "v", two, 2) &&
        keyboardglow_ownSignature(layout, @selector(touchCancelled:executionContext:), "v", two, 2);
    if (layoutOK && !touchOK) keyboardglow_diagOnce(&keyboardglow_diagTouchOnce, "hook-signature", "touch-method-encoding-mismatch");
    if (touchOK && !keyboardglow_touchInstalled) {
        keyboardglow_layoutClass = layout;
        keyboardglow_treeClass = tree;
        %init(KeyboardGlowTouch, UIKeyboardLayoutStar=layout);
        keyboardglow_touchInstalled = YES;
    }
    if (keyboardglow_touchInstalled)
        keyboardglow_diagOnce(&keyboardglow_currentTouchInstallLogged, "hook-install", "touch=installed");
}

static void keyboardglow_scheduleInstallRetries(void) {
    static const double delays[] = {0.0, 0.08, 0.25, 0.65, 1.4};
    for (NSUInteger i = 0; i < sizeof(delays)/sizeof(delays[0]); ++i) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[i] * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ keyboardglow_tryInstallKeyboardHooks(); });
    }
}

%ctor {
    @autoreleasepool {
        if (!keyboardglow_supportedHost()) return;
        [KeyboardGlowConfig keyboardglow_shared];
        if (!keyboardglow_preferencesObserver) {
            keyboardglow_preferencesObserver = [[NSNotificationCenter defaultCenter]
                addObserverForName:KeyboardGlowPreferencesChanged object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(__unused NSNotification *note) { keyboardglow_refreshConfiguration(); }];
        }
        if (!keyboardglow_runtimeObserver) {
            keyboardglow_runtimeObserver = [[NSNotificationCenter defaultCenter]
                addObserverForName:UIKeyboardWillShowNotification object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(__unused NSNotification *note) { keyboardglow_scheduleInstallRetries(); }];
        }
        if (!keyboardglow_activeObserver) {
            keyboardglow_activeObserver = [[NSNotificationCenter defaultCenter]
                addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(__unused NSNotification *note) { keyboardglow_scheduleInstallRetries(); }];
        }
        keyboardglow_refreshConfiguration();
        keyboardglow_diagOnce(&keyboardglow_diagProcessOnce, "process-start", "tweak-constructor-ran");
        keyboardglow_scheduleInstallRetries();
    }
}
