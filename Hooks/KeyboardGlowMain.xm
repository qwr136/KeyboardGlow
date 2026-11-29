#import <UIKit/UIKit.h>
#import "KeyboardGlowConfig.h"
#import "KeyboardGlowPreferences.h"
#import "KeyboardGlowPrivate.h"
#import "KeyboardGlowEffects.h"
#import "KeyboardGlowStyle.h"
#import "KeyboardGlowPolicy.h"
#import "KeyboardGlowLogging.h"
#import <os/log.h>
#import <stdio.h>
#import <unistd.h>
#import <stdlib.h>

@interface KeyboardGlowLayoutState : NSObject
@property(nonatomic) BOOL keyboardglow_safe;
@property(nonatomic) BOOL keyboardglow_returnEnabled;
@property(nonatomic) int keyboardglow_returnType;
@end
@implementation KeyboardGlowLayoutState
@end

@interface KeyboardGlowWeakViewBox : NSObject
@property(nonatomic, weak) UIView *keyboardglow_view;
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
static char keyboardglow_pressedSpaceBoxKey;
static void keyboardglow_tryInstallKeyboardHooks(void);

static void keyboardglow_diag(const char *event, const char *detail) {
    if (!keyboardglow_diagnosticsEnabled) return;
    if (!keyboardglow_diagnosticLog) {
        keyboardglow_diagnosticLog = os_log_create("com.minis.keyboardglow", "diagnostic");
    }
    const char *bundleID = NSBundle.mainBundle.bundleIdentifier.UTF8String;
    os_log_with_type(keyboardglow_diagnosticLog, OS_LOG_TYPE_INFO,
                     "%{public}s host=%{public}s %{public}s",
                     event ?: "event", bundleID ?: "unknown", detail ?: "");
}

static void keyboardglow_diagOnce(BOOL *reported, const char *event, const char *detail) {
    if (!reported || *reported || !keyboardglow_diagnosticsEnabled) return;
    *reported = YES;
    keyboardglow_diag(event, detail);
}

static BOOL keyboardglow_takeSpaceDiagnosticBudget(void) {
    @synchronized([KeyboardGlowLayoutState class]) {
        if (keyboardglow_diagSpaceEvents >= 96) return NO;
        ++keyboardglow_diagSpaceEvents;
        return YES;
    }
}

