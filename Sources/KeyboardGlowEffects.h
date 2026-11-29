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
FOUNDATION_EXPORT void keyboardglow_showGlow(UIView *layout, CGPoint origin, UIColor *color);
FOUNDATION_EXPORT void keyboardglow_endGlow(UIView *layout, BOOL fade);
