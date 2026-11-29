#pragma once
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>

@interface KeyboardGlowLayers : NSObject
@property(nonatomic, strong) CALayer *keyboardglow_background;
@property(nonatomic, strong) CALayer *keyboardglow_glyph;
@property(nonatomic) unsigned keyboardglow_separate;
@property(nonatomic) unsigned keyboardglow_combined;
@end

FOUNDATION_EXPORT void keyboardglow_applyKeyAppearance(UIView *key, KeyboardGlowLayers *layers,
                                                        NSString *title, UIColor *color);
FOUNDATION_EXPORT void keyboardglow_restoreKey(UIView *key);
FOUNDATION_EXPORT BOOL keyboardglow_showGlow(UIView *layout, UIView *keyView,
                                                KeyboardGlowLayers *layers, CGPoint pointInLayout,
                                                NSArray<NSValue *> *neighborFramesInLayout,
                                                BOOL neighborGeometryComplete, BOOL *gapAuraApplied,
                                                UIColor *color);
FOUNDATION_EXPORT void keyboardglow_endGlow(UIView *layout, BOOL fade);
// Bitmask only: 1=custom label exists, 2=attached, 4=label/key visible in window,
// 8=current original glyph is in the key layer with contents, 16=glyph hidden. No text.
FOUNDATION_EXPORT unsigned keyboardglow_spaceAppearanceState(UIView *keyView);
FOUNDATION_EXPORT BOOL keyboardglow_preserveSpaceLabelForRedraw(UIView *keyView);
