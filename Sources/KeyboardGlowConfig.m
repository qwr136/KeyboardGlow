#import "KeyboardGlowConfig.h"
#import "KeyboardGlowPreferences.h"

@interface KeyboardGlowConfig ()
@property (atomic, copy) NSDictionary *snapshot;
@property (nonatomic, strong) dispatch_queue_t reloadQueue;
@end

static void keyboardglow_preferencesDidChange(CFNotificationCenterRef center, void *observer,
                                          CFStringRef name, const void *object, CFDictionaryRef info) {
    KeyboardGlowConfig *config = (__bridge KeyboardGlowConfig *)observer;
    dispatch_async(config.reloadQueue, ^{
        [config keyboardglow_reload];
    });
}

@implementation KeyboardGlowConfig

+ (instancetype)keyboardglow_shared {
    static KeyboardGlowConfig *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[self alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _reloadQueue = dispatch_queue_create("com.minis.keyboardglow.preferences", DISPATCH_QUEUE_SERIAL);
        [self keyboardglow_reload];
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge const void *)self, keyboardglow_preferencesDidChange,
            (__bridge CFStringRef)KeyboardGlowPreferencesChanged, NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately);
        // Close the window between the first read and observer registration.
        dispatch_async(_reloadQueue, ^{ [self keyboardglow_reload]; });
    }
    return self;
}

- (void)keyboardglow_reload {
    self.snapshot = keyboardglow_readPreferences();
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:KeyboardGlowPreferencesChanged object:self];
    });
}

- (id)keyboardglow_valueForKey:(NSString *)key defaultValue:(id)defaultValue {
    return self.snapshot[key] ?: defaultValue;
}

- (BOOL)keyboardglow_hasValueForKey:(NSString *)key {
    return key.length > 0 && self.snapshot[key] != nil;
}

- (BOOL)keyboardglow_isEnabled {
    id value = [self keyboardglow_valueForKey:@"enabled" defaultValue:@(NO)];
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : NO;
}

- (void)dealloc {
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                            (__bridge const void *)self);
}

@end
