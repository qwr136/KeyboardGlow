#pragma once

#import <Foundation/Foundation.h>

@interface KeyboardGlowConfig : NSObject
+ (instancetype)keyboardglow_shared;
- (BOOL)keyboardglow_isEnabled;
- (id)keyboardglow_valueForKey:(NSString *)key defaultValue:(id)defaultValue;
- (void)keyboardglow_reload;
@end
