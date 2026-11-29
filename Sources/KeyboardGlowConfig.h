#pragma once

#import <Foundation/Foundation.h>

@interface KeyboardGlowConfig : NSObject
+ (instancetype)keyboardglow_shared;
- (BOOL)keyboardglow_isEnabled;
- (id)keyboardglow_valueForKey:(NSString *)key defaultValue:(id)defaultValue;
- (BOOL)keyboardglow_hasValueForKey:(NSString *)key;
- (void)keyboardglow_reload;
@end
