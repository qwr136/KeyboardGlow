#pragma once

#import <Foundation/Foundation.h>

#ifdef THEOS_PACKAGE_SCHEME_ROOTHIDE
#import <roothide.h>
#else
#import <rootless.h>
#endif

static inline NSString *keyboardglow_resourcePath(NSString *rootfsPath) {
#ifdef THEOS_PACKAGE_SCHEME_ROOTHIDE
    return jbroot(rootfsPath);
#else
    return ROOT_PATH_NS_VAR(rootfsPath);
#endif
}

static inline NSString *keyboardglow_preferencesPath(void) {
    // User data stays outside the jailbreak installation root in every scheme.
    return @"/var/mobile/Library/Preferences/com.minis.keyboardglow.plist";
}

// RootHide-mapped shared snapshot for sandboxed app/keyboard hosts that cannot read
// the mobile preference plist. This is a fixed resource path, not a searched jbroot.
static inline NSString *keyboardglow_sharedSnapshotPath(void) {
    return keyboardglow_resourcePath(@"/Library/KeyboardGlow/shared.plist");
}

static inline NSString *keyboardglow_diagnosticLogPath(void) {
    return keyboardglow_resourcePath(@"/Library/KeyboardGlow/diagnostics.log");
}
