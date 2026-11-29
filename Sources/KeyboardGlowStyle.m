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
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *s = value;
    uint32_t rgba = 0;
    if (![s canBeConvertedToEncoding:NSASCIIStringEncoding] ||
        !keyboardglow_parseRGBA(s.UTF8String, (unsigned)s.length, &rgba)) return nil;
    return [UIColor colorWithRed:(CGFloat)(rgba >> 24) / 255.0
                           green:(CGFloat)((rgba >> 16) & 0xff) / 255.0
                            blue:(CGFloat)((rgba >> 8) & 0xff) / 255.0
                           alpha:(CGFloat)(rgba & 0xff) / 255.0];
}

BOOL keyboardglow_canPlaceCap(CGRect rect, CGRect bounds) {
    return isfinite(rect.origin.x) && isfinite(rect.origin.y) &&
        isfinite(rect.size.width) && isfinite(rect.size.height) &&
        rect.size.width >= 6 && rect.size.height >= 10 &&
        CGRectContainsRect(CGRectInset(bounds, -1, -1), rect);
}
