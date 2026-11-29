#pragma once

#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <sys/stat.h>
#import <errno.h>
#import "KeyboardGlowPaths.h"

static NSString * const KeyboardGlowPreferencesDomain = @"com.minis.keyboardglow";
static NSString * const KeyboardGlowPreferencesChanged = @"com.minis.keyboardglow.preferences-changed";

static inline NSDictionary *keyboardglow_readPreferences(void) {
    // Sandboxed app and keyboard hosts cannot reliably read the mobile preferences path.
    // The PreferenceBundle mirrors its complete snapshot to the RootHide-mapped file.
    NSString *sharedPath = keyboardglow_sharedSnapshotPath();
    NSDictionary *shared = sharedPath.length ? [NSDictionary dictionaryWithContentsOfFile:sharedPath] : nil;
    if ([shared isKindOfClass:NSDictionary.class]) {
        NSNumber *format = shared[@"_keyboardglowSnapshotFormat"];
        NSDictionary *payload = shared[@"preferences"];
        if ([format isKindOfClass:NSNumber.class] && format.integerValue == 1 &&
            [payload isKindOfClass:NSDictionary.class]) return payload;
        // Accept an early bare-dictionary snapshot, if one exists.
        if (!format && !payload) return shared;
    }
    NSString *path = keyboardglow_preferencesPath();
    NSDictionary *values = path.length ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
    if ([values isKindOfClass:NSDictionary.class]) return values;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:KeyboardGlowPreferencesDomain];
    [defaults synchronize];
    return [defaults persistentDomainForName:KeyboardGlowPreferencesDomain] ?: @{};
}

static inline BOOL keyboardglow_snapshotFailure(NSError **error, NSError *cause) {
    if (error) *error = cause ?: [NSError errorWithDomain:KeyboardGlowPreferencesDomain code:3
        userInfo:@{NSLocalizedDescriptionKey:@"跨 App 设置快照写入失败"}];
    return NO;
}

static inline BOOL keyboardglow_writeSharedSnapshot(NSDictionary *preferences, NSError **error) {
    if (![preferences isKindOfClass:NSDictionary.class]) return keyboardglow_snapshotFailure(error, nil);
    NSString *path = keyboardglow_sharedSnapshotPath();
    if (!path.length) return keyboardglow_snapshotFailure(error, nil);
    NSFileManager *manager = NSFileManager.defaultManager;
    NSString *directory = path.stringByDeletingLastPathComponent;
    NSError *localError = nil;
    NSDictionary *dirAttrs = [manager attributesOfItemAtPath:directory error:nil];
    NSNumber *permissions = dirAttrs[NSFilePosixPermissions];
    if (![permissions isKindOfClass:NSNumber.class] || !(permissions.unsignedShortValue & 0002)) {
        NSDictionary *attrs = @{NSFilePosixPermissions:@0777, NSFileProtectionKey:NSFileProtectionNone};
        if (![manager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:attrs error:&localError])
            return keyboardglow_snapshotFailure(error, localError);
        if (chmod(directory.fileSystemRepresentation, 0777) != 0)
            return keyboardglow_snapshotFailure(error, [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil]);
    }
    NSDictionary *envelope = @{@"_keyboardglowSnapshotFormat":@1, @"preferences":preferences};
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:envelope
                       format:NSPropertyListBinaryFormat_v1_0 options:0 error:&localError];
    if (!data) return keyboardglow_snapshotFailure(error, localError);
    if (![data writeToFile:path options:NSDataWritingAtomic error:&localError])
        return keyboardglow_snapshotFailure(error, localError);
    if (chmod(path.fileSystemRepresentation, 0644) != 0)
        return keyboardglow_snapshotFailure(error, [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil]);
    if (![manager setAttributes:@{NSFileProtectionKey:NSFileProtectionNone} ofItemAtPath:path error:&localError])
        return keyboardglow_snapshotFailure(error, localError);
    return YES;
}

// The PreferenceBundle is the sole writer of the authoritative mobile preference plist.
static inline BOOL keyboardglow_writePreference(NSString *key, id value, NSError **error) {
    NSString *path = keyboardglow_preferencesPath();
    if (key.length == 0 || path.length == 0) {
        if (error) *error = [NSError errorWithDomain:KeyboardGlowPreferencesDomain code:1
            userInfo:@{NSLocalizedDescriptionKey:@"Invalid preference path or key"}];
        return NO;
    }
    NSFileManager *manager = NSFileManager.defaultManager;
    NSMutableDictionary *values;
    if ([manager fileExistsAtPath:path]) {
        NSData *existing = [NSData dataWithContentsOfFile:path options:0 error:error];
        id decoded = existing ? [NSPropertyListSerialization propertyListWithData:existing
            options:NSPropertyListMutableContainers format:NULL error:error] : nil;
        if (![decoded isKindOfClass:NSDictionary.class]) {
            if (error && !*error) *error = [NSError errorWithDomain:KeyboardGlowPreferencesDomain code:2
                userInfo:@{NSLocalizedDescriptionKey:@"Preferences are not a dictionary"}];
            return NO;
        }
        values = [decoded mutableCopy];
    } else {
        values = [keyboardglow_readPreferences() mutableCopy];
    }
    if (value) values[key] = value;
    else [values removeObjectForKey:key];
    // Search/Send/Done are the same physical Return key in this UI.
    if ([key isEqualToString:@"returnColor"]) {
        [values removeObjectForKey:@"searchColor"];
        [values removeObjectForKey:@"doneColor"];
    }
    NSError *localError = nil;
    if (![manager createDirectoryAtPath:path.stringByDeletingLastPathComponent
             withIntermediateDirectories:YES attributes:nil error:&localError]) {
        if (error) *error = localError;
        return NO;
    }
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:values
         format:NSPropertyListBinaryFormat_v1_0 options:0 error:&localError];
    if (!data || ![data writeToFile:path options:NSDataWritingAtomic error:&localError]) {
        if (error) *error = localError;
        return NO;
    }
    // Keep sandboxed keyboard/app hosts in sync before publishing the change event.
    if (!keyboardglow_writeSharedSnapshot(values, &localError)) {
        if (error) *error = localError;
        return NO;
    }
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:KeyboardGlowPreferencesDomain];
    [defaults setPersistentDomain:values forName:KeyboardGlowPreferencesDomain];
    [defaults synchronize];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge CFStringRef)KeyboardGlowPreferencesChanged, NULL, NULL, true);
    return YES;
}
