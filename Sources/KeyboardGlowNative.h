#pragma once
#import <UIKit/UIKit.h>

// Native render-only hooks. Never change UIKBTree or input payloads.
typedef BOOL (*KeyboardGlowNativeSafetyCheck)(UIView *);
typedef void (*KeyboardGlowNativeDiagnostic)(UIView *, const char *);
FOUNDATION_EXPORT BOOL keyboardglow_installNativeRendering(KeyboardGlowNativeSafetyCheck safeNow,
    KeyboardGlowNativeDiagnostic diagnostic);
FOUNDATION_EXPORT void keyboardglow_nativeConfigure(BOOL enabled, NSString *title);
FOUNDATION_EXPORT void keyboardglow_nativeLayout(UIView *layout, BOOL newPresentation);
FOUNDATION_EXPORT void keyboardglow_nativeBindKey(UIView *keyView, id key, id plane, UIView *layout);
FOUNDATION_EXPORT BOOL keyboardglow_nativeSpaceActive(id key);
// Resolve only a current keyplane's own registered active UIView, never a window-wide search.
FOUNDATION_EXPORT UIView *keyboardglow_nativeLayoutForKeyView(UIView *view);
FOUNDATION_EXPORT UIView *keyboardglow_nativeKeyViewForTouch(UIView *layout, id key, CGPoint point);
FOUNDATION_EXPORT BOOL keyboardglow_nativeGeometry(id key, UIView *layout, CGPoint point,
    CGRect *frame, CGFloat *radius, UIRectCorner *corners);
