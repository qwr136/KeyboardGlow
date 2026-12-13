#pragma once
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>

typedef struct {
    BOOL keyTintAttached;
    BOOL keyFadeAttached;
    BOOL fallbackAttached;
    BOOL fallbackFadeAttached;
    CGFloat keyModelOpacity;
    CGFloat keyPresentationOpacity;
    CGFloat fallbackModelOpacity;
    CGFloat fallbackPresentationOpacity;
} KeyboardGlowPressedEffectMetrics;
FOUNDATION_EXPORT void keyboardglow_pressedEffectMetrics(UIView *keyView, UIView *layout,
    KeyboardGlowPressedEffectMetrics *metrics);

@interface KeyboardGlowLayers : NSObject
@property(nonatomic, strong) CALayer *keyboardglow_background;
@property(nonatomic, strong) CALayer *keyboardglow_glyph;
@property(nonatomic) unsigned keyboardglow_separate;
@property(nonatomic) unsigned keyboardglow_combined;
@end

FOUNDATION_EXPORT void keyboardglow_applyKeyAppearance(UIView *key, KeyboardGlowLayers *layers,
                                                        NSString *title, UIColor *color);
FOUNDATION_EXPORT void keyboardglow_restoreKey(UIView *key);
FOUNDATION_EXPORT BOOL keyboardglow_applyKeyAppearanceWithReason(UIView *key, KeyboardGlowLayers *layers,
    NSString *title, UIColor *color, const char **reason);
FOUNDATION_EXPORT id keyboardglow_copyPlainDisplayContents(id original, Class contentsClass, NSString *title);
FOUNDATION_EXPORT BOOL keyboardglow_showPressedGeometry(UIView *layout, CGRect frame,
    CGFloat radius, UIRectCorner corners, UIColor *color, const char **reason);
FOUNDATION_EXPORT BOOL keyboardglow_showPressedKey(UIView *layout, UIView *keyView,
                                                       KeyboardGlowLayers *layers, UIColor *color,
                                                       const char **reason);
FOUNDATION_EXPORT BOOL keyboardglow_showPressedFrame(UIView *layout, CGRect keyFrameInLayout,
                                                        UIColor *color, const char **reason);
FOUNDATION_EXPORT void keyboardglow_fadePressedKey(UIView *keyView);
FOUNDATION_EXPORT void keyboardglow_fadeLatestPressedKey(UIView *layout);
FOUNDATION_EXPORT void keyboardglow_fadePressedFallback(UIView *layout);
FOUNDATION_EXPORT BOOL keyboardglow_handoffPressedFade(UIView *layout, UIView *oldKey, UIView *newKey,
    KeyboardGlowLayers *layers, UIColor *color, CFTimeInterval deadline, const char **reason);
FOUNDATION_EXPORT unsigned keyboardglow_pressedEffectState(UIView *keyView, UIView *layout);
FOUNDATION_EXPORT void keyboardglow_endGlow(UIView *layout, BOOL clearAll);
// Bitmask only: 1=custom label exists, 2=attached, 4=label/key visible in window,
// 8=current original glyph is in the key layer with contents, 16=glyph hidden. No text.
FOUNDATION_EXPORT unsigned keyboardglow_spaceAppearanceState(UIView *keyView);
FOUNDATION_EXPORT BOOL keyboardglow_preserveSpaceLabelForRedraw(UIView *keyView);
