#import "KeyboardGlowStyle.h"
#import "KeyboardGlowPolicy.h"
#import <math.h>

NSString *keyboardglow_validTitle(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] > 24) return nil;
    NSString *text = value;
    if ([text rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound ||
        [text rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location != NSNotFound) return nil;
    text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    return text.length ? text : nil;
}

UIColor *keyboardglow_colorFromHex(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] != 7) return nil;
    uint32_t rgb;
    NSString *s = value;
    if (![s canBeConvertedToEncoding:NSASCIIStringEncoding] || !keyboardglow_parseRGB(s.UTF8String, 7, &rgb)) return nil;
    return [UIColor colorWithRed:(CGFloat)(rgb >> 16) / 255.0
                           green:(CGFloat)((rgb >> 8) & 255) / 255.0
                            blue:(CGFloat)(rgb & 255) / 255.0 alpha:1.0];
}

BOOL keyboardglow_canPlaceCap(CGRect rect, CGRect bounds) {
    return isfinite(rect.origin.x) && isfinite(rect.origin.y) &&
        isfinite(rect.size.width) && isfinite(rect.size.height) &&
        rect.size.width >= 6 && rect.size.height >= 10 &&
        CGRectContainsRect(CGRectInset(bounds, -1, -1), rect);
}
