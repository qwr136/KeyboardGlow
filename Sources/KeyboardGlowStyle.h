#pragma once
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// Returns nil for malformed data; an empty setting leaves the stock key alone.
FOUNDATION_EXPORT NSString * _Nullable keyboardglow_validTitle(id _Nullable value);
FOUNDATION_EXPORT UIColor * _Nullable keyboardglow_colorFromHex(id _Nullable value);

FOUNDATION_EXPORT BOOL keyboardglow_canPlaceCap(CGRect rect, CGRect layoutBounds);

NS_ASSUME_NONNULL_END