static void keyboardglow_diagSpaceView(UIView *view, const char *stage) {
    if (!keyboardglow_diagnosticsEnabled || !keyboardglow_takeSpaceDiagnosticBudget()) return;
    char detail[96];
    snprintf(detail, sizeof(detail), "stage=%s state=0x%02x", stage ?: "unknown",
             keyboardglow_spaceAppearanceState(view));
    keyboardglow_diag("space-render", detail);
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
    CGFloat saturation = 0.66 + (CGFloat)arc4random_uniform(2600) / 10000.0;
    CGFloat brightness = 0.91 + (CGFloat)arc4random_uniform(900) / 10000.0;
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

static KeyboardGlowLayoutState *keyboardglow_state(UIView *view) {
    return objc_getAssociatedObject(view, &keyboardglow_stateKey);
}

static UIView *keyboardglow_layoutOf(UIView *view) {
    for (UIView *v = view.superview; v; v = v.superview) {
        if ([v isKindOfClass:keyboardglow_layoutClass]) return v;
    }
    return nil;
}

static UIView *keyboardglow_keyViewFrom(UIView *view, UIView *layout) {
    for (UIView *candidate = view; candidate && candidate != layout; candidate = candidate.superview) {
        if (keyboardglow_keyViewClass && [candidate isKindOfClass:keyboardglow_keyViewClass]) return candidate;
    }
    return nil;
}

static CALayer *keyboardglow_layerForFlag(id obj, long long flag) {
    SEL sel = @selector(layerForRenderFlags:);
    const char *args[] = {@encode(long long)};
    if (!keyboardglow_signature(class_getInstanceMethod(object_getClass(obj), sel), "@", args, 1)) return nil;
    id layer = ((id (*)(id, SEL, long long))objc_msgSend)(obj, sel, flag);
    return [layer isKindOfClass:CALayer.class] ? layer : nil;
}

static void keyboardglow_collectKeyViews(UIView *container, NSMutableArray<UIView *> *views) {
    for (UIView *child in container.subviews) {
        if (keyboardglow_keyViewClass && [child isKindOfClass:keyboardglow_keyViewClass]) [views addObject:child];
        keyboardglow_collectKeyViews(child, views);
    }
}

static NSArray<NSValue *> *keyboardglow_neighborFrames(UIView *layout, UIView *target, BOOL *complete) {
    NSMutableArray<UIView *> *views = [NSMutableArray array];
    keyboardglow_collectKeyViews(layout, views);
    NSMutableArray<NSValue *> *frames = [NSMutableArray array];
    BOOL geometryComplete = YES;
    for (UIView *view in views) {
        if (view == target || view.hidden || view.alpha <= 0.01 ||
            [view isDescendantOfView:target] || [target isDescendantOfView:view]) continue;
        if (view.window != layout.window) { geometryComplete = NO; continue; }
        CALayer *background = keyboardglow_layerForFlag(view, 1);
        if (!background || background.superlayer != view.layer || !background.contents ||
            !CATransform3DIsIdentity(background.transform)) { geometryComplete = NO; continue; }
        CGRect frame = [view convertRect:background.frame toView:layout];
        if (!keyboardglow_canPlaceCap(frame, layout.bounds)) { geometryComplete = NO; continue; }
        [frames addObject:[NSValue valueWithCGRect:frame]];
    }
    if (!frames.count) geometryComplete = NO;
    if (complete) *complete = geometryComplete;
    return frames;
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
    KeyboardGlowLayoutState *state = keyboardglow_state(layout);
    id key = keyboardglow_object(view, @selector(key));
    BOOL namedSpace = [key isKindOfClass:keyboardglow_treeClass] &&
        keyboardglow_keyHasName(key, @[@"Space-Key"]);
    if (!state.keyboardglow_safe) {
        keyboardglow_diagOnce(&keyboardglow_diagNoSafeLayout, "keyboard-skip", "input-traits-not-eligible");
        keyboardglow_restoreKey(view);
        if (namedSpace) keyboardglow_diagSpaceView(view, "skip-unsafe-traits");
        return;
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
        title = keyboardglow_spaceTitle;
    } else if (isReturn && keyboardglow_returnColor) {
        color = keyboardglow_returnColor;
    }
    if (!title && !color) { keyboardglow_restoreKey(view); return; }
    static const char *restRoles[] = {"shift", "number-plane", "space", "delete", "return"};
    keyboardglow_diagRole("key-candidate", role, &keyboardglow_diagRoleMask,
                          restRoles, sizeof(restRoles)/sizeof(restRoles[0]));
    objc_setAssociatedObject(view, &keyboardglow_effectiveColorKey, color, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    KeyboardGlowLayers *layers = objc_getAssociatedObject(view, &keyboardglow_layersKey);
    if ((!title && !color) || !keyboardglow_backgroundFlag(layers.keyboardglow_separate, layers.keyboardglow_combined)) {
        keyboardglow_diagOnce(&keyboardglow_diagRenderSkipped, "key-style-skip", "isolated-background-glyph-flags-unavailable");
        keyboardglow_restoreKey(view);
        if (isSpace && title.length) keyboardglow_diagSpaceView(view, "style-restored-no-layer-flags");
        return;
    }
    layers.keyboardglow_background = keyboardglow_layerForFlag(view, 1);
    layers.keyboardglow_glyph = keyboardglow_layerForFlag(view, 4);
    [keyboardglow_keyViews addObject:view];
    keyboardglow_applyKeyAppearance(view, layers, title, color);
    if (isSpace && title.length) keyboardglow_diagSpaceView(view, "style-after-call");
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

static void keyboardglow_refreshLayout(UIView *layout, BOOL remove) {
    for (UIView *view in keyboardglow_keyViews.allObjects) {
        if (keyboardglow_layoutOf(view) != layout) continue;
        if (remove) keyboardglow_restoreKey(view);
        else keyboardglow_styleCap(view);
    }
}

static void keyboardglow_refreshConfiguration(void) {
    KeyboardGlowConfig *config = [KeyboardGlowConfig keyboardglow_shared];
    keyboardglow_enabled = [config keyboardglow_isEnabled];
    id glow = [config keyboardglow_valueForKey:@"glowEnabled" defaultValue:@YES];
    keyboardglow_glowEnabled = [glow isKindOfClass:NSNumber.class] && [glow boolValue];
    id randomKeys = [config keyboardglow_valueForKey:@"randomRestKeysEnabled" defaultValue:@NO];
    keyboardglow_randomKeysEnabled = [randomKeys isKindOfClass:NSNumber.class] && [randomKeys boolValue];
    keyboardglow_spaceTitle = keyboardglow_validTitle([config keyboardglow_valueForKey:@"spaceTitle" defaultValue:nil]);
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
    if (keyboardglow_diagnosticsEnabled && !wasDiagnosticsEnabled) {
        keyboardglow_diag("diagnostics-enabled", "sampling starts for next keyboard presentation");
        keyboardglow_tryInstallKeyboardHooks();
    }
    for (UIView *view in keyboardglow_keyViews.allObjects) {
        keyboardglow_restoreKey(view);
        if (keyboardglow_enabled) keyboardglow_styleCap(view);
    }
    if (!keyboardglow_enabled || !keyboardglow_glowEnabled) {
        for (UIView *layout in keyboardglow_layouts.allObjects) keyboardglow_endGlow(layout, NO);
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
        KeyboardGlowLayoutState *state = keyboardglow_state(layout);
        if (!state) {
            state = [KeyboardGlowLayoutState new];
            objc_setAssociatedObject(layout, &keyboardglow_stateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        keyboardglow_endGlow(layout, NO);
        [keyboardglow_layouts addObject:layout];
        // Never keep a prior input field's positive eligibility or action type.
        state.keyboardglow_safe = keyboardglow_knownOrdinaryTraits(traits);
        state.keyboardglow_returnEnabled = NO;
        keyboardglow_refreshLayout(layout, YES);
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
        keyboardglow_endGlow(layout, NO);
        keyboardglow_refreshLayout(layout, YES);
        keyboardglow_state(layout).keyboardglow_safe = NO;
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
    keyboardglow_scheduleKeyRestyle((UIView *)self);
}

- (void)prepareForDisplay {
    %orig;
    keyboardglow_styleCap((UIView *)self);
    keyboardglow_scheduleKeyRestyle((UIView *)self);
}

- (void)updateForKeyplane:(id)plane key:(id)key {
    BOOL isSpace = [key isKindOfClass:keyboardglow_treeClass] &&
        keyboardglow_keyHasName(key, @[@"Space-Key"]);
    if (isSpace) keyboardglow_diagSpaceView((UIView *)self, "keyplane-before-orig");
    if (NSThread.isMainThread) {
        BOOL preserveLabel = isSpace && keyboardglow_enabled && keyboardglow_spaceTitle.length &&
            keyboardglow_preserveSpaceLabelForRedraw((UIView *)self);
        if (!preserveLabel) keyboardglow_restoreKey((UIView *)self);
        else keyboardglow_diagSpaceView((UIView *)self, "keyplane-label-preserved");
        objc_setAssociatedObject(self, &keyboardglow_layersKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    %orig;
    if (isSpace) keyboardglow_diagSpaceView((UIView *)self, "keyplane-after-orig");
    keyboardglow_scheduleKeyRestyle((UIView *)self);
}
%end
%end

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
    if (box) keyboardglow_diagSpaceView(box.keyboardglow_view,
        fade ? "touch-up-before-restore" : "touch-cancel-before-restore");
    objc_setAssociatedObject(layout, &keyboardglow_pressedSpaceBoxKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (fade) keyboardglow_diagOnce(&keyboardglow_diagReleaseOnce, "touch-up", "local-key-glow-fade-requested");
    else keyboardglow_diagOnce(&keyboardglow_diagCancelOnce, "touch-cancel", "local-key-glow-removed");
    keyboardglow_endGlow(layout, fade);
}

%group KeyboardGlowTouch
%hook UIKeyboardLayoutStar
- (void)touchDownWithKey:(id)key withTouchInfo:(id)touch atPoint:(CGPoint)point executionContext:(id)ctx {
    %orig;
    if (!NSThread.isMainThread) return;
    UIView *layout = (UIView *)self;
    if (!keyboardglow_enabled || !layout.window ||
        !keyboardglow_state(layout).keyboardglow_safe || ![key isKindOfClass:keyboardglow_treeClass]) {
        keyboardglow_endGlow(layout, NO);
        keyboardglow_diagOnce(&keyboardglow_diagNoSafeLayout, "touch-skip", "unsafe-or-disabled-layout");
        return;
    }
    keyboardglow_diagOnce(&keyboardglow_diagTouchOnce, "touch-hook", "keyboard-touch-callback-entered");
    KeyboardGlowLayoutState *layoutState = keyboardglow_state(layout);
    const char *touchRole = keyboardglow_restKeyRole(key, layoutState);
    BOOL isSpaceTouch = touchRole && strcmp(touchRole, "space") == 0;
    static const char *touchRoles[] = {"shift", "number-plane", "space", "delete", "return", "other"};
    keyboardglow_diagRole("key-touch", touchRole ?: "other", &keyboardglow_diagTouchRoleMask,
                          touchRoles, sizeof(touchRoles)/sizeof(touchRoles[0]));

    keyboardglow_endGlow(layout, NO);
    UIView *cap = nil;
    SEL forKey = @selector(viewForKey:);
    const char *arg[] = {"@"};
    if (keyboardglow_signature(class_getInstanceMethod(object_getClass(self), forKey), "@", arg, 1)) {
        UIView *candidate = ((id (*)(id, SEL, id))objc_msgSend)(self, forKey, key);
        UIView *keyView = keyboardglow_keyViewFrom(candidate, layout);
        if (keyboardglow_object(keyView, @selector(key)) == key) cap = keyView;
    }
    if (!cap && CGRectContainsPoint(layout.bounds, point)) {
        UIView *hitView = keyboardglow_keyViewFrom([layout hitTest:point withEvent:nil], layout);
        if (keyboardglow_object(hitView, @selector(key)) == key) cap = hitView;
    }

    if (isSpaceTouch) {
        KeyboardGlowWeakViewBox *box = [KeyboardGlowWeakViewBox new];
        box.keyboardglow_view = cap;
        objc_setAssociatedObject(layout, &keyboardglow_pressedSpaceBoxKey, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        keyboardglow_diagSpaceView(cap, cap ? "touch-down" : "touch-down-no-key-view");
    } else {
        objc_setAssociatedObject(layout, &keyboardglow_pressedSpaceBoxKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    if (!keyboardglow_glowEnabled) return;
    KeyboardGlowLayers *layers = cap ? objc_getAssociatedObject(cap, &keyboardglow_layersKey) : nil;
    if (layers && cap.window == layout.window) {
        if (!layers.keyboardglow_background) layers.keyboardglow_background = keyboardglow_layerForFlag(cap, 1);
        if (!layers.keyboardglow_glyph) layers.keyboardglow_glyph = keyboardglow_layerForFlag(cap, 4);
    }
    BOOL gapGeometryComplete = NO, gapAuraApplied = NO;
    NSArray<NSValue *> *neighbors = cap ? keyboardglow_neighborFrames(layout, cap, &gapGeometryComplete) : @[];
    BOOL shown = cap && layers && keyboardglow_showGlow(layout, cap, layers, point, neighbors,
        gapGeometryComplete, &gapAuraApplied, keyboardglow_randomKeyColor());
    if (shown) {
        char detail[64];
        snprintf(detail, sizeof(detail), "keycap-local-glow-created gap-aura=%s", gapAuraApplied ? "yes" : "no");
        keyboardglow_diagOnce(&keyboardglow_diagWaveOnce, "touch-effect", detail);
    } else {
        keyboardglow_diagOnce(&keyboardglow_diagWaveSkipOnce, "touch-skip", cap ? "keycap-render-layers-unavailable" : "keycap-view-unavailable-or-mismatch");
    }
}

- (void)touchUp:(id)touch executionContext:(id)ctx {
    keyboardglow_finishTouch((UIView *)self, YES);
    %orig;
}

- (void)touchCancelled:(id)touch executionContext:(id)ctx {
    keyboardglow_finishTouch((UIView *)self, NO);
    %orig;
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

static void keyboardglow_tryInstallKeyboardHooks(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ keyboardglow_tryInstallKeyboardHooks(); });
        return;
    }
    if (!keyboardglow_supportedHost()) return;
    Class layout = objc_getClass("UIKeyboardLayoutStar");
    Class keyView = objc_getClass("UIKBKeyView");
    Class tree = objc_getClass("UIKBTree");
    if (!layout || !tree || ![layout isSubclassOfClass:UIView.class]) {
        keyboardglow_diagOnce(&keyboardglow_diagLayoutOnce, "hook-class", "layout-or-tree-not-loaded");
        return;
    }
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
        keyboardglow_tryInstallKeyboardHooks();
        keyboardglow_scheduleInstallRetries();
    }
}
