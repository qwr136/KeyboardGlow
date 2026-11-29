#import <UIKit/UIKit.h>
#import "KeyboardGlowConfig.h"
#import "KeyboardGlowPreferences.h"
#import "KeyboardGlowPrivate.h"
#import "KeyboardGlowEffects.h"
#import "KeyboardGlowStyle.h"
#import "KeyboardGlowPolicy.h"
#import <unistd.h>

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
static UIColor *keyboardglow_searchColor, *keyboardglow_doneColor;
static char keyboardglow_stateKey, keyboardglow_layersKey;

static BOOL keyboardglow_matches(id obj, SEL sel, const char *type) {
    return obj && keyboardglow_signature(class_getInstanceMethod(object_getClass(obj), sel), type, NULL, 0);
}

static id keyboardglow_object(id obj, SEL sel) {
    return keyboardglow_matches(obj, sel, "@") ? ((id (*)(id, SEL))objc_msgSend)(obj, sel) : nil;
}

static int keyboardglow_int(id obj, SEL sel) {
    return keyboardglow_matches(obj, sel, "i") ? ((int (*)(id, SEL))objc_msgSend)(obj, sel) : -1;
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
    if (!keyboardglow_spaceTitle && !keyboardglow_searchColor && !keyboardglow_doneColor) return;
    UIView *layout = view.window ? keyboardglow_layoutOf(view) : nil;
    KeyboardGlowLayoutState *state = keyboardglow_state(layout);
    if (!state.keyboardglow_safe) { keyboardglow_restoreKey(view); return; }
    id key = keyboardglow_object(view, @selector(key));
    if (![key isKindOfClass:keyboardglow_treeClass]) { keyboardglow_restoreKey(view); return; }

    NSString *title = nil;
    UIColor *color = nil;
    id name = keyboardglow_object(key, @selector(name));
    if (keyboardglow_spaceTitle && [name isKindOfClass:NSString.class] && [name isEqualToString:@"Space-Key"]) {
        title = keyboardglow_spaceTitle;
    } else if (keyboardglow_searchColor || keyboardglow_doneColor) {
        int role = keyboardglow_actionMatch(keyboardglow_int(key, @selector(displayType)),
            keyboardglow_int(key, @selector(displayTypeHint)), state.keyboardglow_returnType,
            state.keyboardglow_returnEnabled, UIReturnKeySearch, UIReturnKeyDone);
        if (role == 1) color = keyboardglow_searchColor;
        else if (role == 2) color = keyboardglow_doneColor;
    }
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
    keyboardglow_searchColor = keyboardglow_colorFromHex([config keyboardglow_valueForKey:@"searchColor" defaultValue:nil]);
    keyboardglow_doneColor = keyboardglow_colorFromHex([config keyboardglow_valueForKey:@"doneColor" defaultValue:nil]);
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
    if (NSThread.isMainThread) {
        UIView *layout = (UIView *)self;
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
    if (!NSThread.isMainThread || !keyboardglow_enabled ||
        (!keyboardglow_searchColor && !keyboardglow_doneColor && !keyboardglow_spaceTitle)) return flags;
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

- (void)updateForKeyplane:(id)plane key:(id)key {
    if (NSThread.isMainThread) {
        keyboardglow_restoreKey((UIView *)self);
        objc_setAssociatedObject(self, &keyboardglow_layersKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    %orig;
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
    if (keyboardglow_signature(class_getInstanceMethod(object_getClass(self), forKey), "@", arg, 1)) {
        UIView *cap = ((id (*)(id, SEL, id))objc_msgSend)(self, forKey, key);
        if ([cap isKindOfClass:UIView.class] && cap.window == layout.window && [cap isDescendantOfView:layout])
            frame = [cap convertRect:cap.bounds toView:layout];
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
    if (keyboardglow_canPlaceCap(frame, layout.bounds)) keyboardglow_showGlow(layout, frame);
    else keyboardglow_endGlow(layout, NO);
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
    return [bundle.bundlePath.pathExtension isEqualToString:@"app"] ||
        [bundle.bundleIdentifier isEqualToString:@"com.apple.InputUI"];
}

%ctor {
    @autoreleasepool {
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
        if (!keyboardglow_ownSignature(layout, @selector(showKeyboardWithInputMode:renderConfig:inputTraits:screenTraits:splitTraits:reload:), "v", show, 6) ||
            !keyboardglow_ownSignature(layout, @selector(_setReturnKeyEnabled:withDisplayName:withType:), "v", ret, 3) ||
            !keyboardglow_ownSignature(layout, @selector(didMoveToWindow), "v", NULL, 0)) return;
        keyboardglow_layoutClass = layout;
        keyboardglow_treeClass = tree;
        keyboardglow_keyViews = [NSHashTable weakObjectsHashTable];
        keyboardglow_layouts = [NSHashTable weakObjectsHashTable];
        %init(KeyboardGlowLayout, UIKeyboardLayoutStar=layout);
        if (keyView && [keyView isSubclassOfClass:UIView.class] &&
            keyboardglow_ownSignature(keyView, @selector(renderFlagsForTraits:), "@", one, 1) &&
            keyboardglow_ownSignature(keyView, @selector(displayLayer:), "v", one, 1) &&
            keyboardglow_ownSignature(keyView, @selector(updateForKeyplane:key:), "v", two, 2)) {
            %init(KeyboardGlowRender, UIKBKeyView=keyView);
        }
        if (keyboardglow_ownSignature(layout, @selector(touchDownWithKey:withTouchInfo:atPoint:executionContext:), "v", down, 4) &&
            keyboardglow_ownSignature(layout, @selector(touchUp:executionContext:), "v", two, 2) &&
            keyboardglow_ownSignature(layout, @selector(touchCancelled:executionContext:), "v", two, 2)) {
            %init(KeyboardGlowTouch, UIKeyboardLayoutStar=layout);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            static id observer;
            observer = [[NSNotificationCenter defaultCenter] addObserverForName:KeyboardGlowPreferencesChanged
                object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                    keyboardglow_refreshConfiguration();
                }];
            (void)observer;
            keyboardglow_refreshConfiguration();
        });
    }
}
