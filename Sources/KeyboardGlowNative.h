#pragma once
#import <UIKit/UIKit.h>

// Native render-only hooks. Never change UIKBTree or input payloads.
typedef BOOL (*KeyboardGlowNativeSafetyCheck)(UIView *);
FOUNDATION_EXPORT BOOL keyboardglow_installNativeRendering(KeyboardGlowNativeSafetyCheck safeNow);
FOUNDATION_EXPORT void keyboardglow_nativeConfigure(BOOL enabled, NSString *title);
FOUNDATION_EXPORT void keyboardglow_nativeLayout(UIView *layout, BOOL newPresentation);
FOUNDATION_EXPORT void keyboardglow_nativeBindKey(UIView *keyView, id key, id plane, UIView *layout);
FOUNDATION_EXPORT BOOL keyboardglow_nativeSpaceActive(id key);
FOUNDATION_EXPORT BOOL keyboardglow_nativeGeometry(id key, UIView *layout, CGPoint point,
    CGRect *frame, CGFloat *radius, UIRectCorner *corners);
