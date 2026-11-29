#import <UIKit/UIKit.h>
#import "KeyboardGlowConfig.h"
#import "KeyboardGlowPreferences.h"
#import "KeyboardGlowPrivate.h"
#import "KeyboardGlowEffects.h"
#import "KeyboardGlowStyle.h"
#import "KeyboardGlowPolicy.h"
#import <unistd.h>
#import <stdlib.h>

@interface KeyboardGlowLayoutState : NSObject
@property(nonatomic) BOOL keyboardglow_safe;
@property(nonatomic) BOOL keyboardglow_returnEnabled;
@property(nonatomic) int keyboardglow_returnType;
@end
@implementation KeyboardGlowLayoutState
@end

static Class keyboardglow_layoutClass;
static Class keyboardglow_treeClass;
static NSHashTable<UIView *> *keyboardglow_keyViews;
static NSHashTable<UIView *> *keyboardglow_layouts;
static BOOL keyboardglow_enabled, keyboardglow_glowEnabled;
static NSString *keyboardglow_spaceTitle;
static UIColor *keyboardglow_returnColor;
static char keyboardglow_stateKey, keyboardglow_layersKey, keyboardglow_randomColorKey, keyboardglow_effectiveColorKey;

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

static CALayer *keyboardglow_layerForFlag(id obj, long long flag) {
    SEL sel = @selector(layerForRenderFlags:);
    const char *args[] = {@encode(long long)};
    if (!keyboardglow_signature(class_getInstanceMethod(object_getClass(obj), sel), "@", args, 1)) return nil;
    id layer = ((id (*)(id, SEL, long long))objc_msgSend)(obj, sel, flag);
    return [layer isKindOfClass:CALayer.class] ? layer : nil;
}

