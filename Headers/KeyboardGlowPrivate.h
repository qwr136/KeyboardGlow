#pragma once
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdlib.h>
#import <string.h>

// Object argument/return types are ABI checks, not permission to send arbitrary
// messages. Only the exact known UIKit selectors are read through these helpers.
static inline const char *keyboardglow_unqualified(const char *t) {
    if (!t) return "";
    while (*t && strchr("rnNoORV", *t)) ++t;
    return t;
}

static inline BOOL keyboardglow_typeEquals(const char *raw, const char *expected) {
    const char *t = keyboardglow_unqualified(raw);
    if (!strcmp(expected, "@")) return t[0] == '@' && (t[1] == '\0' || t[1] == '"');
    return !strcmp(t, expected);
}

static inline BOOL keyboardglow_signature(Method m, const char *ret,
                                         const char * const *args, unsigned count) {
    if (!m || method_getNumberOfArguments(m) != count + 2) return NO;
    char *actual = method_copyReturnType(m);
    BOOL okay = keyboardglow_typeEquals(actual, ret);
    free(actual);
    for (unsigned i = 0; okay && i < count + 2; ++i) {
        actual = method_copyArgumentType(m, i);
        okay = keyboardglow_typeEquals(actual, i == 0 ? "@" : (i == 1 ? ":" : args[i-2]));
        free(actual);
    }
    return okay;
}

static inline BOOL keyboardglow_ownSignature(Class cls, SEL sel, const char *ret,
                                            const char * const *args, unsigned count) {
    if (!cls) return NO;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || m == class_getInstanceMethod(class_getSuperclass(cls), sel)) return NO;
    return keyboardglow_signature(m, ret, args, count);
}
