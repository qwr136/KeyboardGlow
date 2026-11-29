#import "KeyboardGlowLogging.h"
#import "KeyboardGlowPreferences.h"

static NSString *keyboardglow_logPath(void) {
    return @"/var/mobile/keyboardglow.log";
}

BOOL keyboardglow_debugEnabled(void) {
    id value = keyboardglow_readPreferences()[@"debug"];
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : NO;
}

static void keyboardglow_writeLine(NSString *line) {
    @autoreleasepool {
        NSString *path = keyboardglow_logPath();
        NSFileManager *manager = [NSFileManager defaultManager];
        NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
        if ([manager fileExistsAtPath:path]) {
            NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
            [handle seekToEndOfFile];
            [handle writeData:data];
            [handle closeFile];
        } else {
            [data writeToFile:path atomically:YES];
        }
    }
}

void keyboardglow_log(NSString *format, ...) {
    if (!keyboardglow_debugEnabled()) return;
    va_list arguments;
    va_start(arguments, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);
    keyboardglow_writeLine([NSString stringWithFormat:@"[%@] %@\n",
        [NSDate date], message]);
}

void keyboardglow_logOnce(NSString *key, NSString *format, ...) {
    static NSMutableSet *reportedKeys;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        reportedKeys = [NSMutableSet set];
    });
    @synchronized (reportedKeys) {
        if ([reportedKeys containsObject:key]) return;
        [reportedKeys addObject:key];
    }
    va_list arguments;
    va_start(arguments, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);
    keyboardglow_writeLine([NSString stringWithFormat:@"[%@] [once:%@] %@\n",
        [NSDate date], key, message]);
}