static void keyboardglow_styleCap(UIView *view) {
    if (!NSThread.isMainThread) return;
    if (!keyboardglow_enabled) { keyboardglow_restoreKey(view); return; }
    UIView *layout = view.window ? keyboardglow_layoutOf(view) : nil;
    KeyboardGlowLayoutState *state = keyboardglow_state(layout);
    if (!state.keyboardglow_safe) { keyboardglow_restoreKey(view); return; }
    id key = keyboardglow_object(view, @selector(key));
    if (![key isKindOfClass:keyboardglow_treeClass]) { keyboardglow_restoreKey(view); return; }

    NSString *title = nil;
    UIColor *keyTint = keyboardglow_colorForKey(key, view);
    UIColor *color = [keyTint colorWithAlphaComponent:0.20];
    id name = keyboardglow_object(key, @selector(name));
    if (keyboardglow_spaceTitle && [name isKindOfClass:NSString.class] && [name isEqualToString:@"Space-Key"]) {
        title = keyboardglow_spaceTitle;
    } else if (keyboardglow_returnColor) {
        int role = keyboardglow_actionMatch(keyboardglow_int(key, @selector(displayType)),
            keyboardglow_int(key, @selector(displayTypeHint)), state.keyboardglow_returnType,
            state.keyboardglow_returnEnabled, UIReturnKeySearch, UIReturnKeySend, UIReturnKeyDone);
        if (role) color = keyboardglow_returnColor;
    }
    objc_setAssociatedObject(view, &keyboardglow_effectiveColorKey, color, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    KeyboardGlowLayers *layers = objc_getAssociatedObject(view, &keyboardglow_layersKey);
    if ((!title && !color) || !keyboardglow_backgroundFlag(layers.keyboardglow_separate, layers.keyboardglow_combined)) {
        keyboardglow_restoreKey(view);
        return;
    }
    layers.keyboardglow_background = keyboardglow_layerForFlag(view, 1);
    layers.keyboardglow_glyph = keyboardglow_layerForFlag(view, 4);
    [keyboardglow_keyViews addObject:view];
    keyboardglow_applyKeyAppearance(view, layers, title, color);
    layers.keyboardglow_background = nil;
    layers.keyboardglow_glyph = nil;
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
    keyboardglow_spaceTitle = keyboardglow_validTitle([config keyboardglow_valueForKey:@"spaceTitle" defaultValue:nil]);
    id colorValue = [config keyboardglow_valueForKey:@"returnColor" defaultValue:nil];
    if (![config keyboardglow_hasValueForKey:@"returnColor"]) {
        id legacy = [config keyboardglow_valueForKey:@"searchColor" defaultValue:nil];
        if (!keyboardglow_colorFromHex(legacy)) legacy = [config keyboardglow_valueForKey:@"doneColor" defaultValue:nil];
        colorValue = legacy;
    }
    keyboardglow_returnColor = keyboardglow_colorFromHex(colorValue);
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
}

- (void)_setReturnKeyEnabled:(BOOL)enabled withDisplayName:(id)display withType:(int)type {
    if (NSThread.isMainThread) {
        KeyboardGlowLayoutState *state = keyboardglow_state((UIView *)self);
        state.keyboardglow_returnType = type;
        state.keyboardglow_returnEnabled = enabled;
    }
    %orig;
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
}

- (void)prepareForDisplay {
    %orig;
    keyboardglow_styleCap((UIView *)self);
}

- (void)updateForKeyplane:(id)plane key:(id)key {
    if (NSThread.isMainThread) {
        keyboardglow_restoreKey((UIView *)self);
        objc_setAssociatedObject(self, &keyboardglow_layersKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    %orig;
    // UIKit replaces the key model/layers while entering or leaving pressed state.
    // Reapply only after the new key and its native render layers are ready.
    keyboardglow_styleCap((UIView *)self);
}
%end
%end

%group KeyboardGlowTouch
%hook UIKeyboardLayoutStar
- (void)touchDownWithKey:(id)key withTouchInfo:(id)touch atPoint:(CGPoint)point executionContext:(id)ctx {
    %orig;
    if (!NSThread.isMainThread || !keyboardglow_enabled || !keyboardglow_glowEnabled) return;
    UIView *layout = (UIView *)self;
    if (!layout.window || !keyboardglow_state(layout).keyboardglow_safe ||
        ![key isKindOfClass:keyboardglow_treeClass]) return;
    // Only visual geometry is read. Do not examine touch payloads or representedString.
    SEL forKey = @selector(viewForKey:);
    const char *arg[] = {"@"};
    CGRect frame = CGRectNull;
    UIView *pressedKeyView = nil;
    if (keyboardglow_signature(class_getInstanceMethod(object_getClass(self), forKey), "@", arg, 1)) {
        UIView *cap = ((id (*)(id, SEL, id))objc_msgSend)(self, forKey, key);
        if ([cap isKindOfClass:UIView.class] && cap.window == layout.window && [cap isDescendantOfView:layout]) {
            frame = [cap convertRect:cap.bounds toView:layout];
            pressedKeyView = cap;
        }
    }
    if (CGRectIsNull(frame)) {
        // Static keys can be composed into the plane, with no individual view.
        // Require a known frame ABI and verify that the original press is in its neighborhood.
        SEL padded = @selector(paddedFrame);
        if (keyboardglow_matches(key, padded, @encode(CGRect))) {
            CGRect rect = ((CGRect (*)(id, SEL))objc_msgSend)(key, padded);
            if (keyboardglow_canPlaceCap(rect, layout.bounds) && CGRectContainsPoint(CGRectInset(rect, -8, -8), point))
                frame = rect;
        }
    }
    if (keyboardglow_canPlaceCap(frame, layout.bounds)) {
        UIColor *pressedColor = pressedKeyView
            ? (objc_getAssociatedObject(pressedKeyView, &keyboardglow_effectiveColorKey) ?: keyboardglow_colorForKey(key, pressedKeyView))
            : keyboardglow_colorForKey(key, nil);
        keyboardglow_showGlow(layout, frame, pressedColor);
    } else keyboardglow_endGlow(layout, NO);
}

- (void)touchUp:(id)touch executionContext:(id)ctx {
    keyboardglow_endGlow((UIView *)self, YES);
    %orig;
}

- (void)touchCancelled:(id)touch executionContext:(id)ctx {
    keyboardglow_endGlow((UIView *)self, NO);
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

static BOOL keyboardglow_layoutInstalled, keyboardglow_renderInstalled, keyboardglow_touchInstalled;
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
    if (!layout || !tree || ![layout isSubclassOfClass:UIView.class]) return;
    const char *show[] = {"@", "@", "@", "@", "@", @encode(BOOL)};
    const char *ret[] = {@encode(BOOL), "@", "i"};
    const char *one[] = {"@"};
    const char *two[] = {"@", "@"};
    const char *down[] = {"@", "@", @encode(CGPoint), "@"};
    BOOL layoutOK = keyboardglow_ownSignature(layout, @selector(showKeyboardWithInputMode:renderConfig:inputTraits:screenTraits:splitTraits:reload:), "v", show, 6) &&
        keyboardglow_ownSignature(layout, @selector(_setReturnKeyEnabled:withDisplayName:withType:), "v", ret, 3) &&
        keyboardglow_ownSignature(layout, @selector(didMoveToWindow), "v", NULL, 0);
    if (layoutOK && !keyboardglow_layoutInstalled) {
        keyboardglow_layoutClass = layout;
        keyboardglow_treeClass = tree;
        if (!keyboardglow_keyViews) keyboardglow_keyViews = [NSHashTable weakObjectsHashTable];
        if (!keyboardglow_layouts) keyboardglow_layouts = [NSHashTable weakObjectsHashTable];
        %init(KeyboardGlowLayout, UIKeyboardLayoutStar=layout);
        keyboardglow_layoutInstalled = YES;
    }
    if (keyView && [keyView isSubclassOfClass:UIView.class] && !keyboardglow_renderInstalled &&
        keyboardglow_ownSignature(keyView, @selector(renderFlagsForTraits:), "@", one, 1) &&
        keyboardglow_ownSignature(keyView, @selector(displayLayer:), "v", one, 1) &&
        keyboardglow_ownSignature(keyView, @selector(prepareForDisplay), "v", NULL, 0) &&
        keyboardglow_ownSignature(keyView, @selector(updateForKeyplane:key:), "v", two, 2)) {
        keyboardglow_treeClass = tree;
        %init(KeyboardGlowRender, UIKBKeyView=keyView);
        keyboardglow_renderInstalled = YES;
    }
    if (layoutOK && !keyboardglow_touchInstalled &&
        keyboardglow_ownSignature(layout, @selector(touchDownWithKey:withTouchInfo:atPoint:executionContext:), "v", down, 4) &&
        keyboardglow_ownSignature(layout, @selector(touchUp:executionContext:), "v", two, 2) &&
        keyboardglow_ownSignature(layout, @selector(touchCancelled:executionContext:), "v", two, 2)) {
        keyboardglow_layoutClass = layout;
        keyboardglow_treeClass = tree;
        %init(KeyboardGlowTouch, UIKeyboardLayoutStar=layout);
        keyboardglow_touchInstalled = YES;
    }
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
        keyboardglow_tryInstallKeyboardHooks();
        keyboardglow_scheduleInstallRetries();
    }
}